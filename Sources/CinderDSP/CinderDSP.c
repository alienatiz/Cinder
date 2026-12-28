#include "CinderDSP.h"
#include <stdlib.h>
#include <math.h>
#include <stdatomic.h>
#include <string.h>

static const int centers[] = {100, 1000, 8000};
enum { band_count = sizeof(centers) / sizeof(*centers), max_boost = 6 };

typedef struct { double b0, a1, a2; } BandPass;
typedef struct { double z1, z2; } Delay;
typedef struct {
    BandPass filters[band_count];
    double weights[max_boost + 1];
    _Atomic int request;
    // Only the render thread changes the active filter and its history.
    int active, ramp_frames, remaining;
    double mix, target, increment;
    Delay left, right;
} Boost;

// A single bounded mailbox. A slow or hidden reader never stalls playback.
typedef struct {
    _Atomic int filling;
    uint32_t count, length;
    float left[CINDER_SPECTRUM_MAX_FRAMES], right[CINDER_SPECTRUM_MAX_FRAMES];
} SpectrumWindow;

typedef struct {
    CinderRenderEvent events[CINDER_EVENT_CAPACITY];
    _Atomic uint32_t read, write, overflow;
    uint64_t last_ns, silent_frames;
    double expected_sample;
    uint32_t last_count;
} RenderMonitor;

typedef struct {
    uint64_t seed;
    double b0, b1, b2, low, dc, lp, hp, scale;
    int pink;
} Noise;

typedef struct {
    uint64_t index, half;
    double phase, increment, ratio, base;
} Sweep;

struct CinderKernel {
    RenderMonitor monitor;
    SpectrumWindow spectrum;
    Boost boost;
    double rate, gain, smoothing, gain_limit;
    uint64_t frame, sound, total, lengths[6], cycle;
    Noise pink, band;
    Sweep sweep;
    float *music_left, *music_right;
    uint32_t music_count;
    uint32_t capacity, read_index;
    uint64_t cursor, available;
    int starved;
    _Atomic uint64_t consumed, produced;
    _Atomic int underrun;
    float *music_mono;
    uint32_t mono_count;
    int program, output_check;
    int32_t checks[6];
    uint64_t check_frames;
    Noise check_start;
    double check_phase, check_increment, check_ratio[2];
    _Atomic float target, peak, rms;
    double window_energy;
    uint64_t window_samples, window_size;
    _Atomic uint64_t published_frames, published_sound;
    _Atomic int requested, paused, finished, output_blocked;
};
static const double pi = 3.14159265358979323846;

static void prepare_boost(Boost *b, double rate) {
    atomic_init(&b->request, 0);
    b->ramp_frames = (int)round(rate * .02);
    for (int i = 0; i < band_count; i++) {
        // Unity peak band-pass, Q = 1. Add only the requested gain above unity.
        const double w = 2 * pi * centers[i] / rate;
        const double alpha = sin(w) * .5;
        b->filters[i] = (BandPass){alpha / (1 + alpha), -2 * cos(w) / (1 + alpha),
                                   (1 - alpha) / (1 + alpha)};
    }
    for (int db = 1; db <= max_boost; db++) b->weights[db] = pow(10, db / 20.) - 1;
}

int cinder_boost(CinderKernel *k, int center_hz, int db) {
    if (!k) return 0;
    if (center_hz == 0 && db == 0) {
        atomic_store(&k->boost.request, 0);
        return 1;
    }
    if (db < 1 || db > max_boost) return 0;
    for (int i = 0; i < band_count; i++) {
        if (centers[i] == center_hz) {
            // One atomic update keeps the band and gain together.
            atomic_store(&k->boost.request, i * max_boost + db);
            return 1;
        }
    }
    return 0;
}

static inline double band_sample(BandPass f, Delay *d, double x) {
    const double input = f.b0 * x;
    const double y = input + d->z1;
    d->z1 = d->z2 - f.a1 * y;
    d->z2 = -input - f.a2 * y;
    return y;
}

