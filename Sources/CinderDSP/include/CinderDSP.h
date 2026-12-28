#ifndef CINDER_DSP_H
#define CINDER_DSP_H
#include <stdint.h>
typedef struct CinderKernel CinderKernel;
typedef struct { uint64_t frames, sound_frames; float peak, rms; int paused, finished; } CinderMetrics;
CinderKernel *cinder_create(double rate, double hours, double gain_db);
/* Pre-gain digital RMS reference. No positive trim is applied. */
#define CINDER_SIGNAL_RMS 0.07
CinderKernel *cinder_create_for_program(double rate, double hours, double gain_db, int step);
/* A short pink noise check, independent of whole-minute burn-in settings. */
CinderKernel *cinder_create_output_check(double rate, double gain_db);
typedef enum {
    CINDER_MONO, CINDER_LEFT, CINDER_RIGHT, CINDER_ALTERNATE, CINDER_STEREO,
    CINDER_INVERTED, CINDER_SWEEP, CINDER_BASS, CINDER_SILENCE
} CinderCheckMode;
CinderKernel *cinder_create_check(double rate, double gain_db, int mode);
/* One to six five-second checks, prepared together at the same capped gain. */
CinderKernel *cinder_create_checks(double rate, double gain_db, const int32_t *modes, uint32_t count);
void cinder_destroy(CinderKernel *kernel);
/* Preparation only: -1 full cycle; 0 pink, 2 band, 3 music, 4 sweep. */
int cinder_program(CinderKernel *kernel, int step);
/* Preparation only. A profile goal can end between minutes or inside a cycle. */
int cinder_end_at(CinderKernel *kernel, double seconds);
/* Seek after loading a preset and setting the endpoint, before attaching a stream. */
int cinder_seek(CinderKernel *kernel, double seconds);
/* Preparation only, before rendering starts. Copies bounded stereo buffers. */
int cinder_music(CinderKernel *kernel, const float *left, const float *right, uint32_t frames);
/* Takes malloc-buffer ownership on success only; preparation thread only. */
int cinder_music_take(CinderKernel *kernel, float *left, float *right, uint32_t frames);
/* Preparation only. Takes malloc-owned mono loop on success; caller owns it on failure. */
int cinder_music_mono_take(CinderKernel *kernel, float *mono, uint32_t frames);
/* The decoder resets this state at each track boundary. */
typedef struct { double low[2], dc[2], trim; } CinderMusicFilter;
int cinder_condition_music(CinderMusicFilter *filter, float *left, float *right, uint32_t count,
                           double rate, uint64_t position, uint64_t length);
void cinder_stream_fail(CinderKernel *kernel);
/* Attach after seeking, before rendering. The kernel owns this single-producer ring. */
int cinder_stream_init(CinderKernel *kernel, uint32_t capacity);
uint64_t cinder_stream_offset(const CinderKernel *kernel);
uint64_t cinder_stream_length(const CinderKernel *kernel);
uint32_t cinder_stream_space(const CinderKernel *kernel);
int cinder_stream_write(CinderKernel *kernel, const float *left, const float *right, uint32_t frames);
int cinder_stream_underrun(const CinderKernel *kernel);
/* Preparation only. Includes the live filter boost during transitions. */
int cinder_gain_limit(CinderKernel *kernel, double gain_db);
void cinder_gain(CinderKernel *kernel, double gain_db);
/* Live control. Choose 100, 1000 or 8000 Hz and 1...6 dB, or (0, 0) for bypass. */
int cinder_boost(CinderKernel *kernel, int center_hz, int db);
void cinder_block_output(CinderKernel *kernel, int blocked);
void cinder_pause(CinderKernel *kernel, int pause);
void cinder_stop(CinderKernel *kernel);
/* Returns the peak of just this block, independent of metering polls. */
float cinder_render(CinderKernel *kernel, float *left, float *right, uint32_t frames);
typedef enum { CINDER_JUMP, CINDER_DELAY, CINDER_ZERO } CinderEventKind;
typedef struct { CinderEventKind kind; double seconds, milliseconds; } CinderRenderEvent;
/* Single producer immediately after render. NAN means sample time unavailable. */
void cinder_observe_render(CinderKernel *kernel, double sample_time, uint64_t uptime_ns, uint32_t frames, float peak);
/* Single consumer on the control thread. */
#define CINDER_EVENT_CAPACITY 32
int cinder_next_event(CinderKernel *kernel, CinderRenderEvent *event);
uint32_t cinder_take_overflow(CinderKernel *kernel);
CinderMetrics cinder_metrics(CinderKernel *kernel);
/* Single non-render consumer. Copy a completed stereo window, then request
   the next one. Returns 0 if the first/next window is not ready yet. */
#define CINDER_SPECTRUM_MAX_FRAMES 32768
int cinder_spectrum_poll(CinderKernel *kernel, float *left, float *right, uint32_t frames);
#ifdef __APPLE__
#include <CoreAudio/CoreAudio.h>
typedef struct CinderDeviceOutput CinderDeviceOutput;
CinderDeviceOutput *cinder_device_create(CinderKernel *kernel, AudioDeviceID device);
void cinder_device_destroy(CinderDeviceOutput *output);
int cinder_device_valid(const CinderDeviceOutput *output);
OSStatus cinder_device_render(AudioDeviceID device, const AudioTimeStamp *now,
                              const AudioBufferList *input, const AudioTimeStamp *inputTime,
                              AudioBufferList *buffers, const AudioTimeStamp *outputTime, void *context);
static inline AudioDeviceIOProc cinder_device_proc(void) { return cinder_device_render; }
#endif
#endif
