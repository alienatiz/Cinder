# Cinder roadmap

Source version **1.1.0-beta1** on the `beta` channel for macOS 14.0+.

The next public release is **1.1.0** for Apple Silicon on the Stable channel.
Focus on fixing bugs in playback, output routing, gain limits, saved data
and updates. Defer new features to later versions. No release date is set.

[Intel Beta](Docs/BUILDING.md#intel-beta-package) targets 64-bit Intel Macs running
macOS 14–26. Automated testing uses Rosetta on Apple Silicon. Physical Intel Mac
compatibility is unverified. Intel stays in beta until the public release of macOS 28,
when the final Intel build becomes [Intel Legacy](Docs/RELEASING.md#intel-beta-and-legacy).

## Compatibility and limits

Local checks on Apple Silicon running macOS 27.3 cover CLI selection,
session history and window layouts. Runtime checks on macOS 14, 15 and 26
are still pending. See the [release checklist](#implementation-and-release-validation)
for outstanding installation and playback tests.

### Independent output

In a 30-second test with a development build, the MacBook Pro speakers
played media at 48 kHz while Cinder played only through a NICEHCK PureAural
at 384 kHz. Changing the macOS default to the speakers kept Cinder on the
DAC.

On the installed `1.1.0-beta1`, unplugging the PureAural during playback,
pause or a split rest stopped the plan. Cinder stayed silent when macOS
switched to the speakers and after the DAC reconnected. The main window,
Compact Player and Terminal could pause and resume the same session.
After a disconnect, the beta could still block `quickset` after `set-dac`
succeeded.

The rates are device settings. The test covered routing on one Mac and DAC.
Long sessions, other devices and audible noise continuity still need testing.

## Feedback and next checks

| Priority | What users experienced | What to verify next |
|---|---|---|
| Before release | A nine-hour full cycle could not start with four tracks totaling 17:55. The duration cap is gone and the next music stage continues the playlist. | Run nine hours at 384 kHz with the main window closed. Check playlist position, memory, energy, pauses and interruption records across cycles. |
| Before release | [Independent playback](#independent-output) worked with one USB DAC and the built-in speakers. | Repeat on an installed build with another DAC and with rate conversion. Check both outputs for audible gaps or spillover. Confirm that reconnecting never starts playback or the next split session. |
| Before release | Noise occasionally sounds interrupted even when the timer continues. | Listen on a physical DAC through boost changes, pause and resume, and long runs. Compare listener marks with render timing and silence events. |
| Before release | The seven built-in arrangements need more variation. | Listen to each full loop, identify repetitive passages and review revisions with listeners. |
| Before release | Selecting tracks could obscure the player button. | Check the smallest window in three languages, including long filenames, paging and trackpad controls. |
| Before release | In live update checks, the 5.5.1 and first beta updaters found the correct signed `1.1.0-beta0` packages for both architectures. | On an idle Mac, test **Later** and **Install Now** from both versions. Confirm relaunch, saved preferences and manual DMG installation. Check that active playback blocks installation. Repeat the [upgrade checks](Docs/RELEASING.md#release-tags) for the first short tag. |

See the [playback glossary](GLOSSARY.md) and [release review](Docs/RELEASING.md#public-change-history).
Close each item only after verifying the reported behavior on the target setup.

## Feature scope

| Category | Scope |
|---|---|
| 1.1 core | Continuous playback, independent output selection, time/rest plans, Quick Play Lite, seven-track quality, schedules, settings, installation checks |
| 1.1 priorities | Clear time accounting, local history and interruption reasons, summary export, optional completion/error notifications |
| Advanced settings | Theme editor, meter style, DAC reference specs, preset files, update channel, changelog |
| Plan recovery | Manually continue interrupted sessions and split plans from history after reviewing output and gain |
| Output checks | Five-second channel, polarity, noise, sweep, bass and silence checks |
| Playback diagnostics | Local render timing and silence events, listener marks and summary export. Device listening tests remain open |
| Local music | Stream up to 100 tracks during burn-in. The separate listening player has its own queue and gain |
| Command line | CLI Preview covers all available commands in the beta. The app opens its main window by default. Use Settings → Terminal to try the prompt without registration. |
| After release | More burn-in signals, gapless listening, media keys and unattended updates |
| Excluded from 1.1 | Online streaming services and accounts, multiband EQ, DSD, bit-perfect modes, burn-in effect scoring, automatic gain increases, persistent helper, LTS |

## Release cadence

`1.1.0-beta1` is the final public beta for this release. Test fixes
internally on `dev` and promote the reviewed source to `main` once it meets
the [release criteria](#implementation-and-release-validation).

After `1.1.0`, reserve public betas for major releases.

| Update | Examples | Route to release |
|---|---|---|
| Patch | `1.1.1`, `2.0.1` | Verify the fix internally and ship on Stable |
| Minor | `1.2.0`, `1.3.0` | Test new features and upgrades internally and ship on Stable |
| Major | `2.0.0`, `3.0.0` | Test internally, invite public beta feedback, then review for Stable |

Review routine builds after **35 new commits** since the last successful
app build on the same line. After `1.1.0`, an urgent patch may proceed
sooner. Every release still needs regression tests, package verification
and review. See [when to build](Docs/RELEASING.md#when-to-build) and
[beta numbering](Docs/RELEASING.md#beta-numbering).

## Checks before 1.1.0

Keep [CLI Preview](Docs/TERMINAL.md) available throughout beta testing.
With simulated outputs, pending CLI prompts preserved newer choices made
in the app or a second terminal, including standalone `quickset`. The installed
beta0 completed a `7:30` Full cycle with the GUI closed. With the app open,
the CLI and GUI saw different device numbers for the same DAC, blocking
the first attempt. Simulated outputs with different device numbers for
the same DAC passed the updated `quickset` and `set-dac` checks. Repeat
the checks below on the installed candidate.

### Installed editions

- [ ] Test both editions with and without a saved DAC. Run the bundled
  CLI directly and through the registered command. Check invalid options,
  cancellation and simultaneous launches. Only one process should own
  the session.
- [ ] While `quickset` is open, change the output, lower the gain or edit
  the active earphones in the app. Repeat with the app closed using a
  second terminal. Confirming the old plan must leave playback idle and
  preserve the newer settings. Retry with a one-time override and confirm
  that the previous plan returns when the session ends.
- [ ] Change the selection in the app or a second terminal while `set-dac`,
  `set-iem` or **Use profile** in `iem` is open. Confirming the old menu
  must preserve the newer choice. Edit the profile's gain limit and
  check that a linked preset still requires confirmation.
- [ ] Choose between duplicate filenames in a narrow terminal. Space should
  select a row and Enter should confirm it.

### Playback and windows

- [ ] With the app open and idle, use `set-dac` and `quickset` on the
  PureAural at 384 kHz. Verify that both commands identify the same DAC.
  Complete a `7:30` Full cycle with the main window closed. Check for one
  completed record showing 6 h 15 min of signal and 1 h 15 min of rest.
- [ ] Attach the GUI to a session started with the bundled CLI. Close the
  original terminal after `cinder ui` returns. Playback should continue.
  Switch between the main window and Compact Player using the window
  buttons, menu bar, keyboard and CLI. Only the requested window should
  stay open.
- [ ] Close and reopen both windows, pause and resume from another
  terminal, then stop during a split rest. Verify one stopped record,
  no restart and no change to the output or sample rate.
- [ ] Repeat the [USB checks](#independent-output) on the release candidate.
  With the main window closed, reselect the DAC after each disconnect and
  confirm that `quickset` opens without restarting the interrupted plan.
  Changing the macOS default should keep playback on the DAC at 384 kHz.
  Disconnecting must never redirect audio to the speakers. Reconnecting
  must not resume playback.
  Compare any audible gaps with the session diagnostics.

### Appearance and input

In isolated window tests, the revised Cinder Dark and Cinder Light palettes
improved Start button contrast without changing the timer or meter colors.
Repeat the checks with saved themes from beta0 in the packaged app.

- [ ] Switch between System, Light, Dark, Cinder Light, Cinder Dark, High Contrast
  and Custom. Reopen the app and check the saved palette, button contrast,
  disabled states and meter alignment in English, Korean and Japanese.
- [ ] Check the 1180 × 740 window, menu bar and Compact Player with a keyboard,
  pointer and direct touch. Verify access to help and stage times without
  hovering, and precise gain and band adjustments without dragging.

### Distribution and updates

- [x] Verified the published beta1 downloads for Apple Silicon and Intel Beta,
  including the beta0 compatibility copies, four signed feeds and `SHA256SUMS`.
- [ ] Verify the [stable downloads](Docs/RELEASING.md#download-names-and-beta0-updates)
  for Apple Silicon. Check the DMG, ZIP, signed feed and `SHA256SUMS`.
  Verify Developer ID signing and notarization before publication.
- [ ] On a separate Mac, verify that beta0 can defer the beta1 update and
  blocks installation during playback. When idle, choose **Install Now**
  and check the version, channel and saved settings after relaunch.
- [ ] Verify the [Stable invitation](Docs/RELEASING.md#channel-selection-in-the-app)
  in the installed Apple Silicon beta1. Simulated releases cover deferral,
  channel saving and Intel filtering. Confirm that **Later** keeps Beta
  selected, switching survives relaunch and installation waits for consent.
  Check that Intel Beta still offers only Intel updates.
- [ ] Decide how to maintain Intel Beta between major releases before
  [Intel Legacy](Docs/RELEASING.md#intel-beta-and-legacy) takes effect.

### Profiles and saved data

- [ ] Check **Link sessions**, **Unlink** and `cinder history` in the next
  packaged app and CLI. Alternate between the app and Terminal, then reopen
  Cinder and verify each run contributes its recorded signal time only once.
  Isolated tests cover concurrent edits, failed writes, a batch of 500 runs
  and preserving older lifetime totals.
- [ ] Switch between two earphones that share a DAC and a gain preset.
  Check that editing, unlinking or deleting the preset preserves each
  profile's gain limit and total signal time.
- [ ] In an isolated installation, confirm that an unreadable history file
  blocks playback and scheduling. Restore the file and reopen Cinder.
  Check the active earphone and its gain limit before starting playback.

## 1.2.0 theme editor and sharing

Settings → Language & Appearance already includes a color editor and JSON
import and export. A valid import immediately replaces the Custom palette.
For sharing, preview a third-party theme before applying it and let the user
cancel without losing their colors. Check readability across playback states.
Round-trip the exported JSON on a second Mac. Reject invalid files and
unsupported versions without changing the active or saved theme.

## 1.2.0 target for CLI scheduling

The scheduling code calculates one-time and repeating starts from a playback
plan and a local scheduling preset. It checks the output identity and the
earphone gain limit. No Terminal command can register a schedule yet.

Before enabling it, review the proposed times and gain with the user, recheck
the device and profile at each start, and test cancellation, sleep, missed
starts and conflicts with app sessions. Never switch to another output when
the selected DAC disconnects.

## 1.3.0 keyboard navigation

The Playback menu already binds ⌘1 to Quick Play, ⌘2 to Music, ⌘3 to Output
and ⌘4 to Settings. Keep these shortcuts available. Document each mapping in
all three languages and verify focus from text fields, the Compact Player
and a closed main window. Switching tabs must preserve the active session
and leave modal confirmations intact.

## Implementation and release validation

Hold promotion for reproducible failures that lose settings or history,
interrupt playback, change the output or gain unexpectedly, or prevent
someone from reading or using a core control. Add a regression test for
each reported failure.

| Area | Current state | Remaining before stable release |
|---|---|---|
| Build | Source checks on push and manual staging for macOS | Verify the signed distribution build and installation |
| OS compatibility | Deployment target macOS 14; Xcode 27 / Swift 6.4 build tools retained | Run on macOS 14, 15, and 26; prioritize oldest/latest OS physical playback, menu/window, settings and sleep/wake checks |
| Swift 6 | Swift 5 mode with complete concurrency diagnostics and a separate Swift 6 check | Review concurrency and resource lifetimes before changing the default |
| Audio | [Independent output](#independent-output) tested on a MacBook Pro with a PureAural DAC | Check longer sessions, other USB devices, the headphone jack and Bluetooth. Verify the selected output after default changes and device loss. |
| Music | Offline tests cover playlist continuation, file loss and preset conversion | Measure streaming on a physical DAC and review the seven arrangements |
| UI/settings | Four main areas, pagination, offline help, playback shortcuts, Quick Play Lite implemented | Menu popup use, three languages, themes, minimum window, VoiceOver, errors, upgrades |
| Scheduling | One-time/repeating schedules and presets implemented | Time zones, DST, wake from sleep, cancellation on quit |
| Long sessions | 40-hour plans support continuous and split playback. Unplugging the DAC during a two-minute rest canceled the next session. | Test normal restart after a rest with the DAC connected. Measure CPU, memory and energy over 1, 8 and 40 hours, including simultaneous speaker playback and repeated cancellation. |
| Distribution | Local app with CLI and standalone CLI installers for Apple Silicon | Verify both installs, command lookup, app relocation, upgrades and settings retention. Complete Developer ID signing and notarization |
| Time/history | Time breakdown, whole-plan finish estimate, 500 local records, interruption reasons/export | Real long-session records, interrupted recovery, UI validation |
| Completion/errors | Optional notifications, preferences, denial/delivery-failure checks passed | Real signed-app banners and permission settings |
| Command line | Registration, quick setup, output and earphone selection, window controls and confirmed updates are available for testing. | Verify output selection, linked gain confirmation, duration, status, pause, resume and stop from Terminal. Test signed updates during idle and active sessions. Check simultaneous launches, window attachment, prompt exit, gain limits and history on a physical DAC before official CLI support |
| Update channel | Launch check, deferral, manual download and user-approved installation with a signed feed | Verify upgrades on supported systems. Widget builds use the manual path |

Automated signal tests do not establish listening quality on physical outputs.
Real-device noise continuity and all seven arrangements remain open release items.

Development stays on `dev`; app builds run manually at staging. Promote source
that meets these gates to `main` and manage releases with tags. Consider LTS only
after the first stable release, based on support needs and scope. See the
[release guide](Docs/RELEASING.md).