static inline void apply_boost(Boost *b, int band, double weight, float *left, float *right) {
    // Leave the dry path running. Change filters only when the old mix reaches zero.
    if (b->mix == 0) {
        b->active = band;
        b->left = b->right = (Delay){0};
    }
    const double target = band == b->active ? weight : 0;
    if (target != b->target) {
        b->target = target;
        b->remaining = b->ramp_frames;
        b->increment = (target - b->mix) / b->remaining;
    }
    if (b->remaining) b->mix = --b->remaining ? b->mix + b->increment : target;
    const BandPass filter = b->filters[b->active];
    *left += (float)(b->mix * band_sample(filter, &b->left, *left));
    *right += (float)(b->mix * band_sample(filter, &b->right, *right));
}

// Leave normal levels untouched and round exceptional boosted peaks below full scale.
static inline float limit_peak(float x) {
    const float excess = fabsf(x) - .98f;
    return excess <= 0 ? x : copysignf(.98f + .02f * excess / (.02f + excess), x);
}

// SplitMix64 keeps the stream longer than a maximum-length 384 kHz session.
// Only the audio thread advances this state after preparation.
static inline double white_sample(Noise *n) {
    uint64_t z = (n->seed += UINT64_C(0x9e3779b97f4a7c15));
    z = (z ^ (z >> 30)) * UINT64_C(0xbf58476d1ce4e5b9);
    z = (z ^ (z >> 27)) * UINT64_C(0x94d049bb133111eb);
    return (double)((z ^ (z >> 31)) >> 11) * 0x1p-52 - 1.;
}

static inline double filter_noise(Noise *n, double white) {
    double value = white;
    if (n->pink) {
        n->b0 = .997 * n->b0 + .03 * white;
        n->b1 = .985 * n->b1 + .08 * white;
        n->b2 = .9 * n->b2 + .2 * white;
        value = n->b0 + n->b1 + n->b2 + .15 * white;
    }
    n->low += n->lp * (value - n->low);
    n->dc += n->hp * (n->low - n->dc);
    return n->low - n->dc;
}

static inline float next_noise(Noise *n) {
    double value = filter_noise(n, white_sample(n));
    return (float)fmax(-.5, fmin(.5, value * n->scale));
}

static Noise prepare_noise(double rate, int pink) {
    Noise source = { .seed = pink ? 3103 : 3104, .pink = pink,
        .lp = 1 - exp(-2*pi*(pink ? 14000 : 12000)/rate),
        .hp = 1 - exp(-2*pi*(pink ? 60 : 80)/rate),
        .scale = pink ? .14 : .30 };
    // The uniform input variance is 1/3. Integrate the filter impulse response
    // once in preparation, well beyond its slowest pole, without storing PCM.
    Noise probe = source;
    double energy = 0;
    for (int i = 0; i < 8192; i++) {
        double sample = filter_noise(&probe, i == 0 ? 1 : 0);
        energy += sample * sample;
    }
    // At high rates the same low-pass cutoff passes less white-noise energy.
    // Normalize the generator itself while preserving the legacy trims.
    const double normalized = CINDER_SIGNAL_RMS * sqrt(3 / energy);
    source.scale = rate > 192000 ? normalized : fmin(source.scale, normalized);
    return source;
}

static void prepare_sweep(CinderKernel *k, uint64_t frame) {
    Sweep *s = &k->sweep;
    s->half = (uint64_t)llround(15 * k->rate);
    s->index = frame % (2 * s->half);
    s->ratio = exp(log(100.) / s->half);
    uint64_t offset = s->index < s->half ? s->index : 2 * s->half - s->index;
    s->base = 2 * pi * 100 / k->rate;
    s->increment = s->base * pow(s->ratio, (double)offset);
}

static inline float next_sweep(Sweep *s) {
    s->phase += s->increment;
    if (s->phase >= 2 * pi) s->phase -= 2 * pi;
    s->increment *= s->index < s->half ? s->ratio : 1 / s->ratio;
    if (++s->index == 2 * s->half) {
        s->index = 0;
        s->increment = s->base;
    }
    return (float)(CINDER_SIGNAL_RMS * 1.4142135623730951 * sin(s->phase));
}
CinderKernel *cinder_create(double rate,double hours,double db) {
    return cinder_create_for_program(rate,hours,db,-1);
}
CinderKernel *cinder_create_output_check(double rate, double db) {
    return cinder_create_check(rate, db, CINDER_MONO);
}
CinderKernel *cinder_create_check(double rate, double db, int mode) {
    int32_t check = mode;
    return cinder_create_checks(rate, db, &check, 1);
}

