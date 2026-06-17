// Sounds Good — compact room reverb (Freeverb), mono in -> stereo wet out.
// Purpose: externalize the HRTF binaural placement ("get it out of your head")
// and convey distance the way a real room does — far sounds are roomier (more
// reverb relative to direct), not merely quieter. Shared reverb bus fed by each
// 3D-placed source with a distance-dependent send. (Architecture spec §5.8.)
#pragma once
#include <vector>
#include <cmath>

namespace sg {

// Flush near-zero values to 0 so the high-feedback comb/allpass loops never
// drift into DENORMAL range. On x86 (the desktop build) denormal arithmetic is
// ~100x slower and, when the reverb tail decays toward silence, those CPU
// spikes can miss the audio deadline -> a faint periodic crackle/tick. The
// threshold (~1e-15, -300 dB) is far below anything audible but well above the
// denormal floor (~1e-38), so it kills the slowdown with no audible effect.
static inline float sgFlushDenorm(float x) { return (std::fabs(x) < 1e-15f) ? 0.0f : x; }

class Reverb {
public:
    void setSampleRate(double sr);
    void setRoomSize(float v); // 0..1 (decay length)
    void setDamping(float v);  // 0..1 (high-frequency absorption)
    void reset();

    // Adds the stereo reverb of mono `in` (scaled by `wet`) into outL/outR.
    void processAdd(const float* in, float* outL, float* outR, int frames, float wet);

private:
    struct Comb {
        std::vector<float> buf; int idx = 0; float store = 0.0f;
        float feedback = 0.84f, damp1 = 0.2f, damp2 = 0.8f;
        inline float process(float x) {
            float y = buf[static_cast<size_t>(idx)];
            store = sgFlushDenorm(y * damp2 + store * damp1);
            buf[static_cast<size_t>(idx)] = x + store * feedback;
            if (++idx >= static_cast<int>(buf.size())) idx = 0;
            return y;
        }
    };
    struct Allpass {
        std::vector<float> buf; int idx = 0; float feedback = 0.5f;
        inline float process(float x) {
            float y = buf[static_cast<size_t>(idx)];
            float out = -x + y;
            buf[static_cast<size_t>(idx)] = sgFlushDenorm(x + y * feedback);
            if (++idx >= static_cast<int>(buf.size())) idx = 0;
            return out;
        }
    };

    static const int kNumComb = 8, kNumAll = 4;
    Comb    combL_[kNumComb], combR_[kNumComb];
    Allpass allL_[kNumAll],   allR_[kNumAll];
    std::vector<float> pre_;        // pre-delay line (dry heard slightly before the room)
    int     preIdx_ = 0, preLen_ = 0;
    double  sr_ = 48000.0;
    float   roomSize_ = 0.76f, damp_ = 0.5f;
    void    applyParams();
};

} // namespace sg
