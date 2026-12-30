# Installing Cinder for Intel Macs

**Intel Beta** targets 64-bit Intel Macs running macOS 14, 15 or 26. Intel packages
do not support macOS 27 or later. Apple Silicon is the target for stable releases.

We run automated tests through Rosetta on Apple Silicon. Playback, sleep and wake,
widgets and long sessions have not been verified on a physical Intel Mac.
Noise continuity and all seven music arrangements still need listening tests.

When Apple releases macOS 28 to the public, the final Intel beta will remain
available as **Intel Legacy** for the same macOS versions. Existing installations
will keep their settings. The switch does not require a reinstall.

## Updates

If you use beta0, select **Beta** in **Settings → Updates** before checking
for beta1. Starting with beta1, the Intel app and CLI check Beta even when
an older installation saved Stable.
If you skipped `1.1.0-beta1`, beta0 cannot find beta2 or later updates.
Install the latest Intel Beta DMG once to resume in-app updates.

## Install and open

1. Open [Cinder Releases](https://github.com/alienatiz/Cinder/releases).
   Under **Downloads**, choose **DMG** next to **Intel Beta**. From
   `1.1.0-beta1` onward, the filename ends in `x86_64.dmg`. Earlier releases
   use `x86_64-experimental.dmg`. For Apple Silicon, choose `arm64.dmg`.
2. Finish playback and quit any existing copy. Open the DMG and drag **Cinder (Beta)**
   into Applications. Eject the disk image, then open the app from Applications.
3. This test build is ad-hoc signed, not Developer ID signed or notarized. After
   verifying its source, allow the first launch in **System Settings > Privacy &
   Security > Open Anyway** if macOS blocks it. Follow
   [Apple's instructions](https://support.apple.com/en-us/102445) if needed.
   Managed Macs may disallow this exception.

Intel Macs run this app natively and do not need Rosetta. Existing Cinder settings
are shared, so this package does not provide a separate settings profile.
The **ZIP** link next to **Intel Beta** contains the same app.
From `1.1.0-beta1`, use the `x86_64` entry for your DMG or ZIP in
[`SHA256SUMS`](https://github.com/alienatiz/Cinder/blob/dev/Docs/INSTALLING.md#check-a-download)
to check the download.

## Testing and feedback

Choose an output and begin with a short session at a low level. Check play, pause,
resume, stop, and output changes before trying long sessions. Closing the main
window keeps the app in the menu bar; choosing Quit ends playback.

When [reporting an issue](https://github.com/alienatiz/Cinder/issues), include the
release page link or downloaded filename, Mac model and Intel CPU,
macOS version, output device and connection, and steps to reproduce it. For audio
dropouts, include the selected signal or music preset and elapsed playback time.
The [user guide](https://github.com/alienatiz/Cinder/blob/dev/README.md) describes
playback controls and language options.