CinderKernel *cinder_create_checks(double rate, double db, const int32_t *modes, uint32_t count) {
    if (!modes || count == 0 || count > 6 || !isfinite(db) || db > -30) return NULL;
    for (uint32_t i = 0; i < count; i++)
        if (modes[i] < CINDER_MONO || modes[i] > CINDER_SILENCE) return NULL;
    CinderKernel *k = cinder_create_for_program(rate, 1.0 / 60, db, 3);
    if (!k) return NULL;
    memcpy(k->checks, modes, count * sizeof(*modes));
    k->output_check = 1;
    k->check_frames = (uint64_t)llround(5 * rate);
    k->total = count * k->check_frames;
    k->check_start = k->pink;
    k->check_ratio[0] = pow(100., 1. / k->check_frames);
    k->check_ratio[1] = pow(3., 1. / k->check_frames);
    k->gain = atomic_load(&k->target);
    return k;
}

// Drive each five-second check from the same frame clock. No engine restart
// between steps, and no PCM storage proportional to the number of checks.
static inline void check_sample(CinderKernel *k, float *left, float *right) {
    const uint64_t count = k->check_frames;
    const int mode = k->checks[k->frame / count];
    uint64_t position = k->frame % count;
    if (mode == CINDER_SILENCE) return;
    const int alternate = mode == CINDER_ALTERNATE;
    const uint64_t length = alternate ? count / 2 : count;
    const int second = alternate && position >= length;
    if (second) position -= length;
    if (position >= length) return;
    if (!position) {
        k->pink = k->check_start;
        k->check_phase = 0;
        k->check_increment = 2 * pi * (mode == CINDER_BASS ? 50 : 100) / k->rate;
    }
    const double fade = k->rate * (alternate ? .12 : .75);
    const double edge = fmin(1., fmin(position, length - 1 - position) / fade);
    if (mode == CINDER_SWEEP || mode == CINDER_BASS) {
        k->check_phase += k->check_increment;
        if (k->check_phase >= 2 * pi) k->check_phase -= 2 * pi;
        k->check_increment *= k->check_ratio[mode == CINDER_BASS];
        *left = *right = (float)(.16 * sin(k->check_phase) * edge);
        return;
    }
    const float sample = (float)(next_noise(&k->pink) * edge);
    if (mode != CINDER_RIGHT && !second) *left = sample;
    if (mode == CINDER_STEREO) *right = (float)(next_noise(&k->pink) * edge);
    else if (mode == CINDER_INVERTED) *right = -sample;
    else if (mode != CINDER_LEFT && (!alternate || second)) *right = sample;
}
CinderKernel *cinder_create_for_program(double rate,double hours,double db,int step) {
    const double minutes=hours*60;
    if(!isfinite(rate)||rate<32000||rate>384000||!isfinite(minutes)||minutes<1-1e-7||minutes>60000+1e-7||
       fabs(minutes-round(minutes))>=1e-7||!isfinite(db)||db < -60||db>0) return NULL;
    CinderKernel *k=calloc(1,sizeof(*k)); if(!k) return NULL;
    k->rate=rate;k->total=(uint64_t)llround(round(minutes)*60*rate);k->cycle=(uint64_t)(3600*rate);
    int seconds[]={900,300,900,900,300,300};
    for(int i=0;i<6;i++) k->lengths[i]=(uint64_t)(seconds[i]*rate);
    if(!cinder_program(k,step)){cinder_destroy(k);return NULL;}
    k->window_size=(uint64_t)(rate*.1);
    k->smoothing=1-exp(-1/(rate*.02));
    atomic_init(&k->target,(float)pow(10,db/20));atomic_init(&k->peak,0);atomic_init(&k->rms,0);
    atomic_init(&k->published_frames,0);atomic_init(&k->published_sound,0);
    atomic_init(&k->produced, 0);
    atomic_init(&k->consumed, 0);
    atomic_init(&k->underrun, 0);
    atomic_init(&k->output_blocked, 0);
    atomic_init(&k->requested,0);atomic_init(&k->paused,0);atomic_init(&k->finished,0);
    prepare_boost(&k->boost, rate);
    atomic_init(&k->spectrum.filling, 0);
    atomic_init(&k->monitor.read, 0);
    atomic_init(&k->monitor.write, 0);
    atomic_init(&k->monitor.overflow, 0);
    k->monitor.expected_sample = NAN;
    if(!atomic_is_lock_free(&k->boost.request)||!atomic_is_lock_free(&k->target)||
       !atomic_is_lock_free(&k->published_frames)||!atomic_is_lock_free(&k->rms)) {
        cinder_destroy(k); return NULL;
    }
    return k;
}
void cinder_destroy(CinderKernel *k){if(k){free(k->music_left);free(k->music_right);free(k->music_mono);free(k);}}
int cinder_music(CinderKernel *k,const float *left,const float *right,uint32_t n) {
    if(!k||k->capacity||k->frame||!left||!right||!n||(uint64_t)n*8>256000000) return 0;
    for(uint32_t i=0;i<n;i++) if(!isfinite(left[i])||!isfinite(right[i])||fabsf(left[i])>.50001f||fabsf(right[i])>.50001f)return 0;
    float *a=malloc((size_t)n*sizeof(float)),*b=malloc((size_t)n*sizeof(float));
    if(!a||!b){free(a);free(b);return 0;}
    memcpy(a,left,(size_t)n*sizeof(float));memcpy(b,right,(size_t)n*sizeof(float));
    free(k->music_mono);k->music_mono=NULL;k->mono_count=0;
    free(k->music_left);free(k->music_right);k->music_left=a;k->music_right=b;k->music_count=n;return 1;
}
int cinder_music_take(CinderKernel *k,float *left,float *right,uint32_t n) {
    if(!k||k->capacity||k->frame||!left||!right||left==right||!n||(uint64_t)n*8>256000000)return 0;
    for(uint32_t i=0;i<n;i++)if(!isfinite(left[i])||!isfinite(right[i])||fabsf(left[i])>.50001f||fabsf(right[i])>.50001f)return 0;
    free(k->music_mono);k->music_mono=NULL;k->mono_count=0;
    free(k->music_left);free(k->music_right);
    k->music_left=left;k->music_right=right;k->music_count=n;return 1;
}
int cinder_music_mono_take(CinderKernel *k,float *mono,uint32_t n) {
    if(!k||k->capacity||k->frame||!mono||!n||(uint64_t)n*sizeof(float)>256000000)return 0;
    for(uint32_t i=0;i<n;i++)if(!isfinite(mono[i])||fabsf(mono[i])>.50001f)return 0;
    free(k->music_left);free(k->music_right);k->music_left=NULL;k->music_right=NULL;k->music_count=0;
    free(k->music_mono);k->music_mono=mono;k->mono_count=n;return 1;
}
int cinder_condition_music(CinderMusicFilter *filter, float *left, float *right, uint32_t count,
                           double rate, uint64_t position, uint64_t length) {
    if (!filter || !left || !right || !count || !(rate >= 32000 && rate <= 384000) ||
        position >= length || count > length - position) return 0;
    const double lp = 1 - exp(-2 * pi * 14000 / rate);
    const double hp = 1 - exp(-2 * pi * 60 / rate);
    double energy = 0, peak = 1;
    float *channels[] = {left, right};
    for (int ch = 0; ch < 2; ++ch) {
        double low = filter->low[ch], dc = filter->dc[ch];
        for (uint32_t i = 0; i < count; ++i) {
            const float sample = channels[ch][i];
            if (!isfinite(sample)) return 0;
            low += lp * (sample - low);
            dc += hp * (low - dc);
            double value = low - dc;
            channels[ch][i] = (float)value;
            peak = fmax(peak, fabs(value));
            energy += value * value;
        }
        filter->low[ch] = low;
        filter->dc[ch] = dc;
    }
    // Link both channels and only reduce trim within a track. Quiet passages stay quiet.
    const double rms = sqrt(energy / (2.0 * count));
    double target = .5 / peak;
    if (rms * target > CINDER_SIGNAL_RMS) target = CINDER_SIGNAL_RMS / rms;
    if (!filter->trim) filter->trim = target;
    target = fmin(target, filter->trim);
    const double ramp = fmin(count, rate * .01);
    for (uint32_t i = 0; i < count; ++i) {
        uint64_t frame = position + i;
        double fade = fmin(1, fmin(frame, length - frame - 1) / (rate * .05));
        double gain = fade * (filter->trim + (target - filter->trim) * fmin(1, (i + 1) / ramp));
        left[i] = (float)fmax(-.5, fmin(.5, left[i] * gain));
        right[i] = (float)fmax(-.5, fmin(.5, right[i] * gain));
    }
    filter->trim = target;
    return 1;
}

