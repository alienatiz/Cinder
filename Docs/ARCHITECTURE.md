# Cinder architecture

The root `Package.swift` defines modules and resources. Sources, resources, and
test fixtures are resolved through paths relative to the repository.

| Module | Responsibility |
|---|---|
| CinderApp | SwiftUI views, AppModel, scheduling and task lifetimes, user actions |
| CinderCore | Session, preset, theme, genre, duration, gain, and schedule rules |
| CinderAudio | AVAudioEngine, loading/converting external music and built-in presets, PCM ownership transfer |
| CinderDSP | C11 render callback, fixed buffers, gain, fades, and meter aggregation |
| CinderPlatform | Core Audio device discovery/observation, model information, sleep prevention, main-run-loop timer |
| CinderStorage | JSON/YAML settings, presets, themes, and resource discovery |

The renderer owns the PCM for a bundled preset. For a local burn-in playlist,
one cancellable worker decodes and resamples a quarter second at a time. It fills
a [two-second stereo buffer](adr/0001-stream-burn-in-music.md) before playback
and replenishes it as the renderer consumes frames. Each track keeps its filter
history across blocks. A linked trim can reduce both channels during a track.
The callback never reads files, allocates memory or waits for the worker.
If decoding fails or the buffer runs dry, Cinder records a failed session and
stops counting time. Stopping cancels the worker, which retains the kernel until
its last write.

Music advances only during the music stage and its 50 ms transition into the
sweep. Seeking reconstructs that position from the session clock, then wraps
it by the playlist length. Each new session starts at the first track.

Each session starts with band boost off. The control thread publishes a single
atomic request for the band and gain. The renderer mixes a stereo band-pass
signal into the original audio, ramping the mix over 20 ms. Switching bands
fades the old mix to zero before changing filters. The original signal continues.
Boosted peaks above 0.98 are rounded toward full scale after app gain and
fades, before metering. Bypass skips the filter and peak processing. Cycle
rests clear the mix so the next signal starts with fresh filter state.

The deployment target is macOS 14 on arm64. `AudioEngineCompatibility` isolates
setup-time device selection and node connections: macOS 27 uses scoped AudioUnit
access and throwing connections; earlier target systems use the existing
AudioUnit property and graph connection APIs. Offline engine tests share this
connection helper. Older-OS execution still requires separate runtime validation;
the render callback and DSP are common to all target versions.

Playback plans separate persistable `PlaybackPlan` from in-memory `PlaybackPlanRun`.
Split sessions total 2,400 minutes; rests are measured from each actual completion.
AppModel starts the engine for each session and uses the existing schedule timer
between sessions. Active runs and timers are not persisted or automatically restored
after quitting. Existing `hours` values remain custom durations, and presets without
the optional plan fields remain readable.

The main window and `MenuBarExtra` share one app-lifetime AppModel. Closing the
window does not end playback, schedules, or device observation. AppDelegate handles
activation and actual termination; `AppModel.shutdown()` cleans up playback,
schedules, sleep prevention, and pending saves. Playback state refreshes once a
second when the main window is closed or the app is inactive. The menu countdown
is display-only; the existing timer starts the next session. No ActivityKit or
separate background service is required.

Quick Play Lite creates neither a separate playback engine nor a settings copy.
`AppModel.selectOutput()` checks locking and device availability, then updates the
sample rate and stored choice. Both views share start eligibility and duration/plan
methods. Custom-time editing blocks Start and ends on apply, cancel, popup close,
or an external settings change. CinderAppTests use temporary settings and virtual
devices to check windowless actions without starting audio.

The menu item uses standard `MenuBarExtra` placement. The app does not assign
position or priority, overwrite stored icon order, or demand a slot beside Control
Center. macOS manages the order chosen by the user.

Tests/CinderCoreTests cover core rules, storage, scheduling, noise, and music
loading. Fixture paths are relative to test sources. SwiftPM bundles JSON, images,
and FLAC from Sources/CinderApp/Resources. App generation checks bundle layout and
preset hashes.

