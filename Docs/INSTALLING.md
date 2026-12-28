# Installing Cinder

Cinder is an audio burn-in app for Mac. It plays continuous noise or bundled
music through a selected output, with timed sessions and optional rest intervals.

## Requirements

The standard **arm64** package targets Apple Silicon and macOS 14 or later.
[Intel Beta](https://github.com/alienatiz/Cinder/blob/dev/Docs/INSTALLING-INTEL.md)
targets 64-bit Intel Macs running macOS 14–26. The final Intel build moves to
Legacy when macOS 28 is released to the public.

Runtime checks on macOS 14, 15 and 26 are still pending. Physical playback,
long sessions and the seven music arrangements need evaluation before the first
stable release.

## Upgrading from 1.0.0-dev

**Using 1.0.0-dev (5.5.0) or earlier?** Let playback finish, then install [1.0.0-dev (5.5.1)](https://github.com/alienatiz/Cinder/releases/tag/test-1.0.0-dev-5.5.1-11a24de) before moving to Beta.

- **5.5.0** — In **Settings → Updates**, select **Development**, click **Check for Updates** and choose **Install Now** for 5.5.1.
- **5.4.0 or earlier** — Download the 5.5.1 DMG for your Mac. Quit Cinder with **⌘Q**, then replace **Cinder (Dev)** in Applications.

**5.5.1 or 1.1.0-beta** — Select **Beta** in **Settings → Updates** and click **Check for Updates**.
Once `1.1.0-beta0` is published, choose **Install Now** for that version. Both older apps need
this update to find later releases. After Cinder reopens, check again for `1.1.0-beta1`.

On Apple Silicon, select **Stable** in `1.1.0-beta0` or later to get `1.1.0` when it ships.
You can skip `1.1.0-beta1`. Intel Macs stay on **Beta**.

### If Finder still shows Cinder (Dev)

An in-place update can keep the old filename. Check **Settings → Updates → Installed app**.
If you see **Cinder (Beta)** and the expected beta version, the update succeeded.
Renaming the app is optional.

1. Wait until playback is idle and no session is scheduled. If you registered
   the command in Cinder, choose **Settings → Terminal → Remove Command** first.
   The launcher stores the app's path.
2. Quit with **⌘Q**. In Applications, rename **Cinder (Dev)** to **Cinder (Beta)**.
   If that name is already in use, leave both copies in place and check their versions.
3. Open the renamed app. If you removed the command, choose **Register Command** again.

## Install and open

1. Download the DMG for your Mac's processor from the selected build in
   [Cinder Releases](https://github.com/alienatiz/Cinder/releases), or use a local build.
2. Open the DMG and drag Cinder into Applications. Beta builds are named
   **Cinder (Beta)**. Finish playback and quit the previous copy before installing.
   Both versions use the same settings. Keep only one copy running.
3. Eject the disk image, then open Cinder from Applications.

Current test builds use local ad-hoc signing. They are not signed with an Apple
Developer ID or notarized, so macOS may block the first launch. After checking
that the build came from this repository or your own local source, go to
**System Settings → Privacy & Security → Open Anyway** and confirm opening the
app. Follow [Apple's instructions](https://support.apple.com/en-us/102445) if the
option does not appear. Organization-managed Macs may disallow this exception.

The ZIP is an alternative containing the same app; extract it and move the app to
Applications. SHA-256 files accompany both packages so you can check download
integrity. They do not replace Developer ID signing or notarization.

## Testing and feedback

Choose an output, start at a low level, and try a short session before a long run.
Closing the main window keeps Cinder in the menu bar; choosing Quit ends playback.
Beta builds share existing Cinder preferences. Installing a different
test build does not provide an isolated settings profile.

When [reporting an issue](https://github.com/alienatiz/Cinder/issues), include the
build's commit from the release notes or accompanying text file, macOS version,
output device, and steps to reproduce the problem. See the
[user guide](https://github.com/alienatiz/Cinder/blob/dev/README.md) for playback
controls and language options.
