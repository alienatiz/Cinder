# Cinder in Terminal

**CLI Preview** covers every command listed here. The 1.1.0 beta includes
the CLI by default. Type `help` at the prompt to see which commands your
edition supports. Use `help run` or `iem add --help` for one command. In a
shell, use `cinder help run` or `cinder iem add --help`. A trailing `-h` or
`--help` displays usage without starting playback or changing settings.
Commands and output may change before official support.

The 1.0.0-dev downloads predate the CLI. The [build guide](BUILDING.md#terminal-only-build) describes two
local installation options for Apple Silicon.

- **App with CLI** opens the main window by default. It includes the
  window controls and optional command registration described below.
- **CLI only** opens the prompt with `cinder` or `cinder cli`. The standalone
  executable and resources live in `/usr/local/libexec/cinder`. Open a new
  login shell after installation. Run `command -v cinder` to check which
  copy your shell selects. The installer leaves `~/.local/bin/cinder` alone.
  You can use `/usr/local/libexec/cinder/cinder` directly. This edition has
  no windows or app installer. `update` checks app releases only. Use a
  new CLI package to upgrade after your session ends.

Both editions share local settings and history. You can manage earphone
profiles in either edition. Only one process can own playback.

## Open the prompt without registration

Choose **Settings → Terminal → Open in Terminal**. If **Copy CLI Command**
is available, paste the copied command into an existing Terminal window
to start the prompt from this copy of Cinder. Neither option changes PATH.

To use the installed beta directly, run the following in Terminal. If Finder
shows a different name, substitute the actual app path. For a local build,
use `$PWD/dist` in place of `/Applications`.

```sh
cinder="/Applications/Cinder (Beta).app/Contents/MacOS/Cinder"
"$cinder" --version
"$cinder" devices
```

## Register the command for your account

Keep the app at its usual location. In **Settings → Terminal**, choose
**Register Command**. This creates `~/.local/bin/cinder` for your account.
Cinder leaves shell startup files alone. Check the launcher with
`~/.local/bin/cinder --version`. If that works but `cinder --version` gives
`command not found`, run this line in the same Terminal window. To keep it
for new zsh windows, add the line to `~/.zshrc`.

```sh
export PATH="$PATH:$HOME/.local/bin"
```

Check `command -v cinder` and `cinder --version`. You can now use `cinder` in place of `"$cinder"` below.
Use `cinder` to open the main window or `cinder cli` for the prompt.
The first GUI launch from the shell occupies that terminal until you quit
the app. Use another window for commands or open a prompt from Settings.

If Settings reports that the command lacks execute permission, choose
**Remove Command**, then **Register Command** to recreate the launcher.

Choose **Remove Command** before moving the app. Register again from the new
location. If a different file already occupies that path, Cinder leaves it
untouched. You can still use **Open in Terminal**.

## Interactive prompt

Launching Cinder normally opens its window. In the packaged app, choose
**Settings → Terminal → Open in Terminal** to control the current session.
This works without registering a command. To open the same prompt manually, type
`"$cinder" cli`. At `cinder>`, both `quickset` and `cinder quickset` work.
You can paste commands from the examples with the `cinder` prefix.

```text
help
status
ui output
compact
exit
```

Use `exit` or Control-D to leave the prompt. This leaves an existing app
session alone. Quote device names with spaces, as in `start --device "USB DAC"`.
The prompt accepts Cinder commands only. A standalone `run` occupies the
foreground, so use a second Terminal window for controls. If you attach a
window to that run, ending playback also ends its foreground process.

## Open a window

Run the executable without arguments or use the following commands. If the app
is open, the command goes to its existing windows. Opening a tab does not start
playback or change the selected output. On `dev`, `compact` replaces the main
window and `ui` switches back. Both commands keep the current session running.

| Command | Result |
|---|---|
| `"$cinder" ui` | Show the main window |
| `"$cinder" ui quick` | Open Quick Play |
| `"$cinder" ui music` | Open the music player |
| `"$cinder" ui output` | Compare Cinder and macOS outputs |
| `"$cinder" ui settings` | Open Settings |
| `"$cinder" ui theme` | Open the theme editor |
| `"$cinder" compact` | Show the Compact Player |
| `"$cinder" hide` | Hide the running app and keep playback active |

## Control a running session

Open Cinder or run a standalone session as described below. In another
Terminal window, set `cinder` to the same path and run one command at a time.

| Command | Result |
|---|---|
| `"$cinder" status` | Show the burn-in state, elapsed and total time, signal, gain and output |
| `"$cinder" start --device "USB DAC"` | Start the plan already configured in the app. The name must match the selected output and the app gain must be −30 dB or lower |
| `"$cinder" pause` | Pause a playing session |
| `"$cinder" resume` | Resume a paused session |
| `"$cinder" stop` | End the active burn-in, including during a rest between split sessions, and cancel the remaining sessions |

A reply such as `preparing` or `pausing` means the transition is still in
progress. Check `status` again to see the result. Invalid commands and unavailable
sessions return a nonzero exit status. These commands do not open the app,
change outputs, stop the music player or cancel a scheduled plan that has yet to start.

Controls are local to your Mac login. Other processes running as your user can
send these commands while Cinder is open. There is no network listener or
persistent background service.

## Choose Cinder’s output

Run `cinder set-dac` to see the connected outputs. Move the cursor (`›`) with
**↑/↓**. Press **Space** to mark an output (`●`), then **Enter** to save it.
You can move and press **Space** again to change your selection. The saved
output starts marked. Press **q** or **Esc** to cancel without saving. If two
outputs have the same display name, `cinder devices` shows their device IDs
in a third column. Match the ID to the `#` number in the `set-dac` menu.
Use the menu to select one of these outputs. A name alone is ambiguous.

You can also enter a number and press Return. Small terminals and redirected
input use the numbered prompt. The same controls work in `set-iem`, profile
menus and `quickset`. To skip the menu, use an exact, unique name from
`cinder devices`, as in `cinder set-dac "USB DAC"`.

The choice applies to Cinder and is saved even when the app is closed.
It leaves the macOS default output and DAC sample rate unchanged. Wait for
playback, output checks and scheduled sessions to finish before changing
the output. If the selection changes in another window while the menu is
open, run `cinder set-dac` again. Selecting a device never starts playback.

After a USB disconnect, reconnect the DAC and select it again in Cinder
or with `cinder set-dac`. Run `cinder quickset` to review a new plan.
If the installed beta still shows the disconnect warning, dismiss it in
the main window first. The interrupted run stays in history.

If Cinder cannot read `swift-ui-v1.json`, it leaves the file unchanged.
Quit Cinder when idle. In Finder, open `~/Library/Application Support/Swinder/`
and move that file to a safe location. Restore a known good copy or reopen
Cinder to choose your output and display settings again.

## Manage earphone profiles

Wait until Cinder is idle. These commands also work in the CLI-only edition.

Run `cinder iem`. Use **↑/↓** to move to **Add profile** or an existing
profile, **Space** to select it and **Enter** to confirm.
Choose **Use profile**, **Edit profile**, **Gain preset**
or **Delete profile**. Browsing keeps the current selection. Each command
returns after one action. Press **q** or **Esc** in a menu to cancel.
With redirected input or output, `cinder iem` prints the list only.

- `cinder iem add` asks for a name, a target in minutes or H:MM and an optional
  maximum app gain from −60 to 0 dB. You can pass the name directly, as in
  `cinder iem add "My IEM"`. Press Return twice to use 40 hours and no profile
  limit. The new profile captures the current setup and becomes the default for
  `quickset` and `run`. The target tracks progress across sessions. If the active
  profile changes while you enter the details, Cinder keeps that selection and
  cancels the new profile. Check `cinder iem list` before retrying.
- `cinder iem list` shows the accumulated signal time, target and any gain limit.
  An asterisk marks the selected profile. Enter `q` at a prompt to cancel.
- `cinder iem edit [NAME]` lets you rename a profile, adjust the target or
  change the gain limit. Omit the name to pick from a list. Return keeps a
  field unchanged. Type `none` to clear the limit. Editing preserves the
  selection, signal time, saved setup, check result and preset link.
- `cinder iem delete [NAME]` shows the profile and total before asking for
  confirmation. Only `y` or `yes` removes it. Session records and gain presets
  stay on this Mac. Deleting the selected profile clears the selection.

### Gain presets

Use `cinder iem gain [NAME]` to choose a profile and link a saved preset.
The list shows each preset’s gain and original output. **Unlink preset**
removes the link and keeps the preset. Linking leaves the selected earphones
and app gain unchanged. Use `cinder set-iem` to review and apply the gain.

To create a preset without installing the app, choose a connected output with
`cinder set-dac`, then use **Create and link a new preset** in `cinder iem gain`.
Return accepts the suggested name and the current app gain capped at −30 dB or
the profile limit, whichever is lower. Enter a lower value down to −60 dB if
needed. A new preset keeps the previous one available to other profiles.

## Choose an earphone profile

Run `cinder set-iem "My IEM"` or use `cinder set-iem` to pick a saved
profile from the list. The selection is saved immediately. It keeps the
current output and plan, and the profile’s gain limit takes effect.
If someone switches earphones or edits the listed profile while the menu
is open, reopen the menu to review the current selection and gain limit.

If the profile has a linked gain preset and the output is connected, review
the proposed change. Cinder identifies presets saved for another output.
Only `y` or `yes` applies and saves the displayed burn-in gain. Press Return
to keep the profile without applying the preset. The gain applied through
Terminal is capped at −30 dB or the profile limit, whichever is lower.
The reset value and the preset itself stay unchanged.

## Check for updates

`cinder update --check` shows the installed version and checks the channel
selected in **Settings → Updates**. Beta checks only published betas. Choose
Stable to check for the official release, even if you installed a beta with
the same base version. Checking during playback leaves the session running
and does not open a window or download an installer.

Use `cinder update` to review the version and GitHub release page. Press
Return to defer. If automatic installation is available, enter `y` or
`yes` to install and reopen Cinder. The app opens if needed and checks the
release again. Playback, output checks, pending schedules and downloads
block installation. If the channel or release changes, run the command again.

A message that the update started means Cinder has handed it to Sparkle.
Follow progress or cancel in the app. Widget builds and releases without
an automatic update package show the GitHub page for manual installation.

## Quick setup

Enter `cinder quickset` in your shell or `quickset` at the Cinder prompt.
Use **↑/↓** to move, **Space** to select and **Enter** to confirm each list.

When the app is idle, Return accepts its current output and gain, including
unsaved changes. With the app closed, the prompt uses saved settings. The
suggested gain never exceeds −30 dB. You can override either value for this
session. The selected earphone profile and its gain limit apply to
both `quickset` and `run`. Selecting a profile never reapplies a declined
preset. Choose a signal. For Music or Full cycle, choose a
built-in track, a library track or a local file path. The menu shows filenames
first. If two names match, check the folders in brackets before confirming.
Narrow menus shorten the shared part of long names. If the rows still look
identical, Cinder shows the full numbered list instead.

Enter hours and minutes as `7:30` for seven hours and thirty minutes.
For whole hours, use `7h`. A number alone means minutes, so `600` means ten
hours. Full cycle requires at least one hour. Other signals start at one
minute. All plans allow up to 1,000 hours.

Review the output, gain, signal, track and duration. Only `y` or `yes` starts
playback. Enter `q` at any step to cancel. If the output, gain or earphone
profile changes in the app or another terminal while the prompt is open,
run `quickset` again to review the new settings before playback.

If the app is idle, it runs the confirmed plan and restores the previous
plan and playlist when playback ends. The restored plan starts at zero.
If the previous output disconnects during the run, select it again before
starting the next session, even if it has reconnected.
The completed or interrupted run keeps its own time in the session summary
and history. A busy app refuses the request.
If Cinder is closed, the session runs in the foreground. Use `cinder ui`
in another Terminal window to show its controls.

## Run a session without a window

Wait for any existing session to finish and quit Cinder before starting a
standalone run. Remove earphones and lower the volume on the Mac and DAC.
`cinder run --minutes 15` starts immediately on the connected output saved
by `set-dac`. It identifies the device by its unique ID, even if another DAC
has the same name. Without a connected saved device, Terminal asks you to
pick one from the list or cancel with `q`. With redirected input, `run`
requires a connected saved device or `--device NAME`. This also applies
inside `cinder cli` so the next command stays available to the prompt.
Cinder checks the duration, signal and gain before asking for an output.
If another terminal changes the saved output before playback starts, `run`
stops before applying the old choice. Review the new output and retry.

For a single run on a different device, pass its exact, unique name from
`cinder devices`.

```sh
"$cinder" run --device "USB DAC" --minutes 15 --signal pink --gain -45
```

The session runs in the foreground. Press Control-C to stop. From a second
Terminal window, run `"$cinder" ui` or `"$cinder" compact` to control that same
session. Once `ui` or `compact` succeeds, closing the original terminal
keeps playback running, even while the window opens. Without a window
request, closing the controlling terminal stops the foreground run.

You can pause, resume or stop from either window or another shell. Hiding
the app or closing its windows keeps playback running. When the run ends,
its windows close and the original command returns.

Only one process can own the session history. A second run, an ambiguous
explicit output name or a disconnected target causes an error.
If two outputs report the same unique ID, Cinder refuses to use either one,
even if their names differ.

- Choose 1 to 60,000 minutes. A nine-hour session takes `--minutes 540`.
- Use `pink` (default), `band`, `sweep`, `music` or `fullCycle`. A full cycle
  needs at least 60 minutes. Music uses the built-in preset selected in Cinder.
- Omit `--gain` to use the lower of the saved gain and −30 dB. An explicit
  value must be between −60 and −30 dB. The active earphone limit still applies.
- The app and Terminal share session history and the selected earphone profile.
  A standalone run leaves the app's saved output, duration and gain unchanged.

For separate listening and burn-in, choose speakers in macOS Sound settings
and a USB DAC for Cinder. They must appear as separate outputs. Cinder does
not change the system default or the DAC sample rate.

For native-rate burn-in on a USB DAC with a single stereo Float32 output
stream and no inputs, Cinder sends audio directly to that device. If it
disconnects, reconnect it, select the output again and restart the session.
Reconnecting alone does not resume playback. Other formats, devices with
inputs and sessions using rate conversion use the audio engine. Stop
playback before unplugging those devices.
