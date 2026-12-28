# Stream local tracks through the burn-in renderer

At 384 kHz a minute of stereo Float32 audio takes about 184 MB, so caching a
whole playlist forced a duration limit and a lower render rate. A worker now
feeds a two-second buffer while the burn-in renderer keeps one clock for
music, fades, noise and rests. The files must stay readable throughout the
session, and a stalled read can interrupt playback.
