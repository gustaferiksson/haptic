# Haptic: plan and flow spec

Haptic is a menu bar app that turns events on the Mac into a tap you feel: on an MX Master 4 when it's connected, otherwise on the trackpad. Anything can ask for one: a CLI, a URL, Shortcuts, Claude Code hooks, and a short list of built-in system triggers.

Guiding rule: **keep it simple, like Apple would have.** It works with zero configuration, picks the device itself, and keeps the UI as small as a first-party utility pane. Advanced control lives in the CLI, URL scheme and Shortcuts, never in Settings.

- Runs as a launchd agent the app registers itself (§1, Background agent): launchd starts it at login and after a crash, the CLI starts it again after a Quit, and the same process shows the menu bar item.
- macOS 26+ only, SwiftUI, Liquid Glass through system components only, no third-party packages. Not sandboxed (MultitouchSupport, IOKit, Logi Plugin Service paths, ~/.claude writes). Hardened runtime.
- Team 82K3YC8HVF, bundle `dev.gustaf.Haptic`, CLI `dev.gustaf.Haptic.cli`. XcodeGen, `build.sh`, `notarize.sh`, rinse's `AppUpdater`, GitHub Releases + cask (rinse's pipeline, §11).
- One App Group, only so the sandboxed Control Center extension can read whether haptics are on. The CLI talks over a socket and App Intents run in the app.
- .NET exists only as the bridge plugin, built only inside Apple `container` from `mcr.microsoft.com/dotnet/sdk:10.0`. Nothing .NET is installed on the Mac.
- Sizes, padding and radii are multiples of 4 pt.

