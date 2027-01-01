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

## Installing Cinder 1.1.0

When 1.1.0 ships, Apple Silicon users who see the release notice can choose
**Switch to Stable**. This opens **Settings → Updates**. Choose **Install Now**
when you are ready. **Later** keeps you on Beta. You can switch at any time
by selecting **Stable** in **Settings → Updates**.

If your version has no notice or cannot install the update, use the
[release DMG](https://github.com/alienatiz/Cinder/releases) for Apple Silicon.
Intel Macs continue to use [Intel Beta](https://github.com/alienatiz/Cinder/blob/dev/Docs/INSTALLING-INTEL.md).

1. Open the DMG and check that it contains **Cinder**. Let playback finish.
2. If you registered `cinder` in the old app, use **Settings → Terminal → Remove Command**
   before changing its path. Quit Cinder with **⌘Q**. Closing the window leaves it running.
3. Move only the old Cinder app from Applications to the Trash. Leave settings,
   earphone profiles and session history in place.
4. Drag **Cinder** from the DMG into Applications. Open it and select **Stable**
   in **Settings → Updates** to receive official releases. A previous channel
   choice can carry over.

<a id="upgrading-from-100-dev"></a>

## Updating a beta

Choose **Beta** in **Settings → Updates** and click **Check for Updates**.
If no update appears, download the latest beta DMG for your processor.

If you use `1.1.0-beta0`, update to `1.1.0-beta1` while it is the latest beta.
On Apple Silicon, you can then switch to **Stable** when `1.1.0` is available.
If you miss beta1, [install the latest DMG](#install-and-open) for your Mac.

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

The ZIP contains the same app. Extract it and move the app to Applications.

### Check a download

From `1.1.0-beta1` onward, **Downloads** includes one `SHA256SUMS` file for
all DMGs and ZIPs in the release. In Terminal, type `shasum -a 256`, add a
space, drag the package into the window and press Return. Compare the
result with the line for that exact filename in `SHA256SUMS`. If they
differ, discard the download. Older releases have individual `.sha256` files.

## Testing and feedback

Choose an output, start at a low level, and try a short session before a long run.
Closing the main window keeps Cinder in the menu bar; choosing Quit ends playback.
Beta builds share existing Cinder preferences. Installing a different
test build does not provide an isolated settings profile.

When [reporting an issue](https://github.com/alienatiz/Cinder/issues), include the
commit linked under **Guides and build details** in the release, macOS version,
output device, and steps to reproduce the problem. See the
[user guide](https://github.com/alienatiz/Cinder/blob/dev/README.md) for playback
controls and language options.