void cinder_stream_fail(CinderKernel *k) { atomic_store(&k->underrun, 1); }

int cinder_stream_init(CinderKernel *k, uint32_t capacity) {
    if (!k || k->capacity || k->music_count || k->mono_count || k->output_check ||
        (k->program != 3 && k->program != -1) || !capacity || capacity > 2 * k->rate) return 0;
    float *left = calloc(capacity, sizeof(float)), *right = calloc(capacity, sizeof(float));
    if (!left || !right) { free(left); free(right); return 0; }
    k->music_left = left;
    k->music_right = right;
    k->capacity = capacity;
    return 1;
}

// The sweep consumes another 50 ms of music while the two stages overlap.
static uint64_t music_frames(const CinderKernel *k, uint64_t frame) {
    if (k->program == 3) return frame;
    if (k->program != -1) return 0;
    uint64_t begin = k->lengths[0] + k->lengths[1] + k->lengths[2];
    uint64_t duration = k->lengths[3] + (uint64_t)(k->rate * .05);
    uint64_t position = frame % k->cycle;
    uint64_t played = position > begin ? position - begin : 0;
    return frame / k->cycle * duration + (played < duration ? played : duration);
}

uint64_t cinder_stream_offset(const CinderKernel *k) { return music_frames(k, k->frame); }
uint64_t cinder_stream_length(const CinderKernel *k) { return music_frames(k, k->total); }
int cinder_stream_underrun(const CinderKernel *k) { return atomic_load(&k->underrun); }

