<h1 align="center">
  <img src="Docs/Images/Cinder.png" width="104" height="104" alt=""><br>
  Cinder
</h1>

<p align="center">
  <strong>Audio burn-in, made simple.</strong><br>
  <strong>English</strong> &nbsp; <a href="Docs/Locales/README.ko.md" lang="ko">한국어</a> &nbsp; <a href="Docs/Locales/README.ja.md" lang="ja">日本語</a>
</p>

Cinder is an audio burn-in app for earphones and headphones on Mac.
Listen to music on your Mac’s speakers while Cinder sends burn-in audio
only to the earphones connected to your USB DAC.
Choose pink noise, frequency sweeps, your own music, or one of seven built-in
tracks. Set playback and rest times, control sessions from the menu bar, and
review past sessions.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/quick-play-en-dark.png">
    <img src="Docs/Images/quick-play-en-light.png" width="100%" alt="Quick Play showing the remaining burn-in time, live spectrum and 100 Hz bass boost">
  </picture>
</p>

<details>
<summary>See more screenshots</summary>

**Separate outputs**<br>
In this example, Cinder sends burn-in audio to a USB DAC at 384 kHz. Other apps use the MacBook Pro speakers.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/output-en-dark.png">
    <img src="Docs/Images/output-en-light.png" width="100%" alt="Output showing a USB DAC selected in Cinder and MacBook Pro speakers selected in macOS">
  </picture>
</p>

**Burn-in playlist**<br>
The next music stage picks up where the previous one ended.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/playlist-en-dark.png">
    <img src="Docs/Images/playlist-en-light.png" width="100%" alt="Music → Advanced with four example tracks totaling 17:55 and conversion from 96 to 48 kHz">
  </picture>
</p>

**Menu bar controls and new earphone check**<br>
The menu bar preview shows the `dev` layout. Click the remaining time to see progress and control playback.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/menu-bar-en-dark.png">
    <img src="Docs/Images/menu-bar-en-light.png" width="312" alt="Menu bar controls showing the active earphone profile, time remaining and playback buttons">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/Images/earphone-check-en-dark.png">
    <img src="Docs/Images/earphone-check-en-light.png" width="420" alt="New earphone check with six tests, individual replay buttons and a field for listening notes">
  </picture>
</p>

</details>

