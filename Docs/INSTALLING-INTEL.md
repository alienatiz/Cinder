# Installing Cinder for Intel Macs

**Intel Beta** targets 64-bit Intel Macs running macOS 14, 15 or 26. Intel packages
do not support macOS 27 or later. Apple Silicon is the target for stable releases.

We run automated tests through Rosetta on Apple Silicon. Playback, sleep and wake,
widgets and long sessions have not been verified on a physical Intel Mac.
Noise continuity and all seven music arrangements still need listening tests.

When Apple releases macOS 28 to the public, the final Intel beta will remain
available as **Intel Legacy** for the same macOS versions. Existing installations
will keep their settings. The switch does not require a reinstall.

## Upgrading from 1.0.0-dev

On **5.5.0 or earlier**, [install 5.5.1 first](https://github.com/alienatiz/Cinder/releases/tag/test-1.0.0-dev-5.5.1-11a24de) before moving to Beta.
On 5.5.0, use **Install Now**. On 5.4.0 or earlier, install the 5.5.1 **Intel Beta** DMG.
From 5.5.1 or `1.1.0-beta`, choose **Beta** in **Settings → Updates**. Once
`1.1.0-beta0` is available, install it first, then check again for `1.1.0-beta1`.
Keep **Beta** selected for Intel updates.
[Step-by-step instructions](INSTALLING.md#upgrading-from-100-dev)

## Install and open

1. Find **Intel Beta** in a pre-release from
   [Cinder Releases](https://github.com/alienatiz/Cinder/releases) and use the DMG
   whose filename ends in **x86_64-experimental.dmg**. Cinder uses this filename
   to find updates for existing Intel installations. Apple Silicon
   users should use the standard **arm64.dmg** package instead.
2. Finish playback and quit any existing copy. Open the DMG and drag **Cinder (Beta)**
   into Applications. Eject the disk image, then open the app from Applications.
3. This test build is ad-hoc signed, not Developer ID signed or notarized. After
   verifying its source, allow the first launch in **System Settings > Privacy &
   Security > Open Anyway** if macOS blocks it. Follow
   [Apple's instructions](https://support.apple.com/en-us/102445) if needed.
   Managed Macs may disallow this exception. The accompanying SHA-256 file checks
   download integrity; it does not replace signing or notarization.

Intel Macs run this app natively and do not need Rosetta. Existing Cinder settings
are shared, so this package does not provide a separate settings profile.
The matching **x86_64-experimental.zip** is an alternative containing the same app.
SHA-256 files accompany both packages.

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
