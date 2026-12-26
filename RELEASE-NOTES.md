# Cinder 1.0.0-dev

**Audio burn-in, made simple.**

Cinder is an audio burn-in app for earphones and headphones. Choose pink noise,
music, or a frequency sweep and start a burn-in session that fits your needs.
Set playback and rest times, follow progress from the menu bar, and keep your
burn-in history in one place.

The current version is 1.0.0-dev, targeting macOS 14 or later on Apple Silicon.
Testing on macOS 14, 15, and 26 is still in progress.

## Changes in build 5.2.0 since 5.1.0

### Gain and earphone profiles

- **Reset now returns to −30 dB when no default is saved.** In build 5.1.0, **Output → Digital output → Reset** could raise the app gain to 0 dB. Check the value shown under Reset before clicking. A value you explicitly saved with **Save as default**, including 0 dB, still takes precedence. Applying a preset leaves that default alone.
- **Save a gain with the earphones.** Set the app gain, then add or edit an earphone profile. Choose an existing preset or save the current value there. Leave the name blank to use the earphone name. Adjusting gain during playback creates no presets.
- **Overwrite or Save as new.** Overwrite updates the linked preset for every profile that uses it. Cinder asks first if another profile shares it or if the saved output would change. Save as new links a separate preset to the profile you’re editing and leaves the original intact.
- **Switch earphones on the same DAC.** If the linked gain differs, Cinder shows both values. Choose **Apply gain** to use the saved value or **Keep current gain** to switch profiles without changing the level.
- **Check the output before applying a preset.** If a preset was saved on another device or has no device ID, review the output and gain before applying it. If the output changes during confirmation, the pending change is discarded.

### Output and music

- **Click the device name in the playback bar** to open Output. See the connection type, device sample rate and channel count beside the current signal and the selected earphones’ recorded signal time and goal. Published Mac and DAC specifications are listed separately.
- **Compare device and app formats.** Enable **Show audio details** in Settings to see Cinder’s 32-bit floating-point stereo PCM format and the active render rate when available. Output now refreshes when playback starts and when you return to Cinder.
- **Check sample rate conversion in Music.** Tracks show the format, sample rate, channel count and available bit depth. For example, a 96 kHz file playing at 44.1 kHz shows the conversion target. Matching rates need no arrow. The original file stays unchanged.

### Trackpad controls

- **Set a duration.** In **Quick Play → Custom duration**, click the time or the pencil. Type a value or hold − or + to change it repeatedly. Quick Play gain buttons move 1 dB per click. Output also offers 2 dB steps. Holding a gain button does not repeat.
- **Turn pages locally.** Swipe left or right with two fingers over the music library, playlist, session history or changelog. Each list has its own position and arrow buttons. In Music, click a filename or the space beside it to toggle selection. The playlist’s reorder buttons are larger.
- **Open help on demand.** Moving across an info icon no longer opens a large popover. Pause for a tooltip or click for details. The compact player, refresh, earphone and schedule controls are easier to click.

### Window layout fixes

- Fixed the main tabs overlapping the app name when switching themes. The tabs stay centered.
- Fixed playback controls crowding the bottom edge at the minimum window size with needle meters and custom themes. Playback notices now appear below the timer.

## Highlights in build 5.1.0

- **Burn-in history** — Track goals and playback time for each pair of earphones. Review completed or interrupted sessions and pick up from the last checkpoint.
- **Live audio** — Watch the spectrum as you boost bass, mids or treble. Cinder now prepares only the signals you select to reduce processing and memory use.
- **Output and diagnostics** — Run nine output checks, including left and right channel tests. Press ⌥⌘G to mark a gap you hear and compare it with automatic diagnostics.
- **Design** — The app icon and Quick Play have a new Liquid Glass look. Press ⌘5 to control burn-in from the Compact Player.

## Playback and music