The current version is **1.1.0-beta1**, targeting **Apple Silicon Macs running macOS 14 Sonoma or later**.
This is a beta for the first stable release. See the
[release notes](RELEASE-NOTES.md) for features and changes.
Compatibility testing on macOS 14, 15, and 26 is still in progress. See the
[current limitations and validation status](ROADMAP.md#compatibility-and-limits).

**Intel Beta** targets macOS 14–26. We test it with Rosetta on Apple Silicon
and have not verified it on an Intel Mac. When Apple releases macOS 28 to the
public, the last Intel build will remain available as **Intel Legacy**.
[Download a beta](https://github.com/alienatiz/Cinder/releases) | [All versions](Docs/RELEASES.md) | [Intel installation guide](Docs/INSTALLING-INTEL.md)

## Getting started

1. Open your locally built `Cinder (Beta).app`. See **Build locally** below for build instructions.
2. In Quick Play, select the output connected to your earphones or headphones.
3. Choose a signal and a playback plan. A full cycle requires at least 60 minutes; split plans let you set each session's duration and the rest between sessions.
4. For music during burn-in, open **Music → Advanced** and choose a built-in track or add files from your Mac.
5. Keep earphones out of your ears, start with low system/DAC volume, and check the output and app gain before pressing Start.

Pause, resume, or stop from the main window or the menu bar during playback.
Built-in signals and music work without an account or internet connection.

## Features

- **Independent output selection** lets you choose a different device for burn-in. When macOS lists the speakers and USB DAC separately, set the speakers as the Mac’s default and select the DAC in **Quick Play**. Changing the default leaves burn-in on the DAC.
  In a [30-second playback test](ROADMAP.md#independent-output), the speakers played at 48 kHz while the DAC stayed at 384 kHz.
- **Quick Play:** Choose noise, music, a frequency sweep, or the 60-minute full cycle. Start, pause, resume, and stop in one view.
- **Quick Play Lite:** The menu bar shows the time left in the current session, the countdown between split sessions or the scheduled start time. Click the icon to select an output and duration or control playback.
- In **Settings → Language & Appearance → Menu bar**, choose the icon alone, a progress ring, elapsed or remaining session time, session progress or the estimated finish of the entire plan.
- **Desktop widget** — In a widget-enabled build, open Cinder once. Choose **Edit Widgets → Cinder → Burn-in session** on the desktop. The small widget shows the countdown. The medium widget adds the output and estimated finish.
- **Earphone progress** shows recorded signal time and the target in hours and minutes. The small, medium and large widgets show one, two and five profiles respectively, with the selected pair first.
- **Diagnostics** in Quick Play and Output shows timing and silence events during burn-in. Press `⌥⌘G` while Cinder is active to mark a gap you hear. Session history and exports keep counts and the latest eight events. Device output is not measured.
- **Continue plan** in the session summary or Settings → Session history resumes from the last checkpoint. Confirm the current output, gain and original profile. Remaining split rests are respected. Local music uses the current selection. Repeating schedules stay off.
- **Compact Player** opens with `⌘5` or the small window button in Cinder and Quick Play Lite. On `dev`, it replaces the main window. Choose **Open Cinder** to switch back. Closing either window keeps playback and schedules running.
- **Live spectrum** shows the digital signal after app gain and band boost. In Quick Play or Output, switch from **Peak/RMS** to **Spectrum**. The outlined bar marks the boost frequency.
- **Earphone profiles** in Quick Play or Settings track signal time for each pair. Use **Apply setup** to load the signal, plan and music source without changing the gain, output or local playlist.
- In an earphone profile, link a preset or save the current app gain. **Overwrite** updates the linked preset for every profile that uses it. **Save as new** keeps the original and links a separate preset to this profile. Cinder asks before changing the gain when you switch profiles, even on the same DAC.
- **Session summary** shows the outcome, signal time and rests when a run ends. Copy or export the details from Quick Play. Closing the summary keeps the history entry.
- **Next stage** shows the time until the next signal, rest, or session end. The countdown pauses with playback. A separate countdown runs between split sessions.
- **New earphone check** in Output check plays six steps in 30 seconds. Replay any step, then save your own result and note to the selected profile. Saving replaces its previous check.
- **Output check** in Quick Play and Output offers left, right, alternating channels, mono or stereo noise, reversed polarity, sweep, bass and silence. Compare identical 2.5-second samples on each side. Checks run for five seconds after confirmation at the lower of your current gain and −30 dB. They leave settings and burn-in history untouched.
- **Music → Advanced** manages your burn-in playlist. It shows each track’s format, sample rate, channel count and bit depth when available. If the rates differ, the row shows the conversion for playback. Reorder local tracks or repeat one of seven built-in tracks.
- Choose up to 100 local tracks with no limit on total length. The full cycle resumes the playlist at the next 15-minute music stage. Keep the files available until the session ends.
- In **My music**, use the arrows beside a track to compare its sample rate, bit depth, channel count and PCM bitrate with the current output reported by macOS. File bitrate is shown separately. Matching values do not guarantee bit-perfect playback.
- **Music** opens the player. Listen to local files or built-in tracks and compare the source with your output. **Advanced** opens burn-in settings. Choose **Music player** to return. **Open** replaces only the player queue with up to 100 local mono or stereo files (8–384 kHz, subject to macOS decoding). Use Space to pause or resume and drag the timeline to seek. The player starts at the lower of −30 dB and your current gain, respects the earphone limit and keeps playing across tabs. Closing the main window keeps your queue and playback position. Music continues until you stop it, the queue ends or you quit Cinder. Burn-in and scheduled playback must be idle. Listening adds no burn-in time.
- **Output** shows Cinder’s device alongside the macOS default. Unplugging the DAC ends the session and cancels the rest of the plan. Reconnect it, select it again and start or resume manually. **Output changes** lists the last 30 changes on this Mac.
- **USB DACs** can play stereo PCM at 32–384 kHz, including 352.8 and 384 kHz. Cinder keeps the device sample rate unchanged.
- **Compatibility** in Output lets you render at half the DAC rate above 192 kHz through 384 kHz. The Mac mixer converts to the device rate. Conversion is automatic above 384 kHz through 768 kHz. Switching outputs resets your choice.
- For a single plan or output check, open **This run only** in Output and select a lower internal rate. For example, render at 96 kHz with the DAC still at 384 kHz. Pauses and split breaks keep your choice. Finishing or cancelling restores the previous mode.
- **Output → Device details** separates the driver’s supported rates from Cinder’s hardware tests and playback on this Mac. The latest completed session or output check per device and rate pair stays local. Clear these records without affecting burn-in totals.
- **Output** shows the connection, sample rate and channel count alongside the signal and earphone progress. Turn on **Show audio details** in Settings to see the device format in the playback bar and Cinder’s PCM format in Output. Click the device in the playback bar to return to Output.
- **Schedule:** Set one-time or repeating schedules. Import and export playback and schedule presets as JSON/YAML.
- **Settings:** Choose English, Korean, or Japanese; system, light, dark, or custom themes; bar or needle meters; and a Beta or Stable update channel preference.
- **Session history (Settings):** Review the latest 500 runs, including time, rests, gain, and completion or interruption results. Search records, copy summaries, or export them.

During playback or a pause, open **Quick Play** or **Output** and choose a band
under **Band boost**. Raise bass (100 Hz), mids (1 kHz), or treble (8 kHz) by
1 to 6 dB. Start at +1 dB and check the meters. You can turn the boost off
from the menu bar. Each session starts with boost off, including split sessions.

App gain starts at −30 dB and can be adjusted manually from −60 to 0 dB.
Choosing a device or reference profile does not change gain automatically.
Digital gain and meters do not represent actual sound pressure. Opening the app
or loading a preset does not start playback or activate a schedule.

## Playback plans

| Plan | Behavior |
|---|---|
| Continuous 40 hours | Run one 40-hour session |
| Split 40 hours | Set session duration and rest intervals; the final session uses the remaining time so sessions total 40 hours |
| Custom duration | Run one session from 1 minute to 1000 hours, in one-minute increments |

For example, 3-hour sessions with 30-minute rests produce thirteen 3-hour sessions
and a final 1-hour session. Thirteen rests bring the estimated total to 46 hours
30 minutes. The next session starts after its rest. Closing the window keeps the
plan running. Stop, Quit, or loss of the selected Cinder output cancels the remaining
plan. If a start is missed by more than one minute, for example after sleep,
Cinder does not resume it automatically.

40 hours is an available plan, not a universal burn-in recommendation.
Session time includes rests within the selected full cycle; rests between sessions
are added separately. Open **Time breakdown** in Quick Play to compare session
time, signal time, cycle rests, and rests between sessions. The finish estimate covers the entire split
plan and moves later during preparation or pauses. With a full cycle, every
session, including the last, must be at least 60 minutes.

Quick Play Lite offers single sessions of 1, 2, 4, or 8 hours, a custom duration,
or the continuous 40-hour plan. You can also select your existing split 40-hour
plan. Adjust session lengths, rests, signal, music, and gain in the main window;
Lite uses the same settings. Opening the popup does not change your plan. Device
and time controls are locked during playback or while waiting for a schedule.

Choose **Music** in the menu bar or Compact Player (⌘5) to control your queue. Skip tracks,
drag the timeline, pause, resume or stop. After stopping, choose **Quick Play** to return
to burn-in. Music and burn-in continue when you close the window or press ⌘W. **Quit Cinder or ⌘Q** stops playback
and cancels remaining schedules and plans. Choose **Open Cinder** in the menu bar
to return to the session. Relaunching does not automatically restore playback or
schedules. Hold ⌘ and drag the Cinder menu bar icon to reposition it. See [Apple's menu bar guide](https://support.apple.com/guide/mac-help/whats-in-the-menu-bar-mchlp1446/mac).

## History and current limitations

Session history stays on this Mac. After an unexpected exit, Cinder restores the
last saved records without restarting playback or schedules; the most recent
activity may be missing. History shows the latest 500 records. Each earphone
profile keeps its signal time beyond that limit, excluding rests, pauses, and
output checks. Choose **Until goal** in Quick Play to stop at the remaining signal time, even partway through a cycle. Other plans keep their own duration. Records and
summaries include the chosen profile name but omit music paths and device identifiers.

**Coming after 1.1.0-beta1.** In **Settings → Session history**, choose **Link sessions**
and select a profile and one or more past runs. Review the signal time and new
total before saving. A stopped run counts only up to its last recorded signal.
Each run can count toward one profile. To move it, select the linked run,
choose **Unlink**, then link it to the other profile. Unlinking keeps the history.

This is a beta. Real-device playback, built-in music quality,
long sessions, and installation are still being evaluated. See the
[validation status](ROADMAP.md#compatibility-and-limits) for confirmed checks and remaining limitations.

## Terminal

**CLI Preview** lets you try the command-line interface in the 1.1.0 beta.
Commands may change before official support.
The 1.0.0-dev downloads do not include the CLI.

[Local installers](Docs/BUILDING.md#terminal-only-build) offer the app with
CLI or a standalone CLI. The standalone edition opens a prompt and has no
window controls. The instructions below cover the app edition.

- **Try it without registration.** Open **Settings → Terminal → Open in Terminal**.
  At the `cinder>` prompt, type `help` or `status`. Type `exit` to leave the
  prompt while the app keeps playing.
- **Run `cinder` or `cinder cli` from your shell.** Installing the app leaves these
  commands unregistered. In **Settings → Terminal**, choose **Register Command**.
  If you see `command not found`, run `export PATH="$PATH:$HOME/.local/bin"`
  in that window and try `cinder --version`. Cinder leaves shell settings unchanged.
  [Terminal guide](Docs/TERMINAL.md#register-the-command-for-your-account)

| Shell command | What it does |
|---|---|
| `cinder` | Open the main window. |
| `cinder cli` | Open the interactive prompt. |
| `cinder devices` | List available audio outputs and connection types. |
| `cinder set-dac [NAME]` | Move with ↑/↓, select with Space and save with Enter, or pass the output name. The macOS output and DAC sample rate stay the same. |
| `cinder iem` | Select a profile or action with Space and confirm with Enter. Add, edit or delete profiles and link gain presets. |
| `cinder iem add [NAME]` | Create and select a profile with a target time and optional gain limit. Use `cinder iem list` to see totals. |
| `cinder iem edit [NAME]` | Rename a profile or change its target and gain limit without losing progress. |
| `cinder iem delete [NAME]` | Confirm deletion of the profile and its total. Session records and presets remain. |
| `cinder iem gain [NAME]` | Create, link or unlink a gain preset. Use `set-iem` to apply it. |
| `cinder set-iem [NAME]` | Select a saved earphone profile. Review the output and gain before applying its linked preset. |
| `cinder update [--check]` | Check the selected release channel. Use `--check` for lookup only, or confirm installation when idle. |
| `cinder quickset` | Choose an output, gain, signal, track if needed, and duration. Review the summary before starting. |
| `cinder run --minutes N` | Start immediately on the saved output with the selected earphone profile. Use `--device NAME` to override the output once. |
| `cinder status` | Check elapsed time, duration, signal, gain and output during burn-in. |
| `cinder pause` or `cinder resume` | Pause or continue the current session. |
| `cinder ui` or `cinder compact` | Show the same session in the main window or Compact Player. |
| `cinder stop` | End the active burn-in and cancel the rest of its plan. |

**Session history after 1.1.0-beta1**

Run `cinder history` for the menu or `cinder history list` to see recorded
signal time and earphone links, even during playback. When idle, use
`cinder history link` or `cinder history unlink`. Choose a profile or add
its name to the command, for example `cinder history link "Studio"`.

Move with ↑/↓ and press Space to toggle each run. Press `a` to select or
clear all eligible rows. Enter shows the new total. Select the action and
press Enter again to save, or press `q` to cancel. In a numbered prompt,
enter a list such as `1,3,5`. If the app changes the history or profiles
during review, reopen the menu and select the runs again.

**Quick setup**

At `cinder>`, type `quickset` or `cinder quickset`. Move with ↑/↓, select with
Space and confirm with Enter. Use `7:30` for 7 hours and 30 minutes or `7h` for
7 hours. A number alone means minutes. Review the settings, remove your
earphones and lower the Mac and DAC volume. Type `y` to start or `q` to cancel.

If you start a windowless session with `cinder run`, use a second Terminal window
to run `cinder ui` without restarting playback. See the [Terminal guide](Docs/TERMINAL.md)
for standalone runs, gain limits and device selection.

## Build locally

Build the beta from the `dev` branch. Building requires an
Apple Silicon Mac running macOS 27 or later with Xcode 27. This build requirement
is separate from the app's macOS 14 minimum. Initial setup needs internet access.

```bash
bash Setup-Mac.command
bash Check-Xcode.command
bash Build-App.command
```

Open the generated `dist/Cinder (Beta).app`. Local beta builds are signed
and are not Developer ID signed or notarized. See the [build guide](Docs/BUILDING.md)
for detailed requirements and packaging instructions.

## Navigation and notifications

Completion and error notifications are optional in Settings. Cinder requests macOS
notification permission the first time you enable them. Notifications are silent
and cover completion, device changes, failures, and missed schedules. Pauses and
rests do not trigger notifications. History is retained even if permission is denied.

The main areas are Quick Play, Music, Output, and Settings. Output contains device
selection, gain, and Mac information; Quick Play’s Output details button opens that
tab. Scheduling stays in Quick Play. Open Session history from Settings, or the
changelog and help from About Cinder in Settings. Each version’s changes fit on
one screen. In music lists and session history, swipe left or right with two
fingers over the list or use the arrow buttons to turn pages.

While the app is active, `⌘Return` starts, pauses, or resumes; `⌘.` stops playback.
`⌘1`–`⌘4` switch main areas, and `⌘,` opens Settings. The start shortcut is also
disabled during preparation or while waiting for a schedule. Cinder does not
intercept other players' global media keys.

## Updates

Cinder checks GitHub once at launch. Choose **Later** to defer the download.
In **Settings → Updates**, choose **Beta** for previews or **Stable** for official releases.
Intel Macs use **Beta**.

When Cinder 1.1.0 ships for Apple Silicon, [download the release DMG](https://github.com/alienatiz/Cinder/releases).
After playback ends, quit with **⌘Q** and move only the old app to the Trash.
Keep your settings and earphone profiles. Drag **Cinder** from the DMG to Applications.

For signed updates, **Install Now** downloads and verifies the app, replaces it and
reopens Cinder. Finish playback and cancel pending sessions first.

**Download DMG** saves a disk image after checking its size and SHA-256. For a
manual update, choose **Show in Finder**, quit Cinder with **⌘Q** and replace
the app in Applications.

## Contributing and credits

To contribute, follow the [pull request guide](DEVELOPMENT.md).

Cinder is a collaboration between **Byeongcheol Kim and OpenAI**.
See [AUTHORS.md](AUTHORS.md) and the
[music and tool credits](Sources/CinderApp/Resources/preset-music-credits.txt).
