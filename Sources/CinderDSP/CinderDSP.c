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

struct CinderKernel {
    RenderMonitor monitor;
    SpectrumWindow spectrum;
    Boost boost;
    double rate, gain, smoothing;
    uint64_t frame, sound, total, lengths[6], cycle;
    size_t noise_count, sweep_count;
    float *pink, *band, *sweep;
    float *music_left, *music_right;
    uint32_t music_count;
    float *music_mono;
    uint32_t mono_count;
    int program, alternate_check;
    _Atomic float target, peak, rms;
    double window_energy;
    uint64_t window_samples, window_size;
    _Atomic uint64_t published_frames, published_sound;
    _Atomic int requested, paused, finished;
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

static double noise(uint32_t *seed) {
    *seed ^= *seed << 13; *seed ^= *seed >> 17; *seed ^= *seed << 5;
    return (double)(*seed) / 2147483648.0 - 1.0;
}
static void normalize(float *samples, size_t n) {
    float peak=0;
    for(size_t i=0;i<n;i++) peak=fmaxf(peak,fabsf(samples[i]));
    if(peak>0) for(size_t i=0;i<n;i++) samples[i]*=0.5f/peak;
}
static void make_noise(float *out,size_t n,double rate,int pink) {
    uint32_t seed=pink?3103:3104;
    double b0=0,b1=0,b2=0,low=0,dc=0;
    const double lp=1-exp(-2*pi*(pink?14000:12000)/rate);
    const double hp=1-exp(-2*pi*(pink?60:80)/rate);
    const size_t overlap=(size_t)(rate*.05);
    for(size_t i=0;i<n+overlap;i++) {
        double white=noise(&seed);
        b0=.997*b0+.03*white; b1=.985*b1+.08*white; b2=.9*b2+.2*white;
        double value=pink?(b0+b1+b2+.15*white):white;
        low+=lp*(value-low); dc+=hp*(low-dc);
        if(i<n) out[i]=(float)(low-dc);
        else {
            // Continue the filter beyond the loop, then blend that continuation
            // into its head. Equal-power weights avoid a periodic fade to silence.
            // Preparation only: no extra allocation or crossfade in the render callback.
            const size_t j=i-n;
            const double angle=(pi*.5)*(double)j/(double)(overlap-1);
            out[j]=(float)((low-dc)*cos(angle)+(double)out[j]*sin(angle));
        }
    }
    normalize(out,n);
}
static void make_sweep(float *out, size_t count, double rate) {
    double phase=0;
    for(size_t i=0;i<count;i++) {
        double t=(double)i/rate, f=100*exp(log(100)*fmin(t,30-t)/15);
        phase+=2*pi*f/rate;
        double fade=fmin(1.,fmin(t,30-t)/.75);
        out[i]=(float)(.5*sin(phase)*fade);
    }
}
CinderKernel *cinder_create(double rate,double hours,double db) {
    return cinder_create_for_program(rate,hours,db,-1);
}
CinderKernel *cinder_create_output_check(double rate, double db) {
    return cinder_create_check(rate, db, CINDER_MONO);
}
CinderKernel *cinder_create_check(double rate, double db, int mode) {
    if (!isfinite(db) || db > -30 || mode < CINDER_MONO || mode > CINDER_SILENCE) return NULL;
    CinderKernel *k = cinder_create_for_program(rate, 1.0 / 60, db, 3);
    if (!k) return NULL;
    size_t count = (size_t)llround(5 * rate);
    k->total = count;
    if (mode == CINDER_MONO) return k;
    // Prepare checks once. The render callback uses its normal stereo PCM path.
    float *left = calloc(count, sizeof(float)), *right = calloc(count, sizeof(float));
    if (!left || !right) { free(left); free(right); cinder_destroy(k); return NULL; }
    double phase = 0;
    const size_t half = count / 2;
    for (size_t i = 0; i < count; i++) {
        float sample = k->pink[i];
        switch (mode) {
            case CINDER_MONO: left[i] = right[i] = sample; break;
            case CINDER_LEFT: left[i] = sample; break;
            case CINDER_RIGHT: right[i] = sample; break;
            case CINDER_STEREO: left[i] = sample; right[i] = k->pink[count + i]; break;
            case CINDER_INVERTED: left[i] = sample; right[i] = -sample; break;
            case CINDER_ALTERNATE:
                if (i < half) {
                    // Use identical envelopes across both halves, including the switch.
                    double edge = fmin(1., fmin(i, half - 1 - i) / (rate * .12));
                    left[i] = right[half + i] = (float)(sample * edge);
                }
                break;
            case CINDER_SWEEP:
            case CINDER_BASS: {
                double start = mode == CINDER_BASS ? 50 : 100;
                double ratio = mode == CINDER_BASS ? 3 : 100;
                phase += 2 * pi * start * pow(ratio, (double)i / count) / rate;
                left[i] = right[i] = (float)(.16 * sin(phase));
                break;
            }
            case CINDER_SILENCE: break;
        }
    }
    if (mode == CINDER_ALTERNATE) {
        // Both halves already have identical fades. Start at the capped gain.
        k->alternate_check = 1;
        k->gain = atomic_load(&k->target);
    }
    free(k->pink); k->pink = NULL;
    k->music_left = left; k->music_right = right; k->music_count = (uint32_t)count;
    return k;
}
CinderKernel *cinder_create_for_program(double rate,double hours,double db,int step) {
    const double minutes=hours*60;
    if(!isfinite(rate)||rate<32000||rate>192000||!isfinite(minutes)||minutes<1-1e-7||minutes>60000+1e-7||
       fabs(minutes-round(minutes))>=1e-7||!isfinite(db)||db < -60||db>0) return NULL;
    CinderKernel *k=calloc(1,sizeof(*k)); if(!k) return NULL;
    k->rate=rate;k->total=(uint64_t)llround(round(minutes)*60*rate);k->cycle=(uint64_t)(3600*rate);
    int seconds[]={900,300,900,900,300,300};
    for(int i=0;i<6;i++) k->lengths[i]=(uint64_t)(seconds[i]*rate);
    k->noise_count=(size_t)(12*rate);k->sweep_count=(size_t)(30*rate);
    if(!cinder_program(k,step)){cinder_destroy(k);return NULL;}
    k->window_size=(uint64_t)(rate*.1);
    k->smoothing=1-exp(-1/(rate*.02));
    atomic_init(&k->target,(float)pow(10,db/20));atomic_init(&k->peak,0);atomic_init(&k->rms,0);
    atomic_init(&k->published_frames,0);atomic_init(&k->published_sound,0);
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
void cinder_destroy(CinderKernel *k){if(k){free(k->pink);free(k->band);free(k->sweep);free(k->music_left);free(k->music_right);free(k->music_mono);free(k);}}
int cinder_music(CinderKernel *k,const float *left,const float *right,uint32_t n) {
    if(!k||k->frame||!left||!right||!n||(uint64_t)n*8>256000000) return 0;
    for(uint32_t i=0;i<n;i++) if(!isfinite(left[i])||!isfinite(right[i])||fabsf(left[i])>.50001f||fabsf(right[i])>.50001f)return 0;
    float *a=malloc((size_t)n*sizeof(float)),*b=malloc((size_t)n*sizeof(float));
    if(!a||!b){free(a);free(b);return 0;}
    memcpy(a,left,(size_t)n*sizeof(float));memcpy(b,right,(size_t)n*sizeof(float));
    free(k->music_mono);k->music_mono=NULL;k->mono_count=0;
    free(k->music_left);free(k->music_right);k->music_left=a;k->music_right=b;k->music_count=n;return 1;
}
int cinder_music_take(CinderKernel *k,float *left,float *right,uint32_t n) {
    if(!k||k->frame||!left||!right||left==right||!n||(uint64_t)n*8>256000000)return 0;
    for(uint32_t i=0;i<n;i++)if(!isfinite(left[i])||!isfinite(right[i])||fabsf(left[i])>.50001f||fabsf(right[i])>.50001f)return 0;
    free(k->music_mono);k->music_mono=NULL;k->mono_count=0;
    free(k->music_left);free(k->music_right);
    k->music_left=left;k->music_right=right;k->music_count=n;return 1;
}
int cinder_music_mono_take(CinderKernel *k,float *mono,uint32_t n) {
    if(!k||k->frame||!mono||!n||(uint64_t)n*sizeof(float)>256000000)return 0;
    for(uint32_t i=0;i<n;i++)if(!isfinite(mono[i])||fabsf(mono[i])>.50001f)return 0;
    free(k->music_left);free(k->music_right);k->music_left=NULL;k->music_right=NULL;k->music_count=0;
    free(k->music_mono);k->music_mono=mono;k->mono_count=n;return 1;
}
void cinder_gain(CinderKernel *k,double db){if(k&&isfinite(db)&&db>=-60&&db<=0)atomic_store(&k->target,(float)pow(10,db/20));}
int cinder_program(CinderKernel *k,int step) {
    if(!k||k->frame||(step!=-1&&step!=0&&step!=2&&step!=3&&step!=4))return 0;
    // Music without PCM falls back to pink noise. All allocation stays in preparation.
    if ((step == -1 || step == 0 || step == 3) && !k->pink) {
        k->pink = malloc(k->noise_count * sizeof(float));
        if (!k->pink) return 0;
        make_noise(k->pink, k->noise_count, k->rate, 1);
    }
    if ((step == -1 || step == 2) && !k->band) {
        k->band = malloc(k->noise_count * sizeof(float));
        if (!k->band) return 0;
        make_noise(k->band, k->noise_count, k->rate, 0);
    }
    if ((step == -1 || step == 4) && !k->sweep) {
        k->sweep = malloc(k->sweep_count * sizeof(float));
        if (!k->sweep) return 0;
        make_sweep(k->sweep, k->sweep_count, k->rate);
    }
    k->program=step;return 1;
}
int cinder_seek(CinderKernel *k, double seconds) {
    if (!k || k->frame || !isfinite(seconds) || seconds < 0 || seconds >= k->total / k->rate) return 0;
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
    // The new kernel still ramps from zero even when the loop starts mid-signal.
    atomic_store(&k->published_frames, frame);
    atomic_store(&k->published_sound, k->sound);
    return 1;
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
    if (atomic_load(&k->requested) || atomic_load(&k->paused) || atomic_load(&k->finished) || k->frame < count) {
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

float cinder_render(CinderKernel *k,float *left,float *right,uint32_t count) {
    float peak=0;
    const int mode=atomic_load(&k->requested);
    const double target=mode?0:atomic_load(&k->target);
    const int request = atomic_load(&k->boost.request);
    const int band = request ? (request - 1) / max_boost : 0;
    const double weight = k->boost.weights[request - band * max_boost];
    int paused = atomic_load(&k->paused), finished = atomic_load(&k->finished);
    for(uint32_t i=0;i<count;i++) {
        float value=0,other=0;
        k->gain+=(target-k->gain)*k->smoothing;
        if(mode&&k->gain<1e-6){paused=mode==1;if(mode==2)finished=1;}
        else if(k->frame<k->total&&!finished) {
            paused = 0;
            uint64_t position = k->frame;
            int step = program_step(k, &position);
            if (step == 3 && k->music_count) {
                const size_t index = position % k->music_count;
                value = k->music_left[index];
                other = k->music_right[index];
            } else if (step == 3 && k->mono_count) {
                value = other = k->music_mono[position % k->mono_count];
            } else if (step == 0 || step == 3) {
                value = other = k->pink[position % k->noise_count];
            } else if (step == 2) {
                value = other = k->band[position % k->noise_count];
            } else if (step == 4) {
                value = other = k->sweep[position % k->sweep_count];
            }
            uint64_t duration=k->program>=0?k->total:k->lengths[step];
            double edge=fmin(1.,fmin((double)position,(double)(duration-1-position))/(k->rate*.75));
            double ending=fmin(1.,(double)(k->total-1-k->frame)/(k->rate*.75));
            const float scale = (float)(k->alternate_check ? k->gain : k->gain * edge * ending);
            if (step == 1 || step == 5) {
                // Rest stays silent. The next signal starts with a fresh filter.
                if (position == 0) {
                    k->boost.mix = k->boost.target = 0;
                    k->boost.remaining = 0;
                }
            } else if (request || k->boost.mix != 0) {
                apply_boost(&k->boost, band, weight, &value, &other);
                value = limit_peak(value * scale);
                other = limit_peak(other * scale);
            } else {
                value *= scale;
                other *= scale;
            }
            k->frame++;if(step!=1&&step!=5)k->sound++;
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