Normal development needs the project and Xcode. Python tools validate sources,
create archives, or optionally regenerate music offline. Using the supplied FLAC
files does not require Python, FluidSynth, or a SoundFont at runtime.

See [compatibility and limits](../ROADMAP.md#compatibility-and-limits)
for device coverage and remaining playback tests.

## Main navigation

The main areas are Quick Play, Music, Output, and Settings. Output reuses the
shared device and gain controls, live meters, and gain presets. Device details
are a read-only Core Audio snapshot refreshed on selection, device-list refresh,
opening Output or a nominal sample rate notification. No device reads run in the render callback. Unsupported metadata
remains unknown. Physical channel counts and supported rate ranges describe the
driver, while Cinder renders stereo at 32–384 kHz. PlaybackRate chooses the
source clock independently of the device. For outputs over 384 and up to 768 kHz,
or by request above 192 kHz, the source runs at half the device rate. The main
mixer converts to the current output clock. The device rate is never written.
A one-run rate selection is tied to the selected output and clock. It overrides the mode in memory for one plan or check, including split rests. A clock change invalidates the choice. The engine rechecks the output before starting.
Device details keep advertised rates, bundled model tests and local playback observations separate. The local log keeps the latest completed run per device UID and actual rate pair, up to 100 entries. It requires a nonzero peak and at least five seconds of new signal stages. Cancelled and failed runs are excluded. The log contains no track paths or profile names.
The Music tab opens the player. Advanced shows burn-in configuration. The player keeps its queue and position across tabs and window closures, releases them on app termination and takes exclusive control only while playing, paused or advancing to the next track. Shared controls follow the active transport. Burn-in, checks and scheduling remain available while browsing tracks. AVAudioPlayerNode streams the file at its own rate through the selected output mixer. It uses independent gain and never feeds SessionRecorder. The comparison uses the physical format of a single output stream, excluding sample padding and codec overhead. Changes to a queue or seek position invalidate stale callbacks.
Mac/DAC reference profiles
are presented separately and are not detected hardware capabilities. Quick Play's Output
details action and ⌘3 open the same tab. Session history lives inside Settings;
its storage, capture, search, and export are unchanged. History pages show three
records to fit the settings area without adding a main-view scroll container.

## Session history storage

`SessionRecorder` accumulates played frames and preparation, pause, and inter-session
wait times in the control flow. `SessionHistoryStore` atomically saves the latest
500 records to `swift-history-v1.json`, separately from playback/UI settings, and
rejects invalid records before saving. A FIFO background queue writes about every
5 seconds and on state transitions, and drains at actual app termination.
Encoding and file I/O never enter the render callback.

On the next launch, an unfinished record can be marked `interrupted` at its
last saved timestamp. Loading history never starts playback or restores a
schedule. Records omit music file paths and output device UIDs.

Each 60-minute Full cycle includes two five-minute rests. A continuous
40-hour plan therefore schedules 33 hours 20 minutes of signal and 6 hours
40 minutes of rest. Signal time includes silence within music files.

Diagnostics record sample timeline jumps. They also flag render callbacks
that arrive at least 50 ms late.
For pink-like and band-limited noise, 50 ms of consecutive zero samples
also trigger an event. History keeps counts and the latest eight events
per plan without recording audio. Compare events with listener marks.
Buffering can mask late callbacks, and downstream gaps can escape detection.

## System notifications

`CinderPlatform.SessionNotifications` uses UserNotifications from the macOS SDK.
Without installing an external SDK, it checks authorization, requests permission
when the user enables notifications, and sends silent banners. Initialization
alone never requests permission; CLI/XCTest hosts do not access the system service.
`SessionNotifying` isolates app tests from real permission dialogs and delivery.
Preferences are stored separately and default to disabled.

After a record becomes final, the app notifies only for completion, device change,
failure, or missed schedule. Permission is requested when enabled in Settings;
delivery only checks the current authorization. Denial or delivery failure does
not change history or playback state. Notifications are off by default and silent.
