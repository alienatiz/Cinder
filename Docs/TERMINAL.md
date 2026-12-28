# Cinder in Terminal

These commands are in the 1.1.0 development source. The 1.0.0-dev downloads
predate them. Build the app using the [build guide](BUILDING.md). Run these
commands from the project directory, or replace the path with the location of
your build.

```sh
cinder="$PWD/dist/Cinder (Dev).app/Contents/MacOS/Cinder"
"$cinder" --version
"$cinder" devices
```

## Run a session without a window

Wait for any existing session to finish and quit Cinder before starting a
standalone run. Remove earphones and lower the volume on the Mac and DAC.
Replace the example name with the exact output name printed by `devices`.

```sh
"$cinder" run --device "USB DAC" --minutes 15 --signal pink --gain -45
```

The session runs in the foreground. Keep Terminal open and press Control-C to
stop. Only one process can own the session history. A second run, an ambiguous
output name or a missing device causes an error. No default output is selected.

- Choose 1 to 60,000 minutes. A nine-hour session takes `--minutes 540`.
- Use `pink` (default), `band`, `sweep`, `music` or `fullCycle`. A full cycle
  needs at least 60 minutes. Music uses the built-in preset selected in Cinder.
- Omit `--gain` to use the lower of the saved gain and −30 dB. An explicit
  value must be between −60 and −30 dB. The active earphone limit still applies.
- The app and Terminal share session history and the selected earphone profile.
  A standalone run leaves the app's saved output, duration and gain unchanged.

For separate listening and burn-in, choose speakers in macOS Sound settings
and a USB DAC for Cinder. They must appear as separate outputs. Cinder does
not change the system default or the DAC sample rate. A device disconnection
or audio engine reconfiguration can end playback.
