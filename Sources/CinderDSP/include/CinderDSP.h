#ifndef CINDER_DSP_H
#define CINDER_DSP_H
#include <stdint.h>
typedef struct CinderKernel CinderKernel;
typedef struct { uint64_t frames, sound_frames; float peak, rms; int paused, finished; } CinderMetrics;
CinderKernel *cinder_create(double rate, double hours, double gain_db);
/* Prepare only the signal loops needed by this program. */
CinderKernel *cinder_create_for_program(double rate, double hours, double gain_db, int step);
/* A short pink noise check, independent of whole-minute burn-in settings. */
CinderKernel *cinder_create_output_check(double rate, double gain_db);
typedef enum {
    CINDER_MONO, CINDER_LEFT, CINDER_RIGHT, CINDER_ALTERNATE, CINDER_STEREO,
    CINDER_INVERTED, CINDER_SWEEP, CINDER_BASS, CINDER_SILENCE
} CinderCheckMode;
CinderKernel *cinder_create_check(double rate, double gain_db, int mode);
void cinder_destroy(CinderKernel *kernel);
/* Preparation only: -1 full cycle; 0 pink, 2 band, 3 music, 4 sweep. */
int cinder_program(CinderKernel *kernel, int step);
/* Preparation only, after loading music. Restore the position before starting. */
int cinder_seek(CinderKernel *kernel, double seconds);
/* Preparation only, before rendering starts. Copies bounded stereo buffers. */
int cinder_music(CinderKernel *kernel, const float *left, const float *right, uint32_t frames);
/* Takes malloc-buffer ownership on success only; preparation thread only. */
int cinder_music_take(CinderKernel *kernel, float *left, float *right, uint32_t frames);
/* Preparation only. Takes malloc-owned mono loop on success; caller owns it on failure. */
int cinder_music_mono_take(CinderKernel *kernel, float *mono, uint32_t frames);
void cinder_gain(CinderKernel *kernel, double gain_db);
/* Live control. Choose 100, 1000 or 8000 Hz and 1...6 dB, or (0, 0) for bypass. */
int cinder_boost(CinderKernel *kernel, int center_hz, int db);
void cinder_pause(CinderKernel *kernel, int pause);
void cinder_stop(CinderKernel *kernel);
void cinder_render(CinderKernel *kernel, float *left, float *right, uint32_t frames);
CinderMetrics cinder_metrics(CinderKernel *kernel);
/* Single non-render consumer. Copy a completed stereo window, then request
   the next one. Returns 0 if the first/next window is not ready yet. */
#define CINDER_SPECTRUM_MAX_FRAMES 16384
int cinder_spectrum_poll(CinderKernel *kernel, float *left, float *right, uint32_t frames);
#endif
