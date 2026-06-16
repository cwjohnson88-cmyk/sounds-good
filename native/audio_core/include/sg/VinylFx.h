// Sounds Good — "Vinyl" effect for the player effects bus (architecture spec §4 / §5.9).
// Warmth EQ tilt + gentle high rolloff + surface crackle/hiss + wow/flutter pitch
// wobble. Bypassable; exact passthrough when off. (Light room reverb from the spec
// is a future addition — TODO.)
#pragma once
#include "sg/Dsp.h"
#include "sg/Eq.h"  // Biquad (warmth shelves)
#include <vector>
#include <cstdint>

namespace sg {

class VinylFx {
public:
    void setSampleRate(double sr);
    void setEnabled(bool on);     // wet target 1/0 (smoothed)
    void setAmount(float a);      // 0..1 crackle/hiss + wow/flutter intensity
    void reset();
    void process(float* left, float* right, int frames); // in-place, wet/dry

private:
    inline float white() {
        rng_ ^= rng_ << 13; rng_ ^= rng_ >> 17; rng_ ^= rng_ << 5;
        return static_cast<int32_t>(rng_) * (1.0f / 2147483648.0f);
    }
    float readFrac(const std::vector<float>& ring, int writePos, double delay) const;

    double sr_ = kDefaultSampleRate;
    SmoothedValue wet_;
    float amount_ = 0.6f;

    Biquad warmLoL_, warmHiL_, warmLoR_, warmHiR_; // warmth tilt
    float  aRoll_ = 0.0f, rollLpL_ = 0.0f, rollLpR_ = 0.0f; // high rolloff (one-pole)

    std::vector<float> wowL_, wowR_;  // wow/flutter delay lines
    int    wowPos_ = 0;
    double wowPhase_ = 0.0;

    uint32_t rng_ = 0x1234abcdu;
    float crackleEnv_ = 0.0f, crackleSign_ = 1.0f;
};

} // namespace sg
