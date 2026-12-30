# Cinder validation status

## CLI and GUI selection conflicts, 2026-12-30

On macOS 27.3 arm64 with Swift 6.4.4, three prompts could overwrite a
newer choice made while the prompt was open. Tests reproduced each failure
before the fix and verified the following behavior with temporary settings
and simulated outputs.

- **Quick setup** (`017620f`). Lowering the app gain from −38 to −55 dB
  prevented a pending `quickset` plan from restoring −38 dB. Changing the
  output, renaming the active earphones or editing their gain limit also
  invalidated the plan. A fresh prompt still allowed a one-time override.
- **Output** (`2fffea9`). Confirming an old `set-dac` menu kept the newer
  output selected in the app, even with both DACs connected. With the app
  closed, a second terminal's saved selection also survived.
- **Earphones** (`46eca4a`). The selection handler shared by `set-iem` and
  **Use profile** in `iem` rejected a changed selection or an edited gain
  limit. Declining the linked preset kept the current gain. The first beta
  and current selection message formats decoded in both directions.

The app sources passed type checking in Swift 5 and Swift 6 modes and in
the Swift 5 CLI-only configuration. In each configuration, 35 focused
checks passed using current sources with existing modules. The combined
check rejected `quickset`, `set-dac` and `set-iem` while the model was
preparing, playing, pausing, paused or stopping. Once idle, the model
accepted a fresh `7:30` plan as 450 minutes at −56 dB without starting
playback.

Ten additional session and window checks passed. Simulated completion
saved one 450-minute record. Stopping during a split rest after switching
players canceled the next start and saved one stopped record. In a separate
test, the two existing development executables sent exactly 18 expected
requests to a simulated session across three groups of eight concurrent
processes. Settings and history stayed unchanged. All 47 tooling tests
and 11 source and asset check groups passed.