uint32_t cinder_stream_space(const CinderKernel *k) {
    uint64_t end = atomic_load_explicit(&k->produced, memory_order_relaxed);
    return k->capacity - (uint32_t)(end - atomic_load_explicit(&k->consumed, memory_order_acquire));
}

int cinder_stream_write(CinderKernel *k, const float *left, const float *right, uint32_t frames) {
    if (!k || !left || !right || !frames || frames > cinder_stream_space(k)) return 0;
    uint64_t end = atomic_load_explicit(&k->produced, memory_order_relaxed);
    uint32_t index = (uint32_t)(end % k->capacity);
    uint32_t first = k->capacity - index;
    if (first > frames) first = frames;
    memcpy(k->music_left + index, left, first * sizeof(float));
    memcpy(k->music_right + index, right, first * sizeof(float));
    memcpy(k->music_left, left + first, (frames - first) * sizeof(float));
    memcpy(k->music_right, right + first, (frames - first) * sizeof(float));
    atomic_store_explicit(&k->produced, end + frames, memory_order_release);
    return 1;
}

int cinder_gain_limit(CinderKernel *k, double db) {
    if (!k || k->frame || !isfinite(db) || db < -60 || db > 0) return 0;
    k->gain_limit = pow(10, db / 20);
    return 1;
}
void cinder_gain(CinderKernel *k,double db){if(k&&isfinite(db)&&db>=-60&&db<=0)atomic_store(&k->target,(float)pow(10,db/20));}
int cinder_program(CinderKernel *k,int step) {
    if(!k||k->capacity||k->frame||(step!=-1&&step!=0&&step!=2&&step!=3&&step!=4))return 0;
    k->pink = prepare_noise(k->rate, 1);
    k->band = prepare_noise(k->rate, 0);
    prepare_sweep(k, 0);
    k->program=step;return 1;
}
int cinder_end_at(CinderKernel *k, double seconds) {
    // At most 1,000 signal hours plus the full cycle's internal rests.
    if (!k || k->capacity || k->frame || k->output_check || !isfinite(seconds) || seconds <= 0 || seconds > 1200 * 3600) return 0;
    k->total = (uint64_t)ceil(seconds * k->rate);
    return 1;
}
int cinder_seek(CinderKernel *k, double seconds) {
    if (!k || k->capacity || k->frame || !isfinite(seconds) || seconds < 0 || seconds >= k->total / k->rate) return 0;
    uint64_t frame = (uint64_t)llround(seconds * k->rate);
    if (frame >= k->total) frame = k->total - 1;
    k->frame = frame;
    k->sound = frame;
    if (k->program < 0) {
        k->sound -= (frame / k->cycle) * (k->lengths[1] + k->lengths[5]);
        uint64_t within = frame % k->cycle;
        for (int step = 0; step < 6 && within; step++) {
            uint64_t n = within < k->lengths[step] ? within : k->lengths[step];
            if (step == 1 || step == 5) k->sound -= n;
            within -= n;
        }
    }
    // A resumed sweep starts at the saved frequency and ramps from silence.
    prepare_sweep(k, k->program < 0 ? frame % k->cycle : frame);
    k->pink.seed += frame;
    k->band.seed += frame;
    atomic_store(&k->published_frames, frame);
    atomic_store(&k->published_sound, k->sound);
    return 1;
}
void cinder_block_output(CinderKernel *k, int blocked) {
    atomic_store(&k->output_blocked, blocked);
}
void cinder_pause(CinderKernel *k,int pause){if(k&&atomic_load(&k->requested)!=2)atomic_store(&k->requested,pause?1:0);}
void cinder_stop(CinderKernel *k){if(k)atomic_store(&k->requested,2);}
int cinder_spectrum_poll(CinderKernel *k, float *left, float *right, uint32_t frames) {
    if (!k || !left || !right || !frames || frames > CINDER_SPECTRUM_MAX_FRAMES) return 0;
    SpectrumWindow *w = &k->spectrum;
    if (atomic_load_explicit(&w->filling, memory_order_acquire)) return 0;
    int ready = w->count == frames;
    if (ready) {
        memcpy(left, w->left, frames * sizeof(float));
        memcpy(right, w->right, frames * sizeof(float));
    }
    w->length = frames;
    w->count = 0;
    atomic_store_explicit(&w->filling, 1, memory_order_release);
    return ready;
}

