#include "sg/VinylFx.h"

namespace sg {

static float onePole(double cutoffHz, double sr) {
    return static_cast<float>(1.0 - std::exp(-kTwoPi * cutoffHz / sr));
}

void VinylFx::setSampleRate(double sr) {
    sr_ = sr;
    for (Biquad* b : {&warmLoL_, &warmHiL_, &warmLoR_, &warmHiR_}) b->setSampleRate(sr);
    // Warmth tilt: lift the lows a touch, roll the highs off.
    warmLoL_.set(Biquad::LowShelf,  120.0, 0.707,  2.5);
    warmLoR_.set(Biquad::LowShelf,  120.0, 0.707,  2.5);
    warmHiL_.set(Biquad::HighShelf, 5500.0, 0.707, -5.0);
    warmHiR_.set(Biquad::HighShelf, 5500.0, 0.707, -5.0);
    aRoll_ = onePole(12000.0, sr); // gentle high cut
    wowL_.assign(512, 0.0f);
    wowR_.assign(512, 0.0f);
    wowPos_ = 0;
    wet_.setSampleRate(sr);
    wet_.setTimeMs(25.0);
    wet_.snapTo(0.0f);
}

void VinylFx::setEnabled(bool on) { wet_.setTarget(on ? 1.0f : 0.0f); }
void VinylFx::setAmount(float a)  { amount_ = a < 0 ? 0 : (a > 1 ? 1 : a); }
void VinylFx::reset() {
    std::fill(wowL_.begin(), wowL_.end(), 0.0f);
    std::fill(wowR_.begin(), wowR_.end(), 0.0f);
    wowPos_ = 0; wowPhase_ = 0; rollLpL_ = rollLpR_ = 0; crackleEnv_ = 0;
    wet_.snapTo(0.0f);
}

float VinylFx::readFrac(const std::vector<float>& ring, int writePos, double delay) const {
    const int n = static_cast<int>(ring.size());
    double idx = static_cast<double>(writePos) - delay;
    while (idx < 0) idx += n;
    int i0 = static_cast<int>(idx);
    double frac = idx - i0;
    i0 %= n;
    int i1 = (i0 + 1) % n;
    return ring[i0] * static_cast<float>(1.0 - frac) + ring[i1] * static_cast<float>(frac);
}

void VinylFx::process(float* L, float* R, int frames) {
    const double baseDelay = 0.0015 * sr_;            // ~1.5 ms base
    const double depth     = amount_ * 0.0008 * sr_;  // wow/flutter depth
    const float  hissAmt   = 0.012f * amount_;
    const float  popRate   = 0.0012f * amount_;

    for (int i = 0; i < frames; ++i) {
        const float dryL = L[i], dryR = R[i];

        wowL_[wowPos_] = dryL;
        wowR_[wowPos_] = dryR;
        const double mod = baseDelay + depth * std::sin(kTwoPi * wowPhase_);
        float xL = readFrac(wowL_, wowPos_, mod);
        float xR = readFrac(wowR_, wowPos_, mod);

        // warmth tilt
        xL = warmHiL_.process(warmLoL_.process(xL));
        xR = warmHiR_.process(warmLoR_.process(xR));
        // high rolloff
        rollLpL_ += aRoll_ * (xL - rollLpL_); xL = rollLpL_;
        rollLpR_ += aRoll_ * (xR - rollLpR_); xR = rollLpR_;

        // surface crackle + hiss
        float crackle = white() * hissAmt;
        crackleEnv_ *= 0.7f;
        if (((white() + 1.0f) * 0.5f) < popRate) {
            crackleEnv_ = 0.12f + 0.30f * ((white() + 1.0f) * 0.5f);
            crackleSign_ = white() < 0 ? -1.0f : 1.0f;
        }
        crackle += crackleSign_ * crackleEnv_;
        xL += crackle; xR += crackle;

        const float w = wet_.next();
        L[i] = dryL * (1.0f - w) + xL * w;
        R[i] = dryR * (1.0f - w) + xR * w;

        wowPos_ = (wowPos_ + 1) % static_cast<int>(wowL_.size());
        wowPhase_ += 0.7 / sr_; // ~0.7 Hz wobble
        if (wowPhase_ >= 1.0) wowPhase_ -= 1.0;
    }
}

} // namespace sg
