# Cinder 1.1.0-beta1

Cinder is an audio burn-in app for earphones and headphones on Mac. Choose an
output, check the gain and run a session with noise, frequency sweeps or music.
Cinder keeps a separate record of signal time for each pair of earphones.

**Before playback**, take your earphones out and turn down the volume on your
Mac and DAC. Check the app gain before pressing **Start** or **Reset**. A saved
default of 0 dB remains 0 dB.

## Changes since 1.1.0-beta0

- **Terminal setup.** At the Cinder prompt, use `quickset` or `cinder quickset`. Press Space to select and Enter to confirm. Type `7:30` for 7 hours and 30 minutes, then review the plan before playback. Matching filenames show their folders.
- **DAC selection.** The app and Terminal can assign different numbers to the same connected DAC. This could prevent `quickset` or `set-dac` from accepting a valid output while Cinder was open. Both commands now match the device across processes.
- **Settings.** If another window changes the output, gain or active earphone profile during setup, reopen the prompt to review the new choice. Cinder also preserves unreadable display settings instead of replacing them with defaults.
- **Player windows.** Switching between the main window and Compact Player hides the previous window and keeps the session running. Menu bar playback buttons use Liquid Glass on macOS 26 and later when contrast and transparency settings allow it.
- **Start button.** Cinder Dark and Cinder Light now use a deeper orange background behind the white play icon and label. The timer and meter colors stay the same. The new colors apply when you reopen Cinder with either theme selected.
- **Downloads.** Choose the DMG or ZIP named for your version and processor. Longer filenames support updates from beta0. The single `SHA256SUMS` file covers both sets of downloads.
- **Update channels.** When 1.1.0 ships, Apple Silicon users can switch to Stable from the launch notice or choose Later to stay on Beta. Switching opens update settings so you can decide when to install. Intel Macs check Beta even if you previously selected Stable.

## Independent output selection

Listen to music or watch a video in another app while Cinder runs burn-in
on a USB DAC. Choose the built-in speakers as the macOS default and select
the DAC in **Quick Play**. Both devices must appear separately in macOS.
Changing the default during playback leaves Cinder on the selected DAC.

- **Check both outputs.** The **Output** tab shows the Mac’s default and Cinder’s selection side by side. **Output changes** lists the last 30 default switches and device disconnections recorded on this Mac. Clearing it leaves session history intact.
- **If the DAC disconnects**, Cinder ends the plan and cancels pending split sessions. After reconnecting, select the DAC again and start or resume manually.