static void capture_spectrum(SpectrumWindow *w, const float *left, const float *right, uint32_t count) {
    if (!atomic_load_explicit(&w->filling, memory_order_acquire)) return;
    uint32_t n = w->length - w->count;
    if (n > count) n = count;
    memcpy(w->left + w->count, left, n * sizeof(float));
    memcpy(w->right + w->count, right, n * sizeof(float));
    w->count += n;
    if (w->count == w->length) atomic_store_explicit(&w->filling, 0, memory_order_release);
}

static int program_step(const CinderKernel *k, uint64_t *position) {
    if (k->program >= 0) return k->program;
    *position %= k->cycle;
    int step = 0;
    while (step < 5 && *position >= k->lengths[step]) *position -= k->lengths[step++];
    return step;
}

static void report_event(RenderMonitor *m, CinderEventKind kind, double seconds, double ms) {
    uint32_t write = atomic_load_explicit(&m->write, memory_order_relaxed);
    if (write - atomic_load_explicit(&m->read, memory_order_acquire) >= CINDER_EVENT_CAPACITY) {
        atomic_fetch_add_explicit(&m->overflow, 1, memory_order_relaxed);
        return;
    }
    m->events[write % CINDER_EVENT_CAPACITY] = (CinderRenderEvent){kind, seconds, ms};
    atomic_store_explicit(&m->write, write + 1, memory_order_release);
}

int cinder_next_event(CinderKernel *k, CinderRenderEvent *event) {
    RenderMonitor *m = &k->monitor;
    uint32_t read = atomic_load_explicit(&m->read, memory_order_relaxed);
    if (read == atomic_load_explicit(&m->write, memory_order_acquire)) return 0;
    *event = m->events[read % CINDER_EVENT_CAPACITY];
    atomic_store_explicit(&m->read, read + 1, memory_order_release);
    return 1;
}

