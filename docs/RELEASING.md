# Releasing Haptic

Haptic ships as a Developer ID signed and notarized app through GitHub Releases and a Homebrew cask. Installed
copies update themselves: `AppUpdater` checks `releases/latest` on launch, every 24 hours and on wake, downloads
`Haptic-<version>.zip`, verifies its code signature (team `82K3YC8HVF`, identifier `dev.gustaf.Haptic`) and stages
it next to the installed app. "Install Haptic <version> and Relaunch" in the menu or Settings › General swaps it in
and opens the new copy, which registers the new build as the background agent (PLAN.md §1, After an update).

## How the pipeline works

`.github/workflows/release.yml` runs on a `v*` tag and calls the shared `gustaferiksson/macos-release` workflow:

```
git tag v0.2.0  →  push  →  [release.yml]
                              ├─ build.sh         (Developer ID, hardened runtime, timestamp; bridge with dotnet@10)
                              ├─ notarytool       (Apple ID + app-specific password)
                              ├─ ditto → Haptic-0.2.0.zip
                              ├─ gh release create (attaches the zip)
                              └─ bump Casks/haptic.rb in gustaferiksson/homebrew-tap
```

The tag sets the version (`v0.2.0` → `CFBundleShortVersionString` `0.2.0`); the build number is the Actions run
number, and a changed build number is what makes the agent re-register after an update. The updater depends on three
things staying in lockstep: the repo `gustaferiksson/haptic`, the tag format `v<version>`, and the asset name
`Haptic-<version>.zip` (the workflow's `name: Haptic`).

On the runner there is no Apple `container`, so `Bridge/build.sh` runs the same dotnet commands with Homebrew's
`dotnet@10` instead.

## One-time setup

1. Create the GitHub repo `gustaferiksson/haptic` and push `main`. Releases must be public for the updater to see them.
2. `Casks/haptic.rb` in `gustaferiksson/homebrew-tap` holds placeholder `version`/`sha256` lines. The workflow only
   rewrites those two lines and fails if the file is missing.
3. Add the secrets in the haptic repo (same values as the other apps'):

   ```sh
   gh secret set APPLE_CERT_P12 < <(base64 -i ~/Downloads/DeveloperID.p12)
   gh secret set APPLE_CERT_PASSWORD
   gh secret set NOTARY_APPLE_ID
   gh secret set NOTARY_PASSWORD
   gh secret set TAP_GITHUB_TOKEN
   ```

   The preflight step fails the run if any is empty, and the tag must be on `main`.

## Every release

```sh
git tag v0.1.0 && git push origin v0.1.0
gh run watch
```

Existing installs pick it up within a day, or immediately via Check for Updates in Settings › General.

## Notes

- Local builds are stamped `<git describe>-local` and never check for updates on their own (a manual check still
  works). Debug builds never update.
- An install in a folder the user can't write to (for example a root-owned `/Applications` copy) reports that it
  can't update itself, and a manual check opens the releases page instead.
- A downloaded update is only installed through Install and Relaunch, never on Quit: a copy swapped in on Quit would be
  started by launchd at the next login without registering the new build.
- Local release without CI: see [`SHIPPING.md`](../SHIPPING.md).