These checks did not exercise physical audio or an installed beta1 app.
The [beta0 Full cycle](#quick-setup-on-110-beta0-2026-12-30) started with
the GUI closed. See the [remaining beta1 checks](ROADMAP.md#before-110-beta1)
for the running-app and device tests.

## CLI and update checks before beta1, 2026-12-30

On macOS 27.3 arm64, the installed beta0 app and both existing development
editions passed the command audit with isolated settings. With a saved
PureAural at 384 kHz and a −50 dB earphone limit, each rejected −40 dB,
accepted −55 dB and kept settings and history intact after cancellation.
Three groups of eight simultaneous requests to a simulated session produced
only the expected window and status messages.

The updated duration parser rejected `-0:30` and preserved every valid
minute from `0:01` through `1000:00`. A 32-column terminal distinguished
two recordings with the same filename and selected the intended path.
Focused checks used current CLI sources with existing modules. Full test
bundles still cover the earlier source described in the December 29 checks.

In the 1180 × 740 content area, switching between Peak/RMS and Spectrum
changed only the meter area in English, Korean and Japanese in both light
and dark modes. All seven theme selections retained the custom palette.
Simulated window switches and stopping a split plan during rest preserved
the selected output and left one stopped entry.

Simulated beta1 releases offered the beta0 compatibility downloads for
both architectures. The offline branch check rejected unverified updates
even when Swift passed the connection error through Foundation as NSError.
Repeat the GUI and CLI handoff on installed beta1 packages. Direct touch,
physical playback continuity and installation from the actual draft remain
open.

## Quick setup on 1.1.0-beta0, 2026-12-30

On macOS 27.3 arm64, the installed app initially rejected `quickset` while
the GUI was idle. The CLI and GUI reported different Core Audio object IDs
for the same PureAural UID and name. The rejected request created no session.

With the idle GUI closed, the bundled CLI completed a `7:30` Full cycle
using Balanced at −60 dB. The terminal printed `completed 07:30:00`.
History retained all six earlier entries and added one completed session
with 6 h 15 min of signal, 1 h 15 min of scheduled rest and no pauses.
Saved playback, music library and interface settings stayed unchanged.

All 450 status requests succeeded. No player window appeared in 1,347
checks. Core Audio reported 384 kHz throughout and only the PureAural
during playback. The first inactive reading came after the full duration,
about 5 ms before Cinder recorded completion. Cinder logged no timing
gaps, manual marks or diagnostic overflows. The DAC sample clock was
unavailable. These checks cannot establish audible continuity.

Focused Swift 5 and 6 tests reproduced the ID mismatch with simulated
outputs and verified the fixes for `quickset` and `set-dac`. Repeat both
commands against a running GUI in the next installed build.

## Local checks before 1.1.0-beta1, 2026-12-29

On macOS 27.3 arm64, the installed beta0 executable and the two local
development editions each passed 116 command checks with isolated settings.
With a saved PureAural and a −50 dB earphone limit, all three rejected
−40 dB and kept the saved files unchanged after cancellation. The device
reported 384 kHz. No audio was sent to it during these checks.

The revised picker kept Space, Enter and cancel visible at seven widths
from 32 to 66 columns. A 32-column prompt distinguished two tracks by
folder and returned the selected path. Output confirmations retained the
device number for matching names. Re-registering a launcher without execute
permission restored access without editing shell startup files.

Simulated completion of a `7:30` Full cycle saved one record with 6 h 15 min
of signal and 1 h 15 min of rest. The summary showed `07:30:00` in all three
languages. Stopping a split plan during rest after switching players
canceled the next start. A second stop left the single saved record intact.

Isolated SwiftUI windows covered English, Korean and Japanese at 1180 × 740,
including a 100-track playlist with long names. All seven theme choices
and the custom palette survived reloading. Simulated clicks opened help and
stage times, adjusted gain in 1 dB steps and switched bands. Window buttons
and menu controls sent the expected requests. Command-1 through Command-5
left only the requested player visible in the keyboard tests.

The existing test bundles from `c8d67b0` passed 138 core and 215 app tests
in each Swift language mode and 82 CLI-only checks. Current app sources
passed type checking in Swift 5 and 6 and in the CLI-only Swift 5 configuration.
Focused tests used the revised sources with existing modules. The 47 tooling
tests and the [simulated update checks](#release-checksums-2026-12-29) passed.

Repeat on installed beta1 packages with live playback, pause and resume,
physical touch input and the system menu bar. Verify the draft downloads
and an actual beta0 update and relaunch on an idle Mac.

## Six-hour playback on 1.1.0-beta0, 2026-12-29

The installed Apple Silicon app on macOS 27.3 completed a six-hour Full
cycle on a NICEHCK PureAural at −40 dB. The same process reported
`completed` and saved one session with five hours of signal, one hour of
scheduled silence and no pauses. Cinder recorded no render timing jumps,
late callbacks, unexpected silence in continuous noise, manual gap marks
or diagnostic overflows.

The main and compact windows were opened from the GUI and CLI. With both
closed, the first rest ended and the next noise stage started on schedule.
After reopening Quick Play, the timer and spectrum updated during the
next noise and music stages. The fourth cycle was visible after three hours.
All 350 periodic status requests succeeded, split evenly between the
installed executable and its interactive prompt. Neither reported a
backward time step, a different gain or a different output.

Independent Core Audio monitoring began about ten minutes into the run.
The nominal rate stayed at 384 kHz and each route check during playback
showed only the PureAural. The first inactive reading followed the recorded end
of the session. The observer could not read the DAC sample clock. Route
polling and the app's diagnostics cannot establish audible continuity at
the earphones. Pause, resume and device loss were outside this run.

## Player window and menu bar checks, 2026-12-29

The installed beta0 left both windows visible after opening Compact
Player. In a separate SwiftUI test on macOS 27.3, the revised window
action left only the requested window visible across seven requests and
seven more after closing both windows. The window routing and panel tests
ran with the revised Swift sources and existing test modules. The app
sources passed Swift 5 and Swift 6 type checks and the CLI-only Swift 5
type check.

English, Korean and Japanese panel layout tests covered Light, Dark, Cinder
Light, Cinder Dark and High Contrast with active and inactive controls.
The previews used sample sessions. Check the actual menu extra, focus
changes and window switching during playback in the next installed build.

## CLI interaction with the running app, 2026-12-29

On macOS 27.3 arm64, the installed 1.1.0-beta0 app kept playing during
`status` requests from its own prompt and both development CLI editions.
Elapsed time advanced on the same six-hour Full cycle session. The selected
output remained PureAural and app gain stayed at −40 dB. Both `exit` and
end of input left the session available. Audible continuity was not measured.

An isolated receiver recorded the requests from four app launch forms and
eight window commands. Each sent one window request. In three batches of
eight concurrent processes, the receiver got exactly the expected 18 window
and status requests. No second session started. The test settings and
history stayed unchanged.

The existing test bundles from `c8d67b0` (Xcode 27.3, Swift 6.4.4) passed
215 app tests in each language mode (Swift 5 and Swift 6), including 74
Terminal tests. The CLI-only bundle passed 82 focused tests. These covered
session ownership, window attachment, busy-state checks and restoration of
the previous plan after `quickset`. Only release lookup changed under
`Sources/` between `c8d67b0` and `e34ec40`. Its 11 tests passed separately
in both modes.

## Release checksums, 2026-12-29

On macOS 27.3 arm64, `shasum -a 256 -c SHA256SUMS` verified all 14 package
entries across simulated beta1, beta2 and stable releases. The drafts had
one checksum list each and no individual checksum or build information files.
The signing tool rejected missing, duplicate and altered ZIP entries.
Sparkle verified seven XML and ZIP pairs with a temporary key.

Using those listings, the published beta0 lookup found beta1 and the revised
lookup found beta2 for both architectures. Only Apple Silicon received
stable. The simulated installer accepted one request per update and ignored
busy sessions. These checks used placeholder DMGs and metadata-only ZIPs.
An installed app update and relaunch still need a published build.

## Download names after 1.1.0-beta0, 2026-12-29

On macOS 27.3 arm64, the published beta0 lookup from `8bf2fdb` found the
compatibility ZIP and feed while beta1 was the latest simulated beta.
Once beta2 appeared with short filenames only, beta0 reported no compatible
package on either architecture, regardless of listing order. It also
rejected the short-name stable fixture. Users who skip beta1 need the DMG.
The revised lookup found beta2 on both architectures and the stable package
on Apple Silicon.
All 11 isolated release lookup tests passed in Swift 5 and Swift 6 modes.

Sparkle verified four feed and ZIP pairs for beta1, two for beta2 and one
for stable using a temporary test key and metadata-only ZIPs.
The startup check offered beta1, allowed deferral,
blocked busy sessions and sent a single request to a simulated installer.
The release key, installed app and playback were untouched. Verify the
published files, installation, relaunch and saved settings on an idle Mac
after release. Intel hardware remains untested.

## CLI quick setup after 1.1.0-beta0, 2026-12-29

At `c8d67b0` on macOS 27.3 arm64, Xcode and SDK 27.3, Swift 6.4.4,
the default and Swift 6 checks each passed 138 core and 215 app tests.
The CLI-only configuration passed 82 terminal and update channel tests.

In separate temporary settings directories, both debug executables accepted
`cinder quickset` at the prompt. A pseudo-terminal selected PureAural, −40 dB,
Full cycle and a library filename. Space marked the row and Enter confirmed it.
Both summaries showed `7 h 30 min` for `7:30`. Answering `N` returned to the
prompt with the library unchanged. No audio played. A separate test verified
that the app received a 450-minute plan.

The filename change (`c8d67b0`) uses the review screen in `7e5c63c`.
In an isolated checkout, reverting the filename change first and the review
screen second restored the tree at `e2dee7d`. Reverting the menu and prompt
changes in reverse order then restored `af315eb`.

## 1.1.0-beta0 published update checks, 2026-12-29

[GitHub Actions](https://github.com/alienatiz/Cinder/actions/runs/52340030321)
built [1.1.0-beta0](https://github.com/alienatiz/Cinder/releases/tag/test-1.1.0-beta0-8bf2fdb)
from `8bf2fdb` on macOS 27.0.1 with Xcode 27.1 and Swift 6.4. The Swift 6
check, Apple Silicon build and Intel build under Rosetta each passed 349 tests.
The runner warned about x86_64 on macOS 27 and the older DMG creation command.
Both executables specify macOS 14.0 as their minimum. Intel targets macOS 14–26.

All 12 public downloads matched their SHA-256 digests. Both DMGs passed
verification. The apps in the DMGs and ZIPs passed ad hoc signature checks.
The update keys in 5.5.1 and the first beta verified both signed feeds and ZIPs.

On macOS 27.3 arm64, the lookup code from `11a24de` and `1fedf8a` found
the published update for both architectures. Each selected the correct ZIP
and feed. Beta0 reported itself current and Stable offered no beta packages.
With the public listing and a simulated installer, both older versions offered
the update once at launch, allowed deferral and rejected busy or duplicate
install requests. App replacement, relaunch and preference retention still
need a test on an idle Mac.

## 1.1.0-beta0 release candidate, 2026-12-29

The release review covered 50 development commits after `1fedf8a` through
`e82fc21`. On macOS 27.3 arm64 with Xcode and SDK 27.3 and Swift 6.4.4,
both the default Swift 5 build and the Swift 6 check passed 138 core and
211 app tests each. These included the single-page changelog check for
English, Korean and Japanese. All 41 release tooling tests passed.

The automated checks do not cover long playback on a physical DAC, an
installed app update and relaunch, or playback on Intel hardware.

## Update compatibility before 1.1.0-beta0, 2026-12-29

On macOS 27.3 arm64 with Swift 6.4.4 and SDK 27.3, the published 5.5.1
and first beta ZIPs and XML feeds matched GitHub's SHA-256 digests for both
architectures. All eight signatures verified with the public key in the apps.
Sparkle 2.11.1 ordered the bundle versions from `5.5.1` through `101.0.0`,
`101.0.1`, `101.0.2` and `101.0.99`.

In simulated GitHub listings, the updaters from `11a24de` and `1fedf8a`
selected `1.1.0-beta0` even when later versions were available. With the
release policy at `e5b8495`, both architectures found `1.1.0-beta1` from `1.1.0-beta0`.
On Stable, only Apple Silicon found `1.1.0` from either numbered beta.
The launch and install handlers offered each update once, allowed deferral
and blocked busy or duplicate requests with a simulated installer.

These checks used generated feeds with a mock signer for future versions.
Installing the published updates, relaunching, retaining settings and testing
on physical Intel hardware remain open.

## USB DAC and CLI sessions, 2026-12-29

Source `7f45fc1` on macOS 27.3 arm64, Xcode and SDK 27.3, Swift 6.4.4.
Both Swift 5 and Swift 6 language modes passed 349 tests each. The CLI-only
build passed 78 focused tests. All 35 tooling tests passed.

The debug app used isolated settings and profiles, a NICEHCK PureAural
at 384 kHz and pink noise at −60 dB. Core Audio reported the output device
for the test process. These checks did not capture the analog signal.

- Closing the controlling terminal immediately after `ui` returned used to
  stop playback. Playback continued after the fix, including when opening
  the compact player. Without a window request, closing the terminal
  stopped the run.
- In four concurrent batches of 40 commands in total, duplicate starts
  and changes to the active output and profile were rejected. Pause,
  resume and stop took effect once each. Only one record was saved.
- After a forced exit and two relaunches, playback stayed idle. The
  interrupted record and its earphone profile both retained the last
  checkpoint of 5.112 seconds. The second profile stayed at zero.
  Signal time since the last checkpoint can be lost.

### Independent output

The MacBook Pro speakers and the USB DAC appeared as separate outputs.
These checks used the direct stereo output path in the development build.
The public `1.1.0-beta` package predates the USB disconnect fix.

| Check | Observed result |
|---|---|
| Play media in another app during burn-in | The speakers stayed at 48 kHz and the PureAural at 384 kHz. During 30 seconds of simultaneous playback, all 6,808 route observations placed Cinder on the DAC alone. No other app was observed using the DAC. |
| Switch the macOS default from DAC to speakers | Cinder stayed on the DAC for all 10,003 observations over the next 20 seconds. The session continued without a pause or restart. |
| Unplug during playback | Cinder stopped at 56.884 seconds of signal time. No speaker route was observed. Reconnecting the DAC left playback stopped for the 15-second observation period. |
| Unplug while paused | Signal time stayed at 1.810 seconds. The 13.282 seconds paused before disconnection did not count toward the earphone total. Reconnecting did not resume playback. |
| Unplug during a split rest | After one minute of playback, the DAC was unplugged during a two-minute rest. The profile retained 60 seconds. The next session did not start, even 10 seconds past its original start time. |

All three disconnects ended the session with `deviceChanged` and cleared the
output selection. Before the fix, two observations had shown Cinder on the
built-in speakers after unplugging. The callback tests also verified that a
device or buffer mismatch produced silence without advancing the timer.

During simultaneous playback, the listener heard no interruptions or burn-in
noise on the speakers. Core Audio reported no overloads or abnormal stops.
Cinder recorded no timeline jumps, delays of 50 ms or more, or silent noise
intervals of 50 ms or more.

The rates above are device settings. The external monitor could not read the
hardware clocks. A few observations during startup or unplugging lacked a
destination. None were missing during simultaneous playback. These short
checks do not establish analog isolation or long-session continuity.

## CLI command audit before 1.1.0-beta0, 2026-12-28

Source `f288948` on macOS 27.3 arm64 with Xcode 27.3, SDK 27.3 and Swift
6.4.4. Swift 5 and Swift 6 language modes each passed 346 tests (136 core
and 210 app). The CLI-only configuration passed 77 focused tests covering
Terminal and update channels. No compiler warnings were reported. All 35
tooling tests passed.

- Each debug executable passed 116 process checks with temporary
  settings. These covered command help, prompt input, profile changes,
  cancellation, missing outputs, invalid arguments and edition-specific
  window support. Pseudo-terminal tests covered arrow keys, Space, numeric
  input, preset links and cancellation.
- A temporary local receiver verified delivery of `start`, `pause`, `resume`,
  `stop` and `status` from both executables. The app edition also sent the
  default launch request, all five tab destinations, `compact` and `hide`.
  Model tests covered plan restoration, session ownership and split rests.
- Both editions read the installed beta’s status, listed the USB DAC and
  built-in speakers, and reached the GitHub beta channel with `update` and
  `update --check`. A nine-hour `quickset` was canceled at confirmation.
  Update installation paths used simulated responses.
- Still open for installed builds are foreground playback with GUI handoff,
  physical pause and resume, output continuity and a real update and restart.

## CLI Preview, themes and touch controls, 2026-12-28

Source `0446837` on macOS 27.3 arm64 with Xcode 27.3, SDK 27.3 and Swift
6.4.4. Swift 5 and Swift 6 language modes each passed 336 tests (136 core
and 200 app) without compiler warnings. The standalone CLI passed 67 focused
tests. All 35 tooling tests passed.

- Invalid run options no longer consume input for the next command. In a
  simulated split rest, stopping cleared the next session. A pending first
  start remained protected.
- Layout checks covered English, Korean and Japanese. Offscreen renders at
  1180 × 740 covered Quick Play in Dark, Cinder Light and High Contrast and
  Music in Light and Cinder Dark. They used simulated playback state.
- Physical touch input, installed app and CLI interaction during a long run,
  DAC signal continuity and listening quality still need device tests.

## 1.1.0-beta release checks, 2026-12-28

On macOS 27.3 arm64 with Xcode 27.3, SDK 27.3 and Swift 6.4.4, Swift 5
and Swift 6 language modes each passed 323 tests (134 core and 189 app)
without compiler warnings. The standalone CLI configuration passed 63
focused tests. Both debug executables reported `1.1.0-beta`.
All 33 tooling tests passed.

- A pseudo-terminal exercised earphone selection, creation, editing, gain
  preset linking, cancellation and confirmation before deletion.
- Simulated GitHub responses covered Beta and Stable isolation, branch
  ancestry, version ordering, wrong-processor packages and a final release
  with the same base version. Archive tests checked both app names.
- A published signed upgrade, playback on physical hardware, Intel hardware
  and earlier supported macOS versions still need verification.

## Terminal controls and quick setup, 2026-12-28

Source 1bcad5a, 1.1.0-dev (5.6.0). On macOS 27.3 arm64, Xcode 27.3
(27C47), SDK 27.3 and Swift 6.4.4, Swift 5 and Swift 6 language modes
each passed 288 XCTest cases (132 core and 156 app) without compiler
warnings. All 26 tooling tests passed.

- An isolated process opened main and compact windows for a simulated
  paused session. Selecting tabs, hiding and reopening preserved the
  record, control port, 00:05:21 elapsed time, nine-hour plan and −48 dB gain.
- Quick setup covered missing and duplicate outputs, a changed earphone
  profile, gain limits, duration, confirmation, a local file, app contention
  and restoring the prior settings on stop, completion or error.
- Temporary launchers covered paths with spaces and quotes, command removal,
  modified files and broken symlinks. The Terminal pane fit the available
  space in English, Korean and Japanese.
- In a separate clone, reverting quick setup in reverse order reproduced
  the exact preceding tree after every step. After removing the idle-app
  integration, the remaining 19 Terminal tests passed.

These checks used temporary preferences and simulated playback. Test live
pause, resume, window attachment and audible continuity on a physical DAC,
and opening Terminal from the distributed app before offering CLI support.

## Output routing and meter layout on Apple Silicon, 2026-12-28

Source 0e4bcc4, 1.1.0-dev (5.6.0). macOS 27.3 arm64, Xcode 27.3
(27C47), SDK 27.3 and Swift 6.4.4. Swift 5 and Swift 6 language modes
each passed 273 XCTest cases (132 core and 141 app) without compiler
warnings. The 25 tooling tests passed.

- Simulated device lists covered changes to the macOS default, loss of a
  selected device, reconnection with a new ID, cancelled schedules and
  output checks, and local history. The blocked renderer returned silent
  buffers on both channels without advancing the playback clock.
- At a panel width of 554 pt, switching between bar, needle and spectrum
  displays kept the panel height constant in Quick Play and Output across
  all three languages and the bundled themes. Before the fix, the Korean
  system Quick Play panel measured 234, 268 and 253 pt respectively.
- Offscreen windows at 1180 × 740 pt used simulated playback. System light
  showed blue progress and spectrum colors, Cinder Light retained orange,
  and both displayed the same app icon. The output selector was checked
  with a long device name in English, Korean and Japanese.
- A read-only device query reported the NICEHCK PureAural at 384 kHz.
  See the [later playback checks](#independent-output) for default output
  changes, simultaneous playback and disconnection.

## Terminal sessions on Apple Silicon, 2026-12-28

1.1.0-dev (5.6.0) on macOS 27.3 arm64, Xcode 27.3 (27C47), SDK 27.3 and
Swift 6.4.4. Both Swift 5 and Swift 6 language modes passed 261 XCTest cases
each (129 core and 132 app) without compiler warnings. All 25 tooling checks passed.

The command tests cover exclusive access to history, exact device selection,
gain limits, invalid durations, busy states, repeated pause, pending schedules
and private control directories. A separate client process queried and stopped
a simulated paused session in a temporary directory. Device enumeration listed
the internal speakers and a USB DAC separately. No sound was played in these
checks. The [USB DAC tests](#independent-output) cover routing on a later
build. Long sessions and installation of a signed successor remain open.

## Local playlist streaming on Apple Silicon, 2026-12-28

Source `db426bd`, 1.0.0-dev (5.5.0). macOS 27.3 arm64, Xcode 27.3 (27C47),
macOS SDK 27.3 and Swift 6.4.4. Both the default Swift 5 mode and the Swift 6
check passed 253 XCTest cases each (128 core and 125 app) without compiler warnings.

- The start check accepted a nine-hour full cycle with four 96 kHz tracks
  totaling 17:55 and a 384 kHz output plan.
- Offline rendering covered a 604-second mono file, 96 kHz stereo FLAC
  converted to 384 kHz, a playlist wrap and a seek to the second music stage.
  The first 10,000 rendered frames matched the expected playlist position.
- Removing a temporary file stopped the stream on the next read without
  counting missing frames. A 100-track library retained selection and file
  metadata when moving a track across a page boundary.

The nine-hour case checked start eligibility. Physical playback, long-run
memory and energy, and listening tests for all seven arrangements remain open.
This source check produced no distribution package.

## Experimental Intel package and arm64 regression - 2026-10-07

Execution host: macOS 27.0.1 (26A434), Apple Silicon arm64; Xcode 27.0 (27A266a),
Swift 6.4, selected SDK 27.0. Public version: 1.0.0-dev; internal build: 5.0.1.
The deployment target for that build was macOS 14 or later on Apple Silicon.

- Default-mode XCTest passed 99 tests (79 core/audio/storage/platform, 20 app)
  for each architecture: arm64 natively and x86_64 through Rosetta. Intel tests
  use the universal XCTest runner explicitly; SwiftPM's helper is arm64-only.
- Both release-configuration app builds and DMGs passed resource and ad-hoc
  signature checks. Mach-O minimum OS and Info.plist both report macOS 14.0.
- The Intel DMG passed integrity and SHA-256 checks. Read-only inspection verified
  an x86_64-only app matching the build, the experimental installation guide,
  and the Applications link. The image was unmounted after inspection.
- Source validation passed all nine groups; 13 tooling tests passed, including
  isolated output/cache paths and development-only Intel packaging.
- Xcode emits an x86_64 deprecation warning referring to macOS 27 during the
  Intel builds; the packaged app's minimum OS was separately verified as 14.0.
  The arm64 build has no compiler warnings. The existing hdiutil commands emit
  deprecation warnings on this host; image creation and verification succeed.

Logs: `.build/intel-experimental-dmg.log`,
`.build/golden-gate-app-intel-experimental/`, and
`.build/intel-change-arm64-regression.log`. Swift 6 mode was not rerun for this
packaging change. Physical Intel hardware, earlier-OS execution, UI, actual audio
output, sleep/wake, and long sessions remain unverified. No stable release or
ongoing Intel support is implied. Existing noise and music listening gates remain open.

## macOS 14 deployment build — 2026-10-03

Execution host: macOS 27.0.1 (26A434), arm64. Build tools: Xcode 27.0 (27A266a),
Swift 6.4, selected macOS SDK 27.0. The app deployment target is now macOS 14.0;
the development host and compiler requirements remain unchanged.

- Default-mode app build and separate Swift 6 check each passed 94 tests
  (76 core/audio/storage/platform and 18 app-model), with zero compiler warnings.
- The arm64 app's Mach-O minimum OS and Info.plist `LSMinimumSystemVersion` both
  report 14.0. Resource checks and strict ad-hoc signature verification passed.
- Source/resource validation, six release-policy tests, Bash syntax, and local
  documentation links passed.
- Offline audio continuity and ownership/pause tests use the same connection
  compatibility helper as playback. On this host they exercise the macOS 27 path.
  The macOS 14–26 setup path is compiled but has not been executed on those OSes.

Logs: `.build/macos14-app.log` and `.build/macos14-swift6.log`.
No physical playback or new UI inspection was performed for this change. No new
GitHub app build was dispatched. Prior UI/device evidence below remains tied to
its recorded environment and build; it does not establish earlier-OS support.

| Target OS | Runtime evidence for this deployment change |
|---|---|
| macOS 14 Sonoma | Pending: launch, playback/output changes, menu/window, settings and sleep/wake |
| macOS 15 Sequoia | Pending: launch and core playback; expand checks for OS-specific issues |
| macOS 26 Tahoe | Pending: launch and core playback; expand checks for OS-specific issues |
| macOS 27 Golden Gate | Automated tests on 27.0.1 passed; physical playback and full release gates remain open |

## Earlier environment and results — 2026-09-25

Execution environment: macOS 27.0 / arm64, Xcode 27.0, macOS SDK 27.0, Swift 6.4.

One manual staging build on `dev` succeeded for commit
`bc444ab893d80dd55ed04a835c05e73f198b4b83`:
[GitHub Actions run 36087628029](https://github.com/alienatiz/Cinder/actions/runs/36087628029).
The `xcode-27` runner reported macOS 27.0 / arm64, Xcode 27.0 (27A266a),
Swift 6.4, and macOS SDK 27.0. Both default-mode and separate Swift 6 checks
passed 91 tests with no compiler warnings. Source and release-policy checks,
app packaging, and artifact uploads passed; the Release draft job was skipped.

The downloaded `Cinder-staging-1.0.0-dev-bc444ab-arm64.zip` matched its SHA-256
checksum (`5c89fbda510865f895f4eaf237fb554e0752f49e612343c5c9fa02dae71c3953`).
Artifact digests, build identification, arm64 architecture, executable permissions,
and strict codesign verification passed after extraction. The app is ad-hoc
signed and not notarized. These results establish CI build and archive validity;
they do not establish installation, physical playback, or stable-release readiness.
The app artifact is retained in Actions for 14 days and validation logs for 7 days.

| Check | Scope | Result |
|---|---|---|
| Default build/XCTest | Swift 5 mode, complete concurrency diagnostics | 94 tests passed; 0 compiler warnings |
| Separate Swift 6 check | Language-mode migration compatibility | 94 tests passed; 0 compiler warnings |
| App packaging | Default-mode XCTest, arm64 release build, bundle/signature checks | 94 tests, resources, and strict codesign passed |
| Source/resources | Version, translations, seven music hashes, paths, scripts | 9 groups passed |
| Release policy | Development/stable separation, tag origin, source publication scope | 6 tests passed |
| App basics | Development name/version/changelog, settings restoration, no automatic playback | Confirmed |
| Playback plans | 40-hour total, final remainder, rests, stop, late cancellation, storage, presets | 7 XCTest cases passed (included in 94) |
| Quick Play UI | Korean/English, plan changes, session/rest entry, retained duration, invalid split feedback | Checked at 1280×800 with no Quick Play scrolling |
| Window lifetime | Close/reopen during brief live playback, pause, ⌘Q | Elapsed time retained, pause and process termination confirmed |
| Shared output selection UI | Clear and reselect the existing output in the main window | Start disabled/enabled; gain and split plan retained; no automatic playback |
| Quick Play Lite logic | Windowless output storage, time edits, locks, start validation, split-rest cancellation | 5 new app-model tests passed (included in 94), using temporary settings and virtual devices |
| Update channel logic | Existing settings, invalid files, choice save/restore, unchanged playback/schedules, save failure | 5 new tests passed (included in 94), using temporary settings |
| Update settings UI | Channel choice, installed information, unreleased notice | Native build passed; actual clicks/layout remain unchecked |
| Time/history | Session/signal/rest distinctions, whole-plan estimate, results, atomic storage, recovery, corrupt files | 12 new XCTest cases passed (included in 94) |
| System notifications | Off by default, explicit permission, denial/delivery failure with retained results | 5 new XCTest cases passed (included in 94); actual system banners unverified |
| Initial four-area UI | Quick Play, Music, Session history, Settings; music pagination; output/schedule/About/changelog | Layout and routes checked in Korean at 1280×800 before the Output navigation change |
| Initial Output navigation and history placement | Main Output tab, device/gain/Mac information, ⌘3, Session history inside Settings | Default app build and separate Swift 6 check each passed 91 tests with 0 compiler warnings. New app launched; Korean Output and Settings/history routes and an existing record were checked. Minimum-size and full three-language interaction checks remain open |
| Output device details | Driver-reported manufacturer, connection, sample rate, channel count and supported rate ranges; shared meters, gain and presets | 94 tests passed in each language mode with 0 compiler warnings. Missing-device, malformed-rate and cleared-selection cases passed. Korean layout, MacBook Pro Speakers metadata (48 kHz, 2 channels), details/reference sheets and gain synchronization checked at 1280×800 without scrolling; no physical playback started |
| Shortcuts and live records | External Headphones at −30 dB; ⌘Return start/pause/resume, ⌘. stop, former ⌘3 history shortcut | 17 seconds playback, 5 paused, 3 preparing; text export and record restoration after relaunch; no automatic playback. ⌘3 now opens Output |
| Built-in music revision 5 | Seven regenerated tracks, peaks, finite samples, hashes, loop boundaries, conversion | Passed including 6 existing music XCTest cases; musical listening evaluation incomplete |
| Menu bar UI | Lite output/time choices, player controls, status/schedules | Native build passed; current UI tool did not expose the system menu bar, so direct click/layout checks remain incomplete |

Default-mode `Build-App.command` packaging and the separate Swift 6 check were
rerun for timing, history, notifications, navigation, shortcuts, and revised music.
The current 94 tests comprise 76 core/audio/storage/platform tests and 18 app-model
tests, including three additional output metadata and selection cases. New
automated tests do not start physical playback. The brief live run was a separate
UI check, not listening evidence that noise dropouts are resolved. Three-language
resource parity and the changelog were checked, but not every UI path in all
languages. Execution logs remain in `.build/`.

Split-plan tests simulate time to verify transitions and cancellation. They do
not establish successful physical 40-hour playback, device output after rests,
or wake-from-sleep behavior.

## Audio test coverage

- AVAudioEngine offline output through the app's source node and mixer: Pink, Band-limited, and Pink fallback without music at 32/44.1/48/192 kHz; one minute per case and varying callback sizes. Zero sample difference from the C DSP reference.
- Energy-drop checks passed at the 12/24/36/48-second loop boundaries.
- PCM ownership/release and pause/engine restart checks passed.
- Built-in music and external FLAC conversion through AVAudioConverter, plus preparation cancellation, passed.

Offline tests do not verify physical output latency, dropouts, or analog quality.
**Real-device noise continuity validation is not complete.** Numeric music checks
do not establish the quality of the arrangements.

## Remaining validation

- Runtime checks on macOS 14, 15, and 26; actual audio output on the compatibility path.
- Repeat the [independent output checks](#independent-output) on an installed
  build, other USB DACs, the headphone jack and Bluetooth outputs. Check
  rate conversion and listen for interruptions on the selected output.
- Play, pause, resume, stop, preparation cancellation, and varied session lengths.
- Lite popup layout in all three languages, keyboard access, output/time selection, playback controls, open window, and quit.
- Automatic starts/cancellation for schedules and split rests with the window closed; time zones, DST, and wake from sleep.
- Fresh installation, settings upgrades, three languages, themes, minimum window size, keyboard access, and errors.
- Update settings selection, persistence after relaunch, and three-language layout. Actual download/install/switching after distribution integration.
- CPU, memory, and energy for 1/8/40-hour runs; real split-plan restart; resource cleanup after repeated cancellation.
- Listening evaluation of all seven revision 5 tracks and further arrangement, dynamics, and development adjustments.
- DMG/PKG installation/upgrades, Developer ID signing, and notarization. The host currently has no Developer ID Application certificate.

Ordinary GitHub pushes and pull requests run source checks only. Native app builds
run on manual staging or stable tags, and never publish a stable release automatically.