uint32_t cinder_take_overflow(CinderKernel *k) {
    return atomic_exchange_explicit(&k->monitor.overflow, 0, memory_order_relaxed);
}

void cinder_observe_render(CinderKernel *k, double sample_time, uint64_t ns, uint32_t count, float peak) {
    RenderMonitor *m = &k->monitor;
    if (!count) return;
    if (atomic_load(&k->output_blocked) || atomic_load(&k->requested) || atomic_load(&k->paused) || atomic_load(&k->finished) || k->frame < count) {
        m->last_count = 0;
        m->silent_frames = 0;
        return;
    }
    uint64_t start = k->frame - count, position = start;
    int step = program_step(k, &position);
    // Ignore deliberate rests, including blocks that straddle their edges.
    if (step == 1 || step == 5 || (k->program < 0 && position + count > k->lengths[step])) {
        m->last_count = 0;
        m->silent_frames = 0;
        return;
    }
    if (m->last_count) {
        double delta = sample_time - m->expected_sample;
        double late = ns > m->last_ns ? (ns - m->last_ns) / 1e6 - 1000. * m->last_count / k->rate : 0;
        // A timeline jump takes precedence over a delay in the same callback.
        if (isfinite(delta) && fabs(delta) >= .5)
            report_event(m, CINDER_JUMP, start / k->rate, delta / k->rate * 1000.);
        else if (late >= 50.)
            report_event(m, CINDER_DELAY, start / k->rate, late);
    }
    m->last_ns = ns;
    m->last_count = count;
    m->expected_sample = sample_time + count;
    // Only continuously generated noise is expected to have nonzero samples.
    // Report once per silent stretch, at its onset, without scanning PCM twice.
    if ((step == 0 || step == 2) && peak == 0) {
        uint64_t threshold = (uint64_t)ceil(k->rate * .05);
        if (m->silent_frames < threshold && m->silent_frames + count >= threshold)
            report_event(m, CINDER_ZERO, (start - m->silent_frames) / k->rate, 50);
        m->silent_frames += count;
    } else {
        m->silent_frames = 0;
    }
}

static inline void signal_sample(CinderKernel *k, int step, uint64_t position, float *left, float *right) {
    if (k->output_check) {
        check_sample(k, left, right);
    } else if (step == 3 && k->capacity) {
        if (k->cursor == k->available) {
            k->available = atomic_load_explicit(&k->produced, memory_order_acquire);
            if (k->cursor == k->available) {
                k->starved = 1;
                atomic_store(&k->underrun, 1);
                return;
            }
        }
        const size_t index = k->read_index++;
        if (k->read_index == k->capacity) k->read_index = 0;
        k->cursor++;
        *left = k->music_left[index];
        *right = k->music_right[index];
    } else if (step == 3 && k->music_count) {
        const size_t index = position % k->music_count;
        *left = k->music_left[index];
        *right = k->music_right[index];
    } else if (step == 3 && k->mono_count) {
        *left = *right = k->music_mono[position % k->mono_count];
    } else if (step == 0 || step == 3) {
        *left = *right = next_noise(&k->pink);
    } else if (step == 2) {
        *left = *right = next_noise(&k->band);
    } else if (step == 4) {
        *left = *right = next_sweep(&k->sweep);
    }
}

