<div align="center">

<img src="docs/images/icon.png" width="128" height="128" alt="Haptic app icon">

# Haptic

**Feel what your Mac is telling you.**

Plays a short haptic on your MX Master 4 or your Force Touch trackpad when something happens on your Mac.

[Website](https://haptic.gustaf.dev) · [Download](https://github.com/gustaferiksson/haptic/releases/latest) · [Install with Homebrew](#install) · Requires macOS 26

</div>

<p align="center">
  <img src="docs/images/settings-devices.png" width="480" alt="Haptic Settings, Devices tab">
</p>

## What it does

Haptic lives in the menu bar and turns events into a tap you feel: a Space switch, a screenshot, a display plugged in, a calendar event starting, or Claude Code waiting for you. Anything can ask for one through the command line, a `haptic://` link or Shortcuts.

It picks the device itself. With an MX Master 4 connected, haptics play on the mouse through Logi Options+; otherwise they play on every Force Touch trackpad you can touch (the built-in one doesn't count while the lid is closed). Strength follows Logi Options+ and your Trackpad settings.

<p align="center">
  <img src="docs/images/menu.png" width="300" alt="Haptic's menu with Haptics on, playing on the MX Master 4">
</p>

| | |
|---|---|
| **Menu bar** | One row shows where haptics play. Click it to turn haptics off, for a meeting say; turning them back on plays a tap. |
| **Control Center** | A Haptics control turns them on or off, so you can hide the menu bar icon in Settings › General. |
| **Triggers** | Switching Spaces, snapping a window with [Spaces](https://spaces.gustaf.dev), taking a screenshot, connecting a display, changing the volume, using the microphone or camera, connecting power, low battery, calendar events starting and ejecting a disk. Each is one switch in Settings › Triggers. |
| **Claude Code** | Settings › Triggers › Claude Code sets up hooks in `~/.claude/settings.json` after showing you the exact diff: `attention` when Claude needs you, `notify` when it's idle, `success` when it finishes and `failure` when it fails. A backup of the file is kept next to it. |
| **Command line** | `haptic play success` from any script. The Homebrew cask links it for you; otherwise Settings › General › Command-line tool does. |
| **Shortcuts** | A **Play Haptic** action, for automations the built-in triggers don't cover. |
| **Background** | Haptic runs as a login item, starts with your Mac and comes back after a crash. |
| **Updates** | Checks GitHub Releases and installs new versions in place. |

<p align="center">
  <img src="docs/images/settings-triggers.png" width="480" alt="Haptic Settings, Triggers tab">
</p>

### Haptics

Every surface uses the same 10 names. Each maps to a fixed waveform on the mouse and a pulse pattern on the trackpad.

| Name | Means |
|---|---|
| `tap` | Lightest acknowledgement |
| `click` | A discrete step happened |
| `bump` | Something went away |
| `notify` | Something arrived |
| `attention` | Waiting for you |
| `success` | Finished |
| `failure` | Failed |
| `warning` | Needs care soon |
| `ring` | Keeps going (long) |
| `celebrate` | Something good and big |

### Playing one yourself

```sh
haptic play attention                    # on the mouse if it's connected, otherwise the trackpad
haptic play success --device trackpad    # only that kind of device
haptic list                              # the names and what they mean
haptic status                            # version, where haptics play and why
```

`haptic play` exits 1 when no device can play it; add `--quiet` to make it silent and always exit 0, as the Claude Code hooks do. If Haptic isn't running, the command starts it.

The same request as a link, from anywhere that opens URLs:

```
haptic://play/success
haptic://play/attention?device=mouse
```

## Install

```sh
brew install --cask gustaferiksson/tap/haptic
```

Or download `Haptic-<version>.zip` from the [latest release](https://github.com/gustaferiksson/haptic/releases/latest) and move `Haptic.app` to `/Applications`. Haptic is signed and notarized, and updates itself.

Open Haptic once. macOS notes that it added a background item; if you turn Haptic off under System Settings › General › Login Items & Extensions, Settings shows how to allow it again.

### MX Master 4

The mouse needs [Logi Options+](https://www.logitech.com/software/logi-options-plus.html). Open Settings › Devices and click **Connect…**: Haptic adds a small plugin, HapticBridge, to Logi Options+, loaded from inside `Haptic.app`, so it updates with the app. This needs Haptic in `/Applications`. If haptics don't reach the mouse, check Logi Options+ › MX Master 4 › Haptic Feedback.

The Homebrew cask removes the plugin when you uninstall. If you drag Haptic to the Trash instead, remove it with:

```sh
rm ~/Library/Application\ Support/Logi/LogiPluginService/Plugins/HapticBridge.link
```

### Trackpad

Trackpad haptics use MultitouchSupport, a private macOS framework, because the public haptics API drops quick taps and may ignore apps in the background. A macOS update could break it; trackpads then show as unavailable and the mouse keeps working.

## Privacy

Haptic is local only. It needs no Accessibility, Input Monitoring or Bluetooth permission, and asks for Calendar access only when you turn on the calendar trigger. There's no account, analytics or telemetry. Its only network access is checking GitHub Releases for updates.

<details>
<summary><b>Building from source</b></summary>

<br>

You need Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and either Apple's [container](https://github.com/apple/container) or the .NET 10 SDK for the Logi Options+ plugin.

```sh
./build.sh      # dist/Haptic.app, ad hoc signed unless .env sets a team
xcodegen generate && xcodebuild -project Haptic.xcodeproj -scheme Haptic -derivedDataPath .build/test CODE_SIGN_IDENTITY=- test
```

Copy `.env.example` to `.env` and set your team and signing identity to build signed. Opening a build registers it as the background item, taking over from an installed copy until that one is opened again.

The Xcode project is generated by XcodeGen and isn't tracked. Releases are tagged and built by GitHub Actions, see [docs/RELEASING.md](docs/RELEASING.md) and [SHIPPING.md](SHIPPING.md). The design and flow spec is [PLAN.md](PLAN.md).

</details>

## License

[MIT](LICENSE).