Evidence tags used below: **verified** (read in the macOS 27.2 SDK headers, on this Mac, or proven by the spike), **third-party** (someone else's code or probe), **unverified** (needs a spike, listed in §14).

## 1. Architecture

```
haptic CLI ─┐
haptic://  ─┤                         ┌─ MouseBackend ── bridge.sock ── HapticBridge (C#, in Logi Plugin Service) ── MX Master 4
App Intents ┼─> Haptic.app: Player ───┤
Claude hooks┤   (route, rate limit)   └─ TrackpadBackend ── MultitouchSupport MTActuator
Triggers   ─┘
```

| Part | One sentence |
|---|---|
| `Haptic.app` | Owns routing, rate limiting, device state, triggers and every UI surface |
| `Player` (actor) | Turns one request (haptic name + optional device) into plays on backends, through the router and the limiter |
| `HapticBackend` | The protocol each device family implements: its devices with availability, and `play(_:)` |
| `MouseBackend` | Sends a Logitech waveform name over `bridge.sock` to the bridge plugin |
| `TrackpadBackend` | Plays pulse sequences through the private `MTActuator` API (`CreateFromDeviceID`, `Open`, `Actuate`, `Close`, all exported here, verified) |
| `DeviceMonitor` | Publishes mouse presence, trackpads and lid state: IORegistry reads (no Input Monitoring), refreshed on IOKit matching and root-domain interest notifications |
| `ControlServer` | Serves the CLI on `haptic.sock`, which the agent creates and listens on itself |
| `haptic` CLI | Parses arguments, sends one request (starting the agent when nothing answers), prints the answer |
| `HapticBridge` | A minimal C# Logi Actions plugin that raises one plugin event per waveform name it reads |
| `HapticCore` (local Swift package) | Pure logic shared by app and CLI: vocabulary (with each name's trackpad sequence), wire protocol, socket helpers, ordered JSON, the Claude hooks merge and its line diff |

**Socket ownership.** Both sockets live in `~/Library/Application Support/Haptic/` (directory 0700, sockets 0600, same pattern as the spike).

| Socket | Server | Client | Why |
|---|---|---|---|
| `haptic.sock` | Haptic.app, the copy launchd started: removes a stale socket file, binds, listens | `haptic` CLI only | One owner for routing and rate limiting. The CLI never talks to the plugin |
| `bridge.sock` | HapticBridge (inside Logi Plugin Service) | Haptic.app only, one persistent connection | Keeps the plugin a dumb server, as in the spike. The app reconnects with backoff (1 s to 30 s) and immediately when `com.logi.pluginservice` appears in `NSWorkspace.runningApplications` (KVO, verified in the header). Not `didLaunchApplicationNotification`: the service is `LSUIElement` (verified) and Apple's docs say those launches aren't posted |

Any process running as the user can reach both sockets; that's the same trust boundary as the user's own shell, and the worst it can do is buzz. Only the copy launchd started serves `haptic.sock`; any other copy (Finder, Spotlight, `open`, a dev build beside the installed one) never binds it (see below).

**Background agent.** Haptic is a launchd agent, registered by the app itself with `SMAppService.agent(plistName: "dev.gustaf.Haptic.agent.plist")`. The plist ships in `Contents/Library/LaunchAgents/`:

| Key | Value | Why |
|---|---|---|
| `Label` | `dev.gustaf.Haptic.agent` | |
| `BundleProgram` | `Contents/MacOS/Haptic` | The app itself is the agent: one process serves the sockets and shows the menu bar item |
| `RunAtLoad` | true | Haptic runs from login, so built-in triggers and the menu bar item are there without a first request. `register()` also starts it at once |
| `KeepAlive` | `SuccessfulExit`: false | Restarted after a crash or SIGKILL, never after Quit (exit 0) |
| `LimitLoadToSessionType` | `Aqua` | It shows UI |

- **Registration.** launchd sets `XPC_SERVICE_NAME` to the label in the agent's environment; a copy without it (Finder, Spotlight, `open`, LaunchServices, the CLI) never serves. It registers when the agent isn't `.enabled` or the live job's `parent bundle version` (`launchctl print`) differs from its `CFBundleVersion`, starts the agent with `launchctl kickstart gui/<uid>/dev.gustaf.Haptic.agent` (a no-op when it already runs), and exits. Registration makes macOS post its "Background Items Added" notification and lists Haptic under System Settings › General › Login Items & Extensions › Allow in the Background.
- **Serving.** The agent creates the support directory (0700), connects to `haptic.sock` first and exits 0 if something answers (a second copy), otherwise removes the stale file, binds and listens (0600). Exit 0 matters: any other code would make launchd respawn the duplicate every 10 s.
- **Requires approval.** If the user turned Haptic off there, `status` is `.requiresApproval` and launchd won't start it. A copy the user launched opens `SMAppService.openSystemSettingsLoginItems()` and exits; a copy the CLI started (`--start-agent`) never registers or opens anything and exits 78, so the CLI fails at once (§7, §14 Q14).
- **After an update.** amped found that after an update `SMAppService` still reports `.enabled` but launchd refuses to spawn the new executable until the app registers again, and that `register()` alone resubmits the job (unregister then register left it unregistered); see `HelperClient.swift` in amped. On macOS 27 that didn't hold for a changed plist: `register()` on an `.enabled` job kept the old definition (§14 Q13). So on a build change the launched copy awaits `unregister()`, then calls `register()`, and checks `launchctl print` again; if launchd still holds the old build it boots the job out and registers once more. The updater's relaunch goes through LaunchServices and hits this path.
- **Quit** is temporary: the process exits 0 and launchd leaves it down (measured, §14 Q11). The socket file stays behind; the next CLI call finds nothing listening and kickstarts the agent, which replaces the file. Pause Haptics (§6) is the off switch.
- **Tests and `swift run`** bypass launchd: with `HAPTIC_SUPPORT_DIR` set, the app serves without registering. A CLI outside an app bundle (the test build) never starts the agent.
- One registration per user: a dev build that registers takes the label over from the installed copy until the installed copy registers again.

**Backend protocol** (one Swift type per device family; a new source is one new type plus one column in the vocabulary table, §3):

```swift
protocol HapticBackend: Sendable {
    func availability() async -> Availability            // the backend's own state: bridge hello, MTActuator symbols
    func duration(of haptic: Haptic) -> Duration          // how long the device stays busy, for the limiter
    func play(_ haptic: Haptic, on trackpads: [UInt64]) async   // trackpad Multitouch IDs from routing; the mouse ignores them
}
```

`Player` owns routing: it combines each backend's availability with `DeviceMonitor`'s snapshot (mouse connected, trackpads, lid), so the routing tests run with fake backends and a fake snapshot.

## 2. Routing

Automatic, no device picker in normal use. This replaces any "last touched" idea.

| Request | Plays on |
|---|---|
| No device given (default) | The MX Master 4 if it's available; otherwise every available trackpad; otherwise nothing, and the request answers `no_device` |
| `mouse` / `trackpad` | Only that kind (all available trackpads for `trackpad`). Unavailable answers `no_device` with the reason; never a silent fallback to the other kind |

- **Mouse available** = bridge answered `hello` **and** the mouse-connected signal is true (§4).
- **Turned off** in Settings › Devices (`device.mouse`, `device.trackpad`, on by default): that device is unavailable with "The mouse is turned off in Haptic Settings.", so automatic routing skips it and an explicit request answers `no_device`.
- **Trackpads available** = every `AppleMultitouchDevice` with `ActuationSupported = Yes`, minus the built-in one (`MT Built-In = Yes`) while the lid is closed. External Magic Trackpads stay available in clamshell. The built-in is excluded even for an explicit `trackpad` request: nobody can touch it. Both properties are verified on this Mac's built-in trackpad; a Magic Trackpad's properties are unverified (none present).
- **Lid state**: `AppleClamshellState` on `IOPMrootDomain` (`kAppleClamshellStateKey`, IOPM.h, verified; it reads `Yes` on this Mac right now), refreshed on `kIOPMMessageClamshellStateChange` via `IOServiceAddInterestNotification` (bit `kClamshellStateBit`, IOPM.h, verified).
- Two trackpads available (lid open plus a Magic Trackpad): play on both. Haptic can't know which one a finger is on, and a trackpad pulse is felt only with a finger resting on it.
- Paused (§6): every request answers `paused` and plays nothing, whatever sent it. Only Settings' Test buttons still play, because they are an explicit action.

**Rate limiting** (in `Player`, one lane per device kind: the mouse, and the trackpads, which play each request together):

- One haptic plays at a time. While one plays, at most one request waits; a newer one replaces it (latest wins, amped's `LatestWinsQueue` precedent).
- The same haptic within 500 ms of itself collapses into one, so parallel Claude sessions or a trigger storm feel like one event. `tap` is exempt: it is short enough to play every time, so every Space switch is felt.
- Mouse: at least 150 ms between starts (jthaller's unmeasured default) **plus** the waveform's felt length. Both numbers come from the layer 0 measurement (`Scripts/mouse-rate.sh`); until then a play keeps the mouse busy for 750 ms, and a `tap` (`subtle_collision`, the lightest single pulse) for 150 ms.
- Trackpad: the sequence's own length plus 90 ms, with at least 90 ms between pulses (third-party probe; tuned by the feel pass).

## 3. Haptic vocabulary

One semantic vocabulary, the only names any surface accepts. Each name maps to one fixed Logitech waveform and one trackpad pulse sequence. Strength is never Haptic's: Logi Options+ owns the mouse's (a global slider, no API), and the trackpad's comes from the system. The actuation plist scales every pulse by Light/Medium/Firm multipliers (verified); that these follow System Settings › Trackpad › Click is inferred from the names (unverified, check in layer 2).

| Name | Means | Mouse waveform | Trackpad sequence (IDs, ms gaps) |
|---|---|---|---|
| `tap` | Lightest acknowledgement | `subtle_collision` | 3 |
| `click` | A discrete step happened | `sharp_state_change` | 6 |
| `bump` | Something went away | `damp_collision` | 5 |
| `notify` | Something arrived | `happy_alert` | 3, 100, 5 |
| `attention` | Waiting for you | `knock` | 6, 180, 6 |
| `success` | Finished | `completed` | 5, 120, 6 |
| `failure` | Failed | `angry_alert` | 6, 90, 6, 90, 6 |
| `warning` | Needs care soon | `mad` | 2, 90, 2, 90, 2 |
| `ring` | Keeps going (long) | `ringing` | 6 × 6, 120 apart |
| `celebrate` | Something good and big | `firework` | 2, 90, 2, 90, 2, 150, 6 |

The 10 plain names are final. Unused Logitech waveforms: `damp_state_change`, `sharp_collision`, `square`, `wave`, `jingle`; no surface reaches them in v1. The bridge still registers all 15, so adding a name later needs no plugin change.

**Trackpad primitives**, from the `__tpad_act_plist` embedded in this Mac's MultitouchSupport (dumped with `dyld_info -section_bytes __TEXT __tpad_act_plist`, verified). Every actuator profile defines IDs 1 to 6, 15 and 16, and the pairs are identical:

| ID | Profile (typical actuator) | Felt (2026-11-29, built-in trackpad, finger resting, 0 to 3) |
|---|---|---|
| 1 (= 3) | Gaussian pulse, amplitude about 20, 7 ms | 1: 2, 3: 1 (the lightest) |
| 2 (= 4) | Amplitude about 35 plus short sine tones | 2 |
| 5 | Amplitude about 23 | 2 |
| 6 | Amplitude about 48 plus a tone | 3 (clearly the strongest) |
| 15 (= 16) | No pulse, a 6 ms low sine (60 to 100 Hz) | 0, nothing |

So the trackpad has three felt levels (3 light, 1/2/4/5 medium, 6 strong) against the mouse's 15 waveforms; richer meanings are sequences, and 15 and 16 are never used. `MTActuatorActuate(actuator, id, 0, 0, 0)` and `(…, 0, 1.0, 2.0)` felt the same, and so did ID 6 alone against 2 or 3 of them 15 to 30 ms apart: a single pulse is as strong as a pulse gets, and single-pulse names (`tap`, `click`, `bump`) score about 1 where sequences score 2 to 3.

From a Terminal process with no entitlements (lid closed, built-in trackpad), `MTActuatorOpen` returned 0 and `MTActuatorActuate` returned 0 for IDs 1 to 6, 15 and 16, and `kIOReturnNotFound` (0xE00002F0) for 7 to 14, matching the plist. A return of 0 says nothing about feel.

**No public fallback.** If MultitouchSupport's symbols fail to load, trackpads are unavailable ("Trackpad haptics aren't available on this version of macOS."). `NSHapticFeedbackManager` was considered and cut: a third-party probe found it drops taps under 400 ms apart and may be ignored while the app isn't active, which a menu bar app never is.

## 4. Mouse presence

The Logi Plugin Service state file reports `connectedDevices: []` even while haptics work, and `RaiseEvent` succeeds with no mouse, so Haptic never reads either for presence.

| Connection | Signal | Status |
|---|---|---|
| Bluetooth | An `IOHIDDevice` with VendorID 0x046D and ProductID 0xB042 (MX Master 4) or 0xB048 (MX Master 4 for Business), read from the IORegistry without opening it (no Input Monitoring), with arrival and removal via `IOServiceAddMatchingNotification` | IDs from Options+'s own device catalog; no Bluetooth MX Master on this Mac to confirm. Whether a sleeping mouse stays in the IORegistry is layer 0 |
| Logi Bolt | Only the receiver is visible: "USB Receiver", 0x046D/0xC548. The paired mouse is behind it, so presence of the receiver doesn't prove the mouse is on. A Unifying receiver (0x046D/0xC52B, also plugged in here) can't pair an MX Master 4 and never counts | **Decided for v1:** a Bolt receiver (0xC548) present counts as "mouse connected". A HID++ query on the receiver's vendor interface (usage page 0xFF00) for the paired mouse's online state, without Input Monitoring and alongside Options+, is a later improvement, not v1 |

The heuristic fits the common case (receiver in the dock, lid closed) and fails only when the receiver is plugged in and the mouse is off, where the buzz is lost instead of going to the trackpad. `haptic play x --device trackpad` remains the override.

## 5. Bridge plugin

**What it is.** The spike, renamed and tightened: `name: HapticBridge` (the Marketplace rules ban names ending in "Plugin" and containing "Logi"), `displayName: Haptic`, `HasNoApplication`, `UsesApplicationApiOnly`, `pluginCapabilities: [HasHapticMapping]`, 15 events each mapped to the same-named waveform under `DEFAULT` (so future Logitech haptic devices get them without a change).

**Protocol** on `bridge.sock`, one line per message, many messages per connection (the spike handled one per connection):

```
→ hello              ← ok HapticBridge 0.1.0
→ knock              ← ok
→ nope               ← error: unknown waveform 'nope'
```

The bridge knows nothing about the vocabulary, routing or rate limits. `Unload` closes open connections as well as the listener: without that, a connection made before a reload kept answering from the unloaded instance (seen in layer 1), so the app would never reconnect.

**Install path.** Three options:

| Option | Install | Update | Uninstall | Evidence |
|---|---|---|---|---|
| **A. `.link` into the app bundle** (recommended) | App writes `Plugins/HapticBridge.link` containing `/Applications/Haptic.app/Contents/Resources/HapticBridge/`, then opens `loupedeck:plugin/HapticBridge/reload` | Automatic: the plugin ships inside the app. After an update swaps the bundle, the next launch sees `hello` report an old version and opens the reload link | The cask's `uninstall delete:` removes the link; the service drops the plugin at its next restart. No Remove button (decided); the README gives the one `rm` for drag-to-Trash users | Proven by the spike on Logi Plugin Service 6.4.3 (loaded from a `.link`). Whether developer mode was involved is unknown: `logiplugintool devmode` was never run and `LoupedeckSettings.ini` has no such key, but its state wasn't checked (layer 0). Logitech documents `.link` as the development mechanism, not for end users |
| B. Bundled `.lplug4`, opened once | `open Haptic.lplug4`; Options+ shows its install UI | A new install prompt every time the plugin changes, and the plugin can drift from the app version | Through Options+ only | Logitech's documented user path; prompt wording and any "unverified plugin" warning unverified |
| C. App copies the plugin folder into `Plugins/HapticBridge/` | Silent copy plus reload | Copy on version mismatch | Delete folder | Mirrors what the installer extracts, but skips the installer itself; unverified |

Choose A: no extra dialogs, the bridge always matches the app, and it's proven. Its costs:

- **Path stability.** Install only when Haptic runs from `/Applications`. Translocated or elsewhere: Connect… is disabled and the row reads "Move Haptic to the Applications folder to use your mouse." On every launch, rewrite a link that points somewhere else.
- **Dangling link** after the app is trashed without the cask: measured in layer 3 with a reload (not a service restart), the service logs "Cannot load plugin 'hapticbridge' because plugin package directory does not exist" in `HapticBridge.log` and keeps running; Haptic then shows "The Logi Options+ bridge didn't start." Startup with a dangling link is still untested.
- **Swap under a loaded DLL**: rinse's updater swap script (`mv` target to backup, `mv` staged to target, `rm -rf` backup, verified) unlinks the old DLL while the service has it loaded. An unlinked file stays readable to the process that holds it, so the old bridge keeps working until the reload; whether the service re-reads it lazily is unverified (layer 3: update with the bridge loaded).
- Fallback to B if a future Logi Plugin Service stops honouring links.
- Cleanup: the spike's live `HapticSpike.link` points into a scratchpad a reboot can clear. Layer 0 removes it once its measurements are done; Connect also deletes it if present.

**States** (shown in Settings › Devices, highest first). Once the link exists, the menu's problem row (§6) also shows the first three failing states and "Bridge didn't load"; "Bridge not installed", "Bridge outdated" and "Mouse not connected" never reach the menu:

| State | Detected by | Shown | Action |
|---|---|---|---|
| Options+ not installed | No `/Applications/Utilities/LogiPluginService.app` | "Logi Options+ isn't installed." | Get Logi Options+… (opens logitech.com) |
| Plugin service not running | No running `com.logi.pluginservice` | "Logi Options+ isn't running." | Open Logi Options+ |
| Bridge not installed | No `HapticBridge.link` | "Connect Haptic to Logi Options+ to use your mouse." | Connect… (alert explains what's written where) |
| Bridge didn't load | Link present, no `hello` 5 s after reload | "The Logi Options+ bridge didn't start." | Try Again, Show Log (`Logs/plugin_logs/HapticBridge.log`) |
| Bridge outdated | `hello` version differs from the bundled one | Nothing | Reload silently |
| Mouse not connected | §4 signal false | "MX Master 4 isn't connected. Haptics play on the trackpad." | None |
| Ready | All of the above pass | "Ready" | Test |

Options+ may also hide per-plugin haptics or set strength to Off; Haptic can't see either. The Test button's footer says: "Didn't feel it? Check Logi Options+ › MX Master 4 › Haptic Feedback."

## 6. Surfaces

| Surface | What it is |
|---|---|
| Menu bar | `NSStatusItem` + `NSMenu`, SF Symbol only |
| Menu | amped's rows: a badge row, toggle rows, then Settings and Quit (below) |
| Settings | One window with toolbar tabs General, Devices and Triggers (the `TabView` of rinse, amped and tape), each a grouped `Form` sized to its content |
| Claude Code sheet | The settings.json diff and Install/Remove confirmation |
| System prompts | Calendar full access, only when its trigger is turned on. Nothing else: no Input Monitoring, Accessibility or Bluetooth |

No onboarding window, no notifications, no Dock icon (`LSUIElement`). First launch by the user opens Settings once, where the Devices tab is the setup. Reopening the app (Finder, Spotlight) opens Settings, using rinse's app-menu workaround and its activation policy switch while Settings is open.

**Same as amped:** `NSStatusItem` + `NSMenu` with SwiftUI rows in `NSHostingView` items (amped's `StatusMenu` and `MenuRows`, copied with their sizes, highlight and switch), so Haptic's menu looks like its neighbours in the menu bar.

### Menu bar icon

`sensor.radiowaves.left.and.right` (decided), template, drawn with variable value 1; paused draws it at 0, so the ring stays solid and the waves dim. One constant, `menuBarSymbol`. Accessibility label "Haptic" / "Haptic, off".

### Menu

```
(◉) Haptics                       click toggles pause
    On · MX Master 4
(!) Logi Options+ Isn't Running   only when something needs fixing; opens Settings
    Open Haptic Settings to fix
──
Install Haptic 0.x and Relaunch   only when an update is staged
Haptic Settings…              ⌘,
Quit Haptic                   ⌘Q
```

Haptics row: the menu bar symbol in an accent-coloured circle (grey while paused), subtitle "On · MX Master 4", "On · Built-in Trackpad", "On · Magic Trackpad", "On · No haptic device" or "Off". When something needs fixing, a second badge row says what ("Allow Haptic in the Background" while the agent needs approval; once the link exists, the mouse's §5 states such as "Logi Options+ Isn't Running") and opens Settings. A trackpad-only user, who never connects the bridge, never sees the mouse ones. No test or device items: Settings has Test, and routing is automatic.

No trigger toggles: they appear in the menu only while there are 3 or fewer (§10), and every Mac has at least 4 (Switching Spaces, Connecting a display, Calendar events starting, Ejecting a disk), so the rule resolves to none and the layer 3 Switching Spaces row was removed.

**Pausing** (clicking the Haptics row) is the in-the-moment silence (meetings). The row stays open like Control Center's and its subtitle reads "Off". It persists until resumed, and resuming plays one `tap` on the current device as confirmation (pausing plays nothing). It exists in this menu and as the Control Center toggle "Haptics" (`HapticControl`): no `haptic pause|resume`, URL, intent or Focus filter in v1.

### Settings (toolbar tabs, 480 pt wide, the window titled by the selected tab)

Tabs in order General (`gearshape`), Devices (`computermouse`), Triggers (`bolt`); the selected tab persists (`settingsTab`) and starts on Devices. The menu's problem row opens Settings on the tab with the fix: General while the agent needs approval, otherwise Devices.

**Devices**

| Row | Content |
|---|---|
| MX Master 4 | State text from §5, its action button, Test, an on/off switch. Off: "Off. Haptics won’t play on your mouse." in place of the state text, no Test |
| Trackpad | "Built-in Trackpad" / "Magic Trackpad" / both, "Unavailable while the lid is closed" when that's why, Test. No actuating trackpad at all: "No Force Touch trackpad", no Test. An on/off switch; off reads "Off. Haptics won’t play on your trackpad.", no Test |
| Footer | "Haptic plays on your mouse when it's connected and on, otherwise on your trackpad. Strength follows Logi Options+ and Trackpad settings." |

Test plays `click` on that device even when paused or not the current target.

**Triggers**: one toggle per row of §10, labelled as in its first column. No haptic names, waveform or device pickers. A trigger whose hardware is absent (battery on a desktop) is hidden. Calendar with access denied or restricted shows "Calendar access is off." with Open System Settings… in place of its toggle; turning it on asks for access (only then), and a refusal leaves it off.

**Claude Code** (in the Triggers tab): one row titled Claude Code whose subtitle and button follow the state: Not set up ("Feel it when Claude Code needs you or finishes.", Set Up…), Set up ("Plays when Claude Code needs you or finishes.", Remove…), Needs update (Haptic's handlers differ from what this build would write: a new version, the app moved, the command-line tool installed or removed). Needs update never waits for the user: at launch, whenever the command-line tool's state changes and when the row appears, Haptic rewrites its own handlers (`refreshInstalledHooks`) with the same backup and safe merge as Set Up, and never installs hooks that weren't there. Only a failed refresh shows, with the reason and Retry; a file that changed mid-write is left alone and logged. Invalid JSON or a `hooks` value of the wrong shape shows the problem with Show in Finder. The button opens the diff sheet (§8). Hidden entirely when `~/.claude` doesn't exist.

**General**: a "Show menu bar icon" switch (on by default), a hint on adding the Control Center control, a "Haptic needs to run in the background." row with Open System Settings… (`SMAppService.openSystemSettingsLoginItems()`), shown only while the agent is `.requiresApproval`, a "Command-line tool" row, and a Version row (it becomes rinse's Updates section with the updater). The row shows Installed with the path when `/opt/homebrew/bin/haptic` or `/usr/local/bin/haptic` resolves to this bundle's `Contents/Helpers/haptic`; otherwise Install… links `/usr/local/bin/haptic` to it (§7). Something else already at `/usr/local/bin/haptic` gets a Replace confirmation first; an error shows in the row's subtitle, a cancelled password prompt changes nothing. A link to a `…/Haptic.app/Contents/Helpers/haptic` that isn't this bundle (the app moved or was deleted) is repointed on its own when `/usr/local/bin` is writable; when it needs a password the row shows Update… instead.

Cut on purpose: default device, per-trigger waveform, intensity, rate limit, socket paths, an About tab.

There is no Open at login setting. The agent (§1) replaces it: launchd starts Haptic at login and after a crash, and after a Quit the next CLI call or app launch starts it again. Haptic's only background entry is under Login Items & Extensions › Allow in the Background.

### Launch and quit

| Case | Behaviour |
|---|---|
| User launches the app, agent not running | The launched copy registers if needed, starts the agent with `launchctl kickstart`, sends a `settings` request (the agent opens Settings, as on a reopen) and exits (§1) |
| User launches the app, agent running | LaunchServices reopens the running agent (unverified that it treats a launchd-spawned process as the running instance, §14): open Settings |
| CLI or Claude hook | When `haptic.sock` doesn't answer, the CLI runs its app bundle's executable with `--start-agent` and waits for its exit code: that copy registers if needed and kickstarts the agent, never opens System Settings or Settings, and doesn't count as the first launch |
| URL or Intent | Delivered to the running agent; when none runs, see §14 |
| Quit | Stops triggers and closes `bridge.sock`; the agent exits 0 and stays down. The next CLI call or Claude hook starts it again (URL and Intent: §14 Q9); Pause is the way to stay silent |

## 7. CLI

Installed by the cask as `binary "#{appdir}/Haptic.app/Contents/Helpers/haptic"`. Without the cask, Settings › Install… runs `mkdir -p /usr/local/bin && ln -sfn <bundle>/Contents/Helpers/haptic /usr/local/bin/haptic` through `NSAppleScript` `do shell script`, adding `with administrator privileges` (the standard password prompt) only when `/usr/local/bin` is missing or not writable. The CLI resolves its own symlink to find the bundle (`--start-agent`). It lives in `Contents/Helpers`, not `Contents/MacOS`: on a case-insensitive volume `haptic` would collide with the app's `Haptic` executable.

```
haptic play <name> [--device mouse|trackpad] [--quiet]
haptic list                      names and their meaning
haptic status [--json]           version, paused, current target, bridge state, each device and why it is unavailable
```

- No device means automatic (§2). There is no `auto` value to type.
- When nothing answers on `haptic.sock`, the CLI runs `Contents/MacOS/Haptic --start-agent` of the bundle it lives in (registers if needed, kickstarts; about 0.2 s), waits up to 5 s for the socket and retries once. That copy exits 78 when the agent needs approval: "Haptic isn't allowed to run in the background. Open Haptic to allow it in System Settings." and exit 1. Anything else (a CLI outside an app bundle): "Haptic isn't running. Open Haptic once to set it up." and exit 1.
- `HAPTIC_SUPPORT_DIR` (tests) points the CLI at another `haptic.sock`.
- Trigger toggles have no CLI: they are Settings toggles.
- Exit codes: 0 accepted or paused (paused prints a note to stderr), 1 no device or app unreachable (message on stderr), 64 usage error or unknown name (checked in the CLI against HapticCore).
- `--quiet` prints nothing and always exits 0, even for no device, an unreachable app or a usage error. Claude hooks use it, so a closed lid with the mouse off never shows a hook error.
- Wire format on `haptic.sock`: one JSON line each way, `{"v":1,"cmd":"play","haptic":"success","device":"mouse"}` → `{"ok":true,"played":["mouse"]}` or `{"ok":false,"error":"no_device","message":"MX Master 4 isn't connected."}` or `{"ok":false,"error":"paused"}`. The app answers when `Player` accepts the request, not after it plays, so the CLI never waits out a `ring`. A request collapsed into an identical one or replaced while waiting (§2) still answers `ok` with the devices it was routed to: the caller asked for a buzz and one was felt.

## 8. Claude Code hooks

Fixed mapping, matched by Claude Code itself (`matcher` on Notification types), one `haptic play` per entry, `async: true` so Claude never waits (Claude Code's hooks reference: "runs in the background without blocking"; not yet seen in a live session). Haptic doesn't parse hook stdin.

| Event | Matcher | Haptic |
|---|---|---|
| `Notification` | `permission_prompt\|elicitation_dialog` | `attention` |
| `Notification` | `idle_prompt` | `notify` |
| `Stop` | (none) | `success` |
| `StopFailure` | (none) | `failure` |

Each handler: `{"type": "command", "command": "'/Applications/Haptic.app/Contents/Helpers/haptic' play attention --quiet 2>/dev/null; exit 0", "async": true}`. When the command-line tool is installed (General shows Installed), the handlers call that link (`'/usr/local/bin/haptic' play …`) instead, so they survive the app moving; the bundle path is the fallback. The redirect and `exit 0` keep a hook silent after Haptic is deleted without Remove; the path still matches step 3. `PermissionRequest` is left out so a permission prompt can't buzz twice (§14 Q8). Tool events are left out: they fire constantly. The reference also lists `agent_needs_input` and `elicitation_url_dialog` among Notification types; they stay out until it's clear whether they overlap `permission_prompt`.

**Merge into `~/.claude/settings.json`** (user level only; the file already has hooks on 10 events here):

1. Read the file. Missing: start from `{}`. Invalid JSON, or `hooks` that isn't an object or an event that isn't an array: refuse, say so, offer Show in Finder. Symlink: edit the target.
2. Parse with HapticCore's own strict parser into an order-preserving value (Foundation's `JSONSerialization` and `JSONDecoder` accept trailing commas, which Claude Code rejects). Strings and numbers keep their source text, the indent comes from the file and the trailing newline is kept, so a file in Claude Code's layout (`JSON.stringify` with 2 spaces plus a newline, as here) renders back byte for byte; any other layout is rewritten in that one, which the diff shows. Remove can't tell an event or `hooks` that was empty before the install from one that was absent, so `"hooks": {}` or `"Stop": []` in the original is dropped by Remove (the backup still has it).
3. Remove Haptic's own handlers: any handler whose `command` contains `/Haptic.app/Contents/Helpers/haptic` or starts with `'/usr/local/bin/haptic' play ` or `'/opt/homebrew/bin/haptic' play `, so switching between the two paths reads as Needs update; drop a matcher group left empty by that, and an event or the `hooks` object only when that removal emptied it. Never touch anything else.
4. Install: append one matcher group per row above to each event's array.
5. Show the sheet: a diff of before and after with 3 lines of context and ⋯ between hunks (monospaced, added lines green, removed red), with Set Up / Remove and Cancel.
6. On confirm, re-read and compare the bytes with step 1. Changed: recompute and show the sheet again, saying the file changed. Unchanged: copy the original to `settings.json.haptic-backup` (one, overwritten), write to a temp file in the same folder with the original's mode and rename over.

`ClaudeHooksTests` covers this on fixture files (install then remove returns the original bytes, idempotent reinstall, key order and foreign handlers, invalid JSON and wrong shapes refused, a change between diff and confirm, mode, backup, symlink, missing file). Install then remove on a copy of this Mac's real settings.json also returned identical bytes; the real file itself has not been written.

Remove is the same flow with step 4 skipped. "Needs update" is a reinstall. A cask uninstall leaves the hooks (silent, see above) and the backup file in `~/.claude`; only Remove takes them out, and `zap` never touches `~/.claude`.

## 9. URL scheme and App Intents

**URL** (`haptic://`, handled in the app delegate; never opens a window, invalid input is a logged no-op under category `url`):

```
haptic://play/<name>[?device=mouse|trackpad]
```

Browsers ask before opening a custom scheme, and the worst a link can do is buzz.

**App Intents** (in the app target):

| Intent | Parameters | Notes |
|---|---|---|
| Play Haptic | Haptic (`AppEnum` of the 10 names), Device (optional: Mouse, Trackpad; empty means automatic) | `supportedModes = .background` (`openAppWhenRun` is deprecated in 26) |

The two `AppEnum`s (`HapticName`, `HapticDevice`) mirror `Haptic` and `DeviceKind` in the app target: the metadata extractor rejects enums from another module ("enums implemented in an imported framework or library are not supported"). An `AppShortcutsProvider` exposes Play Haptic with one phrase.

**Which process plays.** The agent checks in with LaunchServices as a running `UIElement` app (`lsappinfo`), so a URL goes to it while it runs (verified: `open -g haptic://play/nope` logged in the agent's pid, one process, nothing came forward), and it plays through its own `Player`. A copy LaunchServices starts when no agent runs (`LaunchDelegate`) never opens Settings for a URL or intent launch (`launchIsDefaultUserInfoKey` false, or a URL arrived): it forwards each request by running the bundled CLI with `--quiet`, which starts the agent the CLI's way, and exits after 10 s. A user's launch still hands off as before. A Shortcuts automation (Focus, time, app, battery) running Play Haptic covers what the built-in triggers don't.

## 10. Built-in triggers

Trigger toggles appear in the menu only while there are 3 or fewer; with more, they live in Settings only. With the 10 below (fewer without a battery or Spaces) the menu shows none. Settings › Triggers groups them in sections Desktop, Sound and Video, Power and Other (`TriggerSection`), then Apps for the Claude Code row.

Toggles only, one per row (a display or power row covers connect and disconnect), fixed haptic each, each stored under its `Trigger` raw value in user defaults. Every trigger but Switching Spaces fires through `TriggerOutput`: the same haptic within 2 s fires once (volume and window snapping skip that window and lean on `Player`'s limiter: 150 ms between mouse taps, 500 ms between other repeats), nothing fires while the Mac or its displays sleep (`willSleep`, `screensDidSleep`) or for 5 s after they wake, and only transitions fire, never the state found at launch. Each has a behavioural test with a fake source (`TriggerTests`).

| Trigger | API (verified in SDK headers) | Haptic | Default |
|---|---|---|---|
| Switching Spaces (built in layer 3) | `NSWorkspace.activeSpaceDidChangeNotification` (NSWorkspace.h, 10.6); fires on the leading edge, ignores repeats within 30 ms (several displays changing together) and the 2 s after launch or wake; logs the notification-to-accepted delay (category `spaces`) | `tap` (one short pulse on both devices, so quick switches each tap) | On |
| Connecting a display | `CGDisplayRegisterReconfigurationCallback` with `kCGDisplayAddFlag` / `kCGDisplayRemoveFlag` (CGDisplayConfiguration.h); external displays only (`CGDisplayIsBuiltin`), tracked as a set seeded from `CGGetOnlineDisplayList` so a removal counts only for a display that was added | `notify` / `bump` | On |
| Connecting power | `kIOPSNotifyPowerSource` notify key + `IOPSGetProvidingPowerSourceType` (IOPowerSources.h); fires only when the source type changes | `tap` / `bump` | On (laptops: an `InternalBattery` in `IOPSCopyPowerSourcesList`) |
| Low battery | `kIOPSNotifyLowBattery` + `IOPSGetBatteryWarningLevel` (IOPowerSources.h); fires on entering each higher level (early, then final) | `warning` | On (laptops) |
| Calendar events starting | EventKit `requestFullAccessToEvents` (macOS 14); a timer for the next start within 24 h, replanned on `EKEventStoreChanged`, `NSCalendarDayChanged`, wake and any user defaults change (the toggle). Skips all-day, already started and declined events | `attention` | Off (needs Calendar access; asks when turned on) |
| Snapping a window | Spaces (`dev.gustaf.Spaces`) posts `DistributedNotificationCenter` `dev.gustaf.Spaces.windowSnapped` (no payload, `deliverImmediately`) on a completed snap only; Haptic observes it and Spaces doesn't depend on Haptic. The row shows only while `urlForApplication(withBundleIdentifier:)` finds Spaces | `bump` | On |
| Taking a screenshot | `NSMetadataQuery` in `NSMetadataQueryUserHomeScope` for `kMDItemIsScreenCapture == 1` created after launch, firing on `NSMetadataQueryUpdateAddedItemsKey`. The attribute isn't in the SDK headers but is in the Spotlight schema (`mdimport -A`); home scope covers any save location in the home folder (Desktop default, iCloud Drive). Spotlight results should need no Desktop or Full Disk Access (no prompt at launch; a live screenshot under the agent is unverified) | `click` | On |
| Changing the volume | `kAudioHardwareServiceDeviceProperty_VirtualMainVolume` (AudioHardwareService.h, works where a device has only channel volumes) and `kAudioDevicePropertyMute` on the default output, listeners following `kAudioHardwarePropertyDefaultOutputDevice`. A tick when the volume crosses a 1/16 step (one volume key press), so a slider drag ticks per step at most; reaching 0 or 100 % bumps; mute taps (not at 0 %); switching device is quiet | `tap` per step, `bump` at the ends | On |
| Using the microphone or camera | `kAudioDevicePropertyDeviceIsRunningSomewhere` on the default input (following `kAudioHardwarePropertyDefaultInputDevice`) or `kCMIODevicePropertyDeviceIsRunningSomewhere` on any `kCMIOHardwarePropertyDevices` camera (CMIOHardwareDevice.h); no permission needed. Running is device wide, so when the default input is also the default output (a headset) only cameras count, else playback would read as the microphone | `attention` on / `tap` off | On |
| Ejecting a disk | `NSWorkspace.didUnmountNotification` (NSWorkspace.h); only volumes directly in `/Volumes` whose name doesn't start with a dot, so system and Time Machine snapshot mounts don't count. Fires when the disk is safe to unplug; it also fires for unmounts the user didn't start (disk images, shares dropping), hence off | `bump` | Off |

Display callbacks also fire on sleep, wake and clamshell changes; ignoring the built-in display covers the lid, and the sleep and wake quiet covers the rest. Calendar needs `NSCalendarsFullAccessUsageDescription` and, under hardened runtime, `com.apple.security.personal-information.calendars`.

**Dropped:**

| Asked for | Why dropped | Instead |
|---|---|---|
| Focus change | `INFocusStatusCenter` has only `focusStatus`, `authorizationStatus` and `requestAuthorization` and no change notification (header verified). It's built for communication apps deciding whether to notify; how changes would be delivered is unverified | A Shortcuts automation "When a Focus turns on" running Play Haptic |
| Timer done | The Clock app's timers have no API, and the macOS SDK has no AlarmKit (verified) | `sleep 300; haptic play ring` |
| Screen lock, other apps' notifications | Only undocumented distributed notifications or nothing | None |

Shortcuts automations on the Mac arrived in macOS 26 (Focus, battery level, display, folder and app triggers per several reviews); confirm the exact trigger list in the Shortcuts app before the README relies on it.

## 11. Project and build

```
haptic/
  project.yml            Haptic (app) and haptic (tool) targets, xcodegen; amped/rinse layout
  build.sh notarize.sh SHIPPING.md README.md LICENSE .env.example .gitignore
  Packages/HapticCore/   pure logic + tests (tape's TapeCore pattern)
  Sources/               the app
  CLI/                   main.swift
  Bridge/                src/ (C#), build.sh, dist/ (built output, see Q4)
  Resources/             AppIcon.icon, Info.plist, Haptic.entitlements, dev.gustaf.Haptic.agent.plist
  docs/                  flow.md (this plan, once agreed), RELEASING.md
  .github/workflows/     ci.yml, release.yml, label-external.yml (rinse copies)
```

- The `haptic` tool target is copied into `Contents/Helpers` (XcodeGen `copy: destination: wrapper, subpath: Contents/Helpers`, signed by its own target as amped does with its helper).
- `Resources/dev.gustaf.Haptic.agent.plist` reaches `Contents/Library/LaunchAgents/` through an XcodeGen copy-files phase (`destination: wrapper`). Not a post-build script like amped's: on an incremental build the script copied a changed plist after signing, and `register()` failed with code signing error -67054.
- A post-build script copies `Bridge/dist/` (the plugin's `bin/`, `metadata/`, `events/`) into `Contents/Resources/HapticBridge/`. Xcode never runs `container`. DLLs aren't Mach-O, so notarization ignores them; codesign seals them as resources.
- `MultitouchSupport` is loaded with `dlopen` + `dlsym` (Apple-signed system library, allowed under hardened runtime), so a missing symbol makes trackpads unavailable instead of crashing at launch.
- Release: rinse's `release.yml` calling `gustaferiksson/macos-release` (pinned SHA), `name: Haptic`, cask `haptic` with the `binary` stanza (its `/opt/homebrew/bin/haptic` symlink makes the Settings row show Installed, no Install… needed) and `uninstall delete:` for `~/Library/Application Support/Logi/LogiPluginService/Plugins/HapticBridge.link`, `zap` for `~/Library/Application Support/Haptic` and preferences.
- Icon: an `.icon` like rinse, in graphite (decided; clear of the hues the other apps own).

**`Bridge/build.sh`:**

```sh
container run --rm \
  --volume "$PWD/Bridge:/work" \
  --volume "$PWD/.build/nuget:/root/.nuget/packages" \
  --workdir /work/src \
  mcr.microsoft.com/dotnet/sdk:10.0 \
  sh -c 'dotnet build -c Release \
    && dotnet tool install --tool-path /tmp/t LogiPluginTool --version 6.4.2.3599 \
    && /tmp/t/logiplugintool pack ../bin/Release /tmp/HapticBridge.lplug4 \
    && /tmp/t/logiplugintool verify /tmp/HapticBridge.lplug4'
rsync -a --delete Bridge/bin/Release/ Bridge/dist/
```

The csproj keeps the spike's shape (`LogiPluginApi` 6.4.2.3567 with `ExcludeAssets="runtime"`, net10.0, `Deterministic`) and has no template PostBuild (it would write a `.link` and run `open` inside Linux). `pack` + `verify` are a lint; the `.lplug4` is kept only if option B is ever needed. Top-level `build.sh` runs `Bridge/build.sh` only when `Bridge/src` is newer than `Bridge/dist`.

## 12. Build and test plan, in layers

Each layer works end to end before the next starts. Tests sit where modules meet; the Claude settings merge also gets unit tests (data integrity).

| Layer | Builds | Done when |
|---|---|---|
| 0. Measure (spike) | Nothing new. `rate.sh` at 50, 100, 150, 250 ms per waveform; each waveform's felt length; whether raises queue or drop; whether a raise reaches a sleeping mouse (Bluetooth and Bolt) and whether a sleeping Bluetooth mouse stays in the IORegistry; whether Options+ lists the events or can disable them; why the log says "30 events added" for 15; service restart behaviour; `logiplugintool devmode` state | Numbers recorded in `docs/flow.md` §2 and §3; spike link removed |
| 1. CLI → app → mouse | First: prove socket activation for the `SMAppService` agent with `BundleProgram` (proved, then dropped: §14 Q1). Then `HapticCore` (vocabulary, wire protocol), `HapticBridge` + `Bridge/build.sh`, app with `MenuBarExtra` running as the agent, `ControlServer`, `MouseBackend`, `Player` (mouse only), CLI `play`, `list` and `status`, bridge installed by hand via `.link` | `haptic play attention` buzzes the MX Master 4 from a cold start (the CLI starts the agent) |
| 2. Trackpad and routing | `TrackpadBackend` (MTActuator), `DeviceMonitor` (HID, multitouch, clamshell), automatic routing and limiter. Feel pass over IDs 1 to 16 and the §3 sequences | Built (routing, limiter, monitor; routing tests with fake backends and a fake snapshot). Feel pass: `Scripts/feel.sh`. Done when: lid closed: plays on mouse; receiver unplugged + lid open: trackpad; `--device` overrides; table rewritten from the feel pass |
| 3. Bridge lifecycle and Settings | Connect / reload / version check, the §5 state table, Settings window, menu, Test buttons, agent approval state, `-settingsSnapshot` render hook (tape's pattern), and the Switching Spaces trigger pulled forward from layer 4 | Built. `Haptic -settingsSnapshot <dir>` on a Debug build renders Settings for every §5 state (light and dark), the menu from its real row views (separators and Settings/Quit imitated, since off screen AppKit can't draw a standard menu), and the menu bar symbol on and paused. Live: Ready, Bridge not installed (link moved), Starting and Bridge didn't load (link at a missing folder) reproduced and logged under category `bridge`; Options+ not installed and not running only rendered (quitting the service wasn't done). The link string Connect writes (`<bundle>/Contents/Resources/HapticBridge/`) loaded the packaged bridge from `dist/Haptic.app`; Connect itself only runs from `/Applications` and wasn't exercised |
| 4. Integrations | URL scheme, App Intents, Claude hooks installer and sheet, built-in triggers, Calendar permission flow | Built. 49 tests pass, among them `ClaudeHooksTests` (merge on fixture files) and `TriggerTests` (each trigger with a fake source). `-settingsSnapshot` renders the Triggers tab (laptop, desktop, Calendar denied, each Claude Code state, no `~/.claude`) and the hooks sheet (set up, remove, changed while reviewing), light and dark. Live: a warm `haptic://` URL reached the running agent. Unverified: a cold URL or intent launch, Play Haptic run from Shortcuts, the Calendar prompt and event timing, a real hooks install, and the display, power and disk triggers on hardware |
| 5. Ship | Icon, updater, cask, CI, README | A tagged release installs via the cask and updates itself |

**Behavioural tests** (`swift test --package-path Packages/HapticCore`, plus an app-level test target):

- CLI ↔ app: run the built `haptic` against a `ControlServer` with fake backends in a temp support directory (`HAPTIC_SUPPORT_DIR`, test-only), assert what each fake received: routing table of §2 (mouse present or not, lid open or closed, explicit device), paused, `no_device` exit code, latest-wins under a burst of 20 requests.
- App ↔ bridge: a fake `bridge.sock` server in the test asserts the lines `MouseBackend` sends, the `hello` version check, and reconnect after the server restarts.
- Claude merge (unit, critical): fixtures shaped like the real file (other hooks on 10 events, unknown keys): install then remove returns the original bytes; reinstall is idempotent; foreign handlers and key order untouched; invalid JSON refused; file changed between diff and confirm triggers a new diff.
- Each test lands in the layer that creates its seam: CLI ↔ app and app ↔ bridge in layer 1, the routing cases in layer 2, the Claude merge in layer 4.
- The real bridge and real hardware are checked by hand (`buzz.sh`, Test buttons): felt output can't be asserted.

## 13. Future backends

Each is one new `HapticBackend` type plus one column in §3; none is v1.

- **Game controllers**: `GCDeviceHaptics` → `CHHapticEngine` (verified in SDK headers), explicit `--device controller` only. Unverified which controllers expose localities on macOS and whether a background app may play.
- **Other Logitech haptic devices** (MX Master 4 for Business 046d_b048, Spotlight 2 046d_b506 in Options+'s catalog): the bridge's `DEFAULT` mapping already covers them; only presence IDs are new.
- **iPhone / Apple Watch: out of scope.** Neither plays haptics in the background without a push and a second product.

## 14. Open questions and risks

1. **`haptic.sock` path (resolved: socket activation dropped).** Socket activation worked (layer 1 probe: `launch_activate_socket` handed over the listener, SIGSEGV respawned, SIGTERM didn't), but launchd doesn't expand `~` in `SockPathName`, so the plist had to carry `/Users/gustaf/...` literally; and triggers waited for a first request after login. The respawn throttle remains (Q11). The agent now runs at load and binds `haptic.sock` itself (§1).
2. **Mouse timing unmeasured.** Minimum gap, per-waveform length, and whether `RaiseEvent` queues or drops (layer 0, `Scripts/mouse-rate.sh`: each name's waveform 4 times at 250, 150, 100 and 50 ms gaps, straight to the bridge).
3. **`.link` longevity.** Documented for development only; a Logi Plugin Service update could stop honouring it. Dangling-link behaviour after the app is trashed is unknown. Fallback: option B.
4. **Bridge build in CI.** rinse's workflows run on the `xcode-27` runner label, and whether that runner can start Apple `container` (it needs virtualization) is unknown. Recommendation, which works either way: commit `Bridge/dist/` (a few files, tens of KB) built locally, and have an `ubuntu-latest` job rebuild it in the same `dotnet/sdk:10.0` image and fail if it differs. Alternative: that job uploads an artifact the release consumes, which needs a change to the shared `macos-release` workflow.
5. **Trackpad feel unverified.** The ID table comes from the plist and third-party probes; with no public fallback, a macOS update that breaks MultitouchSupport leaves mouse-less users with nothing until Haptic is fixed. `Scripts/feel.sh` plays IDs 1 to 16 and each §3 sequence with a label and a 2 s pause; `.build/actuate <id> [<gap ms> <id> ...]` tries a new sequence.
6. **Magic Trackpad.** None here to confirm `ActuationSupported`, `MT Built-In = No` and that `MTActuatorCreateFromDeviceID` drives it.
7. **Private API.** MultitouchSupport can change in any macOS update; `dlsym` limits the damage to trackpads going unavailable.
8. **Claude double fire.** Whether a permission prompt fires both `PermissionRequest` and `Notification` `permission_prompt`; the mapping uses only Notification. Also whether `claude -p` runs should buzz on Stop (they will).
9. **LaunchServices and the agent.** Whether LaunchServices treats the launchd-spawned process as the running Haptic, so a Finder launch, a `haptic://` URL or an App Intent goes to it instead of starting a second copy. When no agent runs, a URL or Intent starts a copy launchd didn't spawn; how that copy hands the request to the agent (forward over `haptic.sock`, then exit) is undecided (layer 4). **Partly resolved:** the agent checks in with LaunchServices (`lsappinfo` lists it as `UIElement` at the agent's pid) and a warm URL reached it. Cold launches (§9, `LaunchDelegate`) forward through the bundled CLI, which starts the agent; that `launchIsDefaultUserInfoKey` is false for a URL or intent launch is unverified, and an intent that arrives more than 10 s after such a launch would find the copy gone.
10. **Menu bar symbol (resolved):** `sensor.radiowaves.left.and.right`, variable value for paused (§6).
11. **Respawn throttle (measured, Developer ID build, macOS 27).** launchd won't spawn a job sooner than 10 s after its previous spawn (`minimum runtime = 10`), and `launchctl kickstart` doesn't bypass it. After a clean exit 0 within 10 s of the spawn, kickstart returned 0 and the socket answered 8.1 s later, 10 s after that spawn; `haptic status` took 8.1 s end to end and succeeded. Kickstart 11 s after such an exit: socket live in 0.10 s. So a Quit after more than 10 s of running restarts at once, and only a Quit within 10 s of a start waits out the rest. Exited with 0, the job stayed down for 15 s (`SuccessfulExit` false); SIGKILL respawned it at once. `ThrottleInterval` could shorten the window; untested. The unregistered path also works: after `launchctl bootout` (kickstart then exits 113), `haptic status` opened the app bundle, which registered the agent, and answered in 0.58 s.
12. **Running from login (decided: `RunAtLoad` true).** `register()` starts the agent at once (launchd logged "Submit job succeeded", the agent served 30 ms later). Starting at login is expected from the key but unverified until the next login.
13. **`register()` after a plist change (resolved).** Rebuilding with `CFBundleVersion` 2 and a plist without `Sockets`, `register()` on the `.enabled` job kept `parent bundle version = 1` and the old `Sockets` entry. Fix (§1): on a build change the launched copy awaits `unregister()` then calls `register()`, verified with `launchctl print`, with bootout plus `register()` as a fallback. Verified with Developer ID builds: build 4 with an `EnvironmentVariables` marker, then build 5 without it; each `Haptic --start-agent` exited 0 in 0.4 to 0.6 s, the live job showed the new `parent bundle version` and gained then lost the marker, `haptic status` answered, and the fallback never ran. After a manual `launchctl bootout`, `haptic status` re-registered and answered in 0.19 s. amped's "unregister then register left it unregistered" didn't reproduce here, likely because it didn't await `unregister()`.
14. **Hooks while approval is needed (resolved, not reproduced live).** The CLI no longer opens the app bundle through LaunchServices: it runs `Contents/MacOS/Haptic --start-agent` and reads its exit code. That copy skips `register()` while `.requiresApproval`, never opens System Settings or Settings, and exits 78; the CLI then fails at once (exit 0 and silent under `--quiet`). Only a user launch opens the Login Items pane. `HandOffTests` covers the CLI side with a stub app executable; the real `.requiresApproval` state needs the Login Items toggle and wasn't reproduced.
