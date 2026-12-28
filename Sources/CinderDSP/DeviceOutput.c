#include "CinderDSP.h"
#ifdef __APPLE__
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { chunk = 1024 };

struct CinderDeviceOutput {
    CinderKernel *kernel;
    AudioDeviceID device;
    _Atomic int invalid;
    float left[chunk], right[chunk];
};

CinderDeviceOutput *cinder_device_create(CinderKernel *kernel, AudioDeviceID device) {
    if (!kernel || device == kAudioObjectUnknown) return NULL;
    CinderDeviceOutput *output = calloc(1, sizeof(*output));
    if (output) {
        output->kernel = kernel;
        output->device = device;
        atomic_init(&output->invalid, 0);
    }
    return output;
}

void cinder_device_destroy(CinderDeviceOutput *output) { free(output); }
int cinder_device_valid(const CinderDeviceOutput *output) { return !atomic_load(&output->invalid); }

// HAL supplies one interleaved stereo Float32 stream. Never follow a replacement device.
OSStatus cinder_device_render(AudioDeviceID device, const AudioTimeStamp *now,
                              const AudioBufferList *input, const AudioTimeStamp *inputTime,
                              AudioBufferList *buffers, const AudioTimeStamp *outputTime, void *context) {
    (void)now; (void)input; (void)inputTime;
    CinderDeviceOutput *output = context;
    const uint32_t stride = 2 * sizeof(float);
    AudioBuffer *buffer = buffers->mBuffers;
    if (device != output->device || !cinder_device_valid(output) || buffers->mNumberBuffers != 1 ||
        buffer->mNumberChannels != 2 || !buffer->mData || buffer->mDataByteSize % stride != 0) {
        atomic_store(&output->invalid, 1);
        for (uint32_t i = 0; i < buffers->mNumberBuffers; i++) {
            AudioBuffer *b = &buffers->mBuffers[i];
            if (b->mData) memset(b->mData, 0, b->mDataByteSize);
        }
        return noErr;
    }

    const uint64_t ns = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    const uint32_t frames = buffer->mDataByteSize / stride;
    float *samples = buffer->mData;
    float peak = 0;
    for (uint32_t offset = 0; offset < frames;) {
        uint32_t n = frames - offset < chunk ? frames - offset : chunk;
        float level = cinder_render(output->kernel, output->left, output->right, n);
        if (level > peak) peak = level;
        for (uint32_t i = 0; i < n; i++) {
            *samples++ = output->left[i];
            *samples++ = output->right[i];
        }
        offset += n;
    }
    double sample = outputTime->mFlags & kAudioTimeStampSampleTimeValid ? outputTime->mSampleTime : NAN;
    cinder_observe_render(output->kernel, sample, ns, frames, peak);
    return noErr;
}
#endif