float cinder_render(CinderKernel *k,float *left,float *right,uint32_t count) {
    // Starting an engine may render before the output unit can be verified.
    if (atomic_load(&k->output_blocked)) {
        memset(left, 0, count * sizeof(float));
        memset(right, 0, count * sizeof(float));
        k->monitor.last_count = 0;
        k->monitor.silent_frames = 0;
        return 0;
    }
    float peak=0;
    const int mode=atomic_load(&k->requested);
    const double target=mode?0:atomic_load(&k->target);
    const int request = atomic_load(&k->boost.request);
    const int band = request ? (request - 1) / max_boost : 0;
    const double weight = k->boost.weights[request - band * max_boost];
    int paused = atomic_load(&k->paused), finished = atomic_load(&k->finished) || atomic_load(&k->underrun);
    for(uint32_t i=0;i<count;i++) {
        float value=0,other=0;
        k->gain+=(target-k->gain)*k->smoothing;
        if(mode&&k->gain<1e-6){paused=mode==1;if(mode==2)finished=1;}
        else if(k->frame<k->total&&!finished) {
            paused = 0;
            uint64_t position = k->frame;
            int step = program_step(k, &position);
            signal_sample(k, step, position, &value, &other);
            const int joins_previous = k->program < 0 && (step == 3 || step == 4);
            const int joins_next = k->program < 0 && (step == 2 || step == 3);
            // Blend the preceding signal into the new one without moving the
            // timeline. Keep the full fades at actual starts, rests and stops.
            const uint64_t blend = (uint64_t)(k->rate * .05);
            if (joins_previous && position < blend) {
                float a = 0, b = 0;
                signal_sample(k, step - 1, k->lengths[step - 1] + position, &a, &b);
                const double angle = pi * .5 * position / blend;
                const float old = (float)cos(angle), next = (float)sin(angle);
                value = fmaxf(-.5f, fminf(.5f, old * a + next * value));
                other = fmaxf(-.5f, fminf(.5f, old * b + next * other));
            }
            uint64_t duration = k->program >= 0 ? k->total : k->lengths[step];
            double attack = joins_previous ? 1 : fmin(1., position / (k->rate * .75));
            double release = joins_next ? 1 : fmin(1., (duration - 1 - position) / (k->rate * .75));
            double edge = fmin(attack, release);
            double ending=fmin(1.,(double)(k->total-1-k->frame)/(k->rate*.75));
            double scale = k->output_check ? k->gain : k->gain * edge * ending;
            if (step == 1 || step == 5) {
                // Rest stays silent. The next signal starts with a fresh filter.
                if (position == 0) {
                    k->boost.mix = k->boost.target = 0;
                    k->boost.remaining = 0;
                }
            } else if (request || k->boost.mix != 0) {
                apply_boost(&k->boost, band, weight, &value, &other);
                // Both controls ramp independently. Respect the cap even in
                // a block that has only seen one of the two atomic updates.
                if (k->gain_limit) scale = fmin(scale, k->gain_limit / (1 + k->boost.mix));
                value = limit_peak(value * scale);
                other = limit_peak(other * scale);
            } else {
                if (k->gain_limit) scale = fmin(scale, k->gain_limit);
                value *= scale;
                other *= scale;
            }
            if (k->starved) {
                value = other = 0;
                finished = 1;
            } else {
                k->frame++;if(step!=1&&step!=5)k->sound++;
            }
            if(k->frame>=k->total)finished=1;
        }
        // Fixed 100 ms measurement window, independent of UI polling.
        if(mode && paused) {
            k->window_energy=0;k->window_samples=0;atomic_store(&k->rms,0);
        } else {
            k->window_energy+=((double)value*value+(double)other*other)*.5;
            if(++k->window_samples>=k->window_size) {
                atomic_store(&k->rms,(float)sqrt(k->window_energy/k->window_samples));
                k->window_energy=0;k->window_samples=0;
            }
        }
        left[i]=value;right[i]=other;peak=fmaxf(peak,fmaxf(fabsf(value),fabsf(other)));
    }
    if (k->capacity) atomic_store_explicit(&k->consumed, k->cursor, memory_order_release);
    capture_spectrum(&k->spectrum, left, right, count);
    // Retain every block's peak until the UI consumes it.
    float previous=atomic_load(&k->peak);
    while(previous<peak&&!atomic_compare_exchange_weak(&k->peak,&previous,peak)) {}
    atomic_store(&k->published_frames,k->frame);atomic_store(&k->published_sound,k->sound);
    atomic_store(&k->paused,paused);atomic_store(&k->finished,finished);
    return peak;
}
CinderMetrics cinder_metrics(CinderKernel *k) {
    return (CinderMetrics){atomic_load(&k->published_frames),atomic_load(&k->published_sound),
        atomic_exchange(&k->peak,0),atomic_load(&k->rms),atomic_load(&k->paused),atomic_load(&k->finished)};
}