- Quick Play shows the current signal and the time until the next signal, rest or session end. Open **Time breakdown** for signal and rest totals.
- Choose files from your Mac or a built-in preset when the music library is empty. The pink noise fallback applies only to the music step of the full cycle.
- Play pink noise, band-limited noise, music, or sweeps individually, or use a full 60-minute cycle with rests. Set sessions from 1 minute to 1000 hours in one-minute increments.
- Quick Play offers continuous 40 hours, split 40 hours, and custom duration. Set each split session and rest interval; the last session uses the remaining time. The app shows session count, estimated duration including rests, and completed sessions, and starts the next session after its rest.
- Output, plan, progress, gain, and playback controls fit in one Quick Play view without scrolling. Stop, Quit, or an output change cancels remaining split sessions. A start missed by more than one minute does not resume automatically.
- The macOS menu bar shows status, remaining time, output, and the next schedule, with pause, resume, stop, and schedule cancellation. Closing the window keeps playback running; Open Cinder returns to it. Quit Cinder or ⌘Q ends playback and cancels remaining plans.
- Quick Play Lite offers output selection, 1/2/4/8/40-hour or custom duration, and player-style start/pause/resume/stop buttons. It shares the existing split plan, signal, music, and gain. Device/time changes are locked during a run or schedule, and windowless device selection uses the same validation and settings storage.
- Review the source format and any sample rate conversion before playback. Local tracks use filters and fades. Cinder checks the first audio samples when you add files and reads the selected tracks in full when playback starts.
- Seven built-in tracks are available: Classic, Balanced, Electronic, Acoustic, POP, Rock, and Metal. Revision 5 revises introductions, bridges, instrument entries, reprises, and endings while preserving BPM and loop length. The chosen track loops until the session ends.

## Time, history, and controls

- Plan summaries distinguish session time, signal intervals, cycle rests, and rests between sessions. The whole-plan finish estimate reflects pauses, preparation, and rests.
- Store the latest 500 runs locally, including completion, user stop, device change, failure, app quit, and missed schedules. Search history and copy or export time, rest, gain-range, and completed-session summaries.
- Save history about every 5 seconds and on state changes. After an unexpected exit, restore only up to the last checkpoint without starting playback.
- Optionally enable completion/error notifications in Settings. Permission is requested when enabled, and banners are silent. Denied permission does not remove history.
- Open Output to check the device, compare saved gain levels, or view Mac information. The Settings sidebar includes appearance, notifications, session history, and About. Schedule and history dates follow the app language.
- App-local shortcuts: `⌘Return` starts/pauses/resumes, `⌘.` stops, `⌘1`–`⌘4` switch areas, and `⌘,` opens Settings.

## Output, schedules, and preferences

- Boost bass (100 Hz), mids (1 kHz), or treble (8 kHz) by 1 to 6 dB in Quick Play or Output. Switch bands while playing or paused. Meters reflect the boost. Each session starts with it off.
- Select and save Dev/Stable under Updates in Settings. Installed version/channel remain visible separately. No stable release exists yet, and update download/installation are not implemented. Selection does not alter playback, schedules, or the installed app.
- Adjust gain from −60 to 0 dB and save named presets. Reset restores the default saved in Digital Output, or −30 dB if you haven’t saved one. Applying a preset leaves this default unchanged.
- When a gain preset comes from another output or has no saved device ID, review the output and gain change before applying it.
- Save the current app gain to the linked preset or create a separate preset for one earphone profile. Cinder asks before overwriting a shared preset or changing its saved output. When you switch profiles, Cinder asks before changing the gain, even on the same DAC.
- Compare the device sample rate and channels with Cinder’s stereo PCM format in Output. Check the current signal and earphone progress, or click the playback bar’s device name to open Output. Published Mac and DAC specifications stay separate.
- Set one-time or daily repeating schedules and a total run count. Import/export playback and schedule presets as JSON/YAML. Schedules require explicit activation and are cancelled when the app quits.
- English, Korean, and Japanese; system/light/dark appearance and custom themes; bar or needle Peak/RMS meters.
- Preserve existing duration, gain, theme, music selection, and presets. Launching the app or loading a preset does not start playback or activate a schedule.

## Improvements

- Revised processing that caused volume dips at pink and band-limited noise loop boundaries.
- Stop the engine after the pause fade completes and report resume failures. Clean up playback state and resources on stop, output change, or disconnection.
- Improve cancellation during music preparation and reduce unnecessary conversion and copies. Check required memory before handling large files.
- Separate Peak/RMS measurement from UI refreshes and prevent paused silence from affecting RMS immediately after resume.
- Improve duration display after completion and progress reset after settings changes. Reduce repeated meter refreshes and apply theme background/text colors together.

## Validation still in progress

Automated Mac signal tests passed, but continuous noise output needs further checks
with physical earphones and output devices. The seven revised arrangements still
need listening evaluation and refinement. Long sessions, output changes,
scheduling/wake behavior, and distribution validation remain open.

Current builds are for development. Digital gain and meters do not represent actual
sound pressure. The 60-minute cycle describes playback structure; 40 hours is an
available plan, not a universal burn-in recommendation. Session time includes
rests inside a full cycle; rests between sessions are additional.
See [VALIDATION.md](VALIDATION.md) for evidence and limits.