Native stereo burn-in on supported USB DACs goes directly to the selected device. The
[routing tests](ROADMAP.md#independent-output) also covered 30 seconds of simultaneous
playback on MacBook Pro speakers at 48 kHz and the PureAural at 384 kHz.
Long sessions and other devices still need testing.

## Terminal

**CLI Preview** is available by default in the beta. Type `help` for the command list or `help run` for one command. A trailing `--help` displays usage without changing a profile. Commands may change before official support.

- **Open the prompt.** In Settings → Terminal, choose Open in Terminal or Copy CLI Command. The copied command opens the prompt in your current shell without registration.
- **Register a command for your account.** In Terminal settings, choose Register Command to create `~/.local/bin/cinder`. If you see `command not found`, copy the PATH command and run it in that Terminal window. Choose Remove Command to undo registration.
- **Show a running session.** Use `ui` or `compact` to control a foreground run in the app. Closing a window keeps playback going.

- **Manage earphones.** Run `cinder iem` to manage profiles and link gain presets. Move with ↑/↓, select with Space and confirm with Enter. Use `cinder set-dac` to choose a connected output without changing the system output.
- **Identify matching DACs.** If two outputs have the same name, match the device ID in `cinder devices` to the one in `set-dac`. Cinder rejects ambiguous identifiers and out-of-range menu numbers.
- **Set up a run interactively.** Use `cinder quickset` to choose an output, gain, signal, music and duration. The prompt uses the idle app’s current output and gain, subject to the gain limits. When the run ends, the previous plan returns with its clock at zero. The session summary keeps the actual time.
- **Run without a window.** Use `run --minutes 15` with the saved output or pass `--device NAME` to choose a different one. The session shares the app’s history and earphone gain limit. If no saved output is connected, `run` asks for a device in Terminal. In a script it reports the missing output and leaves the next line untouched.
- **Control the current session.** Use `status`, `pause`, `resume` or `stop` from another terminal. Use `start` with the selected output name to run the app’s current plan. See [Terminal commands](Docs/TERMINAL.md).

## Quick Play and scheduling

- **Choose a signal.** Play pink noise, band-limited noise, a gentle sweep or music alone. The 60-minute full cycle combines signals, music and rests. Without a selected track, only its music stage falls back to pink noise.
- **Check the six stages.** Tap the stage counter or the bar below it to see each signal and rest, its duration and the current stage. Playback stays in place.
- **Set a duration.** Run 40 hours continuously, split 40 hours into sessions with your own rest intervals, or enter a duration from 1 minute to 1,000 hours. The full cycle requires at least 60 minutes per session, including the last one. The 40-hour options are presets. You can choose a shorter or longer plan.
- **See why Start is unavailable.** The playback bar points to the setting that needs attention. Check the output, signal and duration before starting.
- **See when the plan will finish.** Quick Play counts down to the next signal, rest or session end. Open **Time breakdown** to compare signal time and rests. Rests within a cycle count toward session time. Breaks between sessions extend the plan. The last session uses the remaining time.
- **Schedule a start.** Confirm a one-time start or a repeating schedule with an interval in days and a run count. If a start is missed by more than a minute, playback stays off. Importing a playback or schedule preset in JSON or YAML leaves the schedule inactive.
- **Follow a session from the menu bar.** A larger white outline of the Cinder flame marks idle. A waveform marks playback, a moon marks a rest and a clock marks a scheduled start. Pause, completion and playback errors have separate symbols. In **Settings → Language & Appearance → Menu bar**, choose the icon alone, a compact progress ring, elapsed or remaining session time, session progress or the estimated finish of the entire plan.
- **Desktop widgets.** In widget-enabled builds, add Burn-in session to check the remaining time and estimated finish. Earphone progress compares recorded signal time with each pair’s goal. Rest and pause time do not count.
- **Control playback outside the main window.** Press **⌘5** to open the Compact Player. Click the menu bar icon to choose an output and duration or use a saved split plan. During playback, Quick Play Lite shows the remaining session time, progress, earphones, output, signal, gain and estimated finish. Pause, resume or stop from the same panel. Closing the window keeps the session and schedule active. **⌘Q** ends playback and cancels pending sessions.

## Earphone profiles and gain

- **Track each pair separately.** In **Settings → Earphone profiles**, set a goal and save a playback setup. Signal time excludes rests, pauses and output checks. Choose **Until goal** in Quick Play or the menu bar to stop when the remaining signal time runs out. This one-time plan can end mid-cycle or within a minute. Other plans keep their own duration.
- **Set a maximum app gain.** Edit an earphone profile to limit gain across starts, resets, presets, scheduled sessions and resumes. Band boost uses the same allowance. Turning it off leaves the reduced gain in place. The limit does not control your Mac or DAC volume.
- **Save the current gain from the profile editor.** Link an existing preset or create one with the current app gain. Leave the preset name blank to use the earphone name. Moving the gain control alone creates no presets.
- **Choose what to update.** **Overwrite** updates the linked preset for every profile using it. Cinder asks first if it is shared or its saved output would change. **Save as new** gives the edited profile its own preset and preserves the original.
- **Switch earphones on the same DAC.** If the linked gain differs, compare both values and choose **Apply gain** or **Keep current gain**. Either choice switches profiles. Applying a preset from another or unidentified output requires confirmation. A change of output invalidates a pending confirmation.
- **Reset the app gain.** In **Output → Digital output**, adjust gain from −60 to 0 dB. Fixed a problem where **Reset** could raise gain to 0 dB without a saved default. It now restores **−30 dB** in that case. **Save as default** sets the reset value and startup gain. Applying a preset leaves that default unchanged.

## Output checks and live audio

- **High-rate DACs.** Cinder renders noise, sweeps, music and earphone checks at the selected device rate from 32 to 384 kHz, including 352.8 kHz. It leaves the DAC settings alone.
- **Compatibility playback.** In Output, choose Compatibility for a DAC above 192 kHz and up to 384 kHz. Cinder halves the internal rate and the Mac mixer converts to the DAC rate. Switching outputs resets the choice. Conversion is automatic above 384 kHz up to 768 kHz.
- **This run only.** In Output, temporarily lower Cinder’s internal sample rate. A 384 kHz DAC can stay at 384 kHz while Cinder renders at 48, 96 or 192 kHz. The previous mode returns after one plan or output check, including when you stop early.
- **Device details.** Compare rates reported by macOS with short hardware tests and the latest completed playback on this Mac. Warnings identify diagnostic events and listener marks. Clear a device’s local records without changing earphone totals.
- **Compare audio formats.** Use the arrows beside a local track to compare source and device PCM. Cinder labels missing information and displays the encoded file rate separately.
- **Music player.** Music opens directly in the player. Choose Advanced to edit your burn-in playlist or pick a preset. Play local files or the seven built-in tracks, seek or skip tracks. Tap − or + to adjust player gain by 1 dB without changing burn-in gain. Music continues when you close the main window. Use Music in the menu bar or Compact Player to skip tracks, seek, pause, resume and stop. Switch to Quick Play after stopping to start burn-in. Changing the output or quitting Cinder stops playback. The app keeps burn-in time and the selected playlist unchanged.
- **Check compatibility.** Output follows sample rate changes and shows whether Cinder can play at the device rate. Unsupported rates block playback, checks and scheduling. If the driver omits the rate, Cinder checks the audio engine before playing.
- **Check the device.** Click its name in the playback bar to see the connection, device sample rate, channels, active signal and earphone progress. Cinder refreshes device information when playback starts and when you return to the app. Reference specifications for the Mac and DAC are listed separately.
- **Compare the formats.** Turn on **Settings → Language & Appearance → Show audio details** to see Cinder’s 32-bit floating-point stereo PCM format and the active render rate when available.
- **Check new earphones.** Open Output check from Quick Play or Output. Play six checks in 30 seconds or replay individual steps. After all six, save your own verdict and an optional note to the selected profile. Each save replaces its previous result. Checks do not count toward burn-in.
- **Run a five-second check.** Choose left, right, alternating channels, mono noise, stereo noise, reversed polarity, sweep, bass or silence. The check uses the lower of your current gain and −30 dB. It leaves your settings and burn-in history unchanged.
- **Adjust a band during playback or a pause.** Boost bass (100 Hz), mids (1 kHz) or treble (8 kHz) by 1–6 dB. Drag the slider or tap the dB value to choose a level within the earphone limit. The spectrum highlights the selected band. Each session starts with boost off.
- **Read the meters.** Peak captures the highest level between updates. RMS uses 100 ms intervals and excludes paused silence on resume. Both meters show digital levels before system volume. They cannot tell you the sound pressure at your ears.

## Music and playback reliability

- **Edit the burn-in playlist.** The music source selector now stays clear of the button that returns to the player when you select tracks.
- **Choose a track.** Loop one of seven built-in tracks or add local files and arrange the playlist. The revised arrangements keep their original tempos and loop lengths.
- **Check conversion before playback.** Music shows the format, duration, sample rate, channel count and available bit depth. An arrow shows the conversion target when rates differ, such as 96 kHz → 44.1 kHz. Playback filters and fades leave the original file unchanged.
- **Use longer playlists.** Choose up to 100 local tracks without the former ten-minute limit. Each 15-minute music stage picks up where the last one ended. The playlist repeats in order until the session ends. Cinder reads ahead during playback, so keep the files available. If it cannot read audio in time, it records an interruption.
- **Pause or disconnect.** The engine stops after the pause fade and reports resume failures. Changing or disconnecting the output stops playback and cancels remaining sessions. Cinder restores the selected output when available without starting playback.
- **Signal levels.** Cinder reduces louder signals and tracks toward a shared digital RMS level. For local tracks, a loud passage can reduce the level for the rest of that track. Adjacent signals blend for 50 ms. App gain, device volume and quieter tracks stay unchanged. Equal digital levels can still sound different.
- **Noise continuity.** Pink and band-limited noise now stream without a 12-second loop. Sweeps keep their phase and level through each turn. Mark a gap from the menu bar to record the current stage and render rate. Continuous playback on physical devices still needs testing.

## Session history and recovery

- **Review the latest 500 runs** in **Settings → Session history**. Search by device, earphone or result. Copy or export a summary with signal, rest, preparation and pause times, gain range and how the run ended. Earphone totals outlast the history limit.
- **Continue an interrupted plan.** Cinder saves progress about every five seconds and on state changes. Choose **Continue plan** from a summary or history, then review the output, gain and profile. Recovery uses the last checkpoint and the current local playlist. Reopening the app starts no audio and restores no repeating schedule.
- **Mark a dropout.** Press **⌥⌘G** while Cinder is active. Compare your mark with timing and silence events in the summary. Cinder checks its digital signal and may miss a gap at the output device.
- **Choose silent notifications** for completion, playback errors, output changes and missed schedules. Cinder asks for permission when you enable them. History works even if you decline.

## Design and controls

- **Switch themes without moving the controls.** Buttons keep their size across themes. Peak/RMS bars, needles and the spectrum share the same height in Quick Play and Output, so the gain controls stay in place.
- **Choose a theme.** System, Light and Dark use blue for the progress ring, playback buttons, Peak/RMS meters and spectrum. Cinder Light and Cinder Dark keep their orange accents.
- **Read session details.** The timer labels, stage counter and plan details use your theme’s secondary text color, including in High Contrast.
- **Return to Custom.** Switching to another theme keeps your last edited or imported colors available in Language & Appearance, even after you reopen Cinder.

- **Drag to select.** On macOS 26 or later, the main tabs, session plan, band boost and Peak/RMS or spectrum selector share a Liquid Glass control. Release over an option to select it, or outside the control to cancel. Moving across several bands leaves the sound unchanged until you release. The selected band keeps its boost level.
- **Read the selected option.** A light gray capsule marks the selection. Higher contrast adds an underline. The controls respect Reduce Motion and Reduce Transparency. Earlier versions of macOS use standard segmented controls.
- **Switch themes and resize the window.** Fixed tabs overlapping the app name and controls crowding the edges when a three-line error appears with needle meters at the minimum window size.
- **Edit time and gain.** Select **Custom duration** and click the timer or pencil. Type a value or hold − or + to adjust time repeatedly. Gain buttons move 1 dB per click in Quick Play, with 2 dB steps also available in Output. Holding a gain button does not repeat.
- **Use the trackpad.** Swipe horizontally with two fingers over the music library, playlist or session history. Only that list changes page. Each version’s changelog fits on a single screen. Click a filename or the space beside it to toggle selection. Larger buttons help with track order, device refresh and player controls. Hover over an info icon for a summary, including during playback. Click for the full explanation.
- **Use shortcuts.** **⌘Return** starts, pauses or resumes playback. **⌘.** stops it. **⌘1–4** switch main views and **⌘,** opens Settings.
- **Personalize Cinder.** Choose English, Korean or Japanese, edit or exchange themes, and select bar or needle meters. Schedule and history dates follow the app language.

## Updates

- **Check for releases.** Cinder checks once at launch. Choose **Later** to defer the download. Select **Beta** or **Stable** in **Settings → Updates**. Changing channels leaves playback and schedules alone.
- **Moving to 1.1.0 on Apple Silicon?** Once it ships, [install the release DMG](Docs/INSTALLING.md#installing-cinder-110). Keep your settings and earphone profiles.
- **Download a disk image.** Choose **Download DMG** to get the package for your processor. Cinder checks the size and SHA-256 supplied by GitHub. Failed checks discard the download. Existing files are preserved.
- **Install when ready.** Finish playback and cancel scheduled sessions. For a signed update, **Install Now** downloads and verifies the app, replaces it and reopens Cinder. For a manual update, choose **Show in Finder**, quit with **⌘Q** and replace Cinder in Applications.

## Availability and testing

This is a beta release for Apple Silicon Macs running macOS 14 or later.
[Intel Beta](Docs/INSTALLING-INTEL.md) targets macOS 14–26 and has only been tested
through Rosetta. The last Intel build moves to Legacy when macOS 28 ships publicly.
See the [installation guide](Docs/INSTALLING.md) for signing and first-launch
information. Physical output continuity, listening checks for the seven tracks,
long sessions and compatibility with macOS 14, 15 and 26 remain under review.
See [validation status](ROADMAP.md#compatibility-and-limits) for details.
