#include "sg/Spatializer.h"

namespace sg {

void Spatializer::setSampleRate(double sr) {
    sr_ = sr;
    ring_.assign(256, 0.0f); // > max ITD (~0.7ms) with headroom
    writePos_ = 0;
    wet_.setSampleRate(sr);
    wet_.setTimeMs(25.0);
    wet_.snapTo(0.0f);
    lpL_ = lpR_ = 0.0f;
}

void Spatializer::setEnabled(bool on)        { wet_.setTarget(on ? 1.0f : 0.0f); }
void Spatializer::setMovement(float rate)    { movement_ = rate < 0 ? 0 : (rate > 1 ? 1 : rate); }
void Spatializer::setAzimuth(double radians) { azimuth_ = radians; }

void Spatializer::reset() {
    std::fill(ring_.begin(), ring_.end(), 0.0f);
    writePos_ = 0;
    azimuth_  = 0.0;
    lpL_ = lpR_ = 0.0f;
    wet_.snapTo(0.0f);
}

float Spatializer::readFrac(double delaySamples) const {
    const int n = static_cast<int>(ring_.size());
    double idx = static_cast<double>(writePos_) - delaySamples;
    while (idx < 0) idx += n;
    int i0 = static_cast<int>(idx);
    double frac = idx - i0;
    i0 %= n;
    int i1 = (i0 + 1) % n;
    return ring_[i0] * static_cast<float>(1.0 - frac) + ring_[i1] * static_cast<float>(frac);
}

void Spatializer::process(float* outL, float* outR, int frames) {
    const double maxITD = 0.0007 * sr_;                       // ~0.7 ms in samples
    const double omega  = movement_ * (kTwoPi / (8.0 * sr_)); // up to ~1 rev / 8s
    const float  k      = 0.8f;                               // ILD strength
    const float  width  = 0.8f;                               // retained stereo width (fullness)

    for (int i = 0; i < frames; ++i) {
        const float dryL = outL[i];
        const float dryR = outR[i];
        const float mono = 0.5f * (dryL + dryR);
        const float side = 0.5f * (dryL - dryR); // keep the stereo difference for width

        ring_[writePos_] = mono;

        const double sinAz = std::sin(azimuth_);
        const double cosAz = std::cos(azimuth_);

        // Continuous per-ear delay — no branch, so the orbit is seamless all the
        // way around (the previous front/back branch caused the audible cutoff).
        const double leftDelay  = maxITD * (0.5 + 0.5 * sinAz);
        const double rightDelay = maxITD * (0.5 - 0.5 * sinAz);
        float ls = readFrac(leftDelay);
        float rs = readFrac(rightDelay);

        // Continuous interaural level difference (equal-power).
        const float gL = std::sqrt(0.5f * (1.0f - k * static_cast<float>(sinAz)));
        const float gR = std::sqrt(0.5f * (1.0f + k * static_cast<float>(sinAz)));
        ls *= gL;
        rs *= gR;

        // Front/back brightness: front is bright, behind is duller. Same gentle
        // low-pass on BOTH ears (no ear-swap) -> seamless, and gives a real
        // front/back sense so the motion reads as circular, not just L<->R.
        const float bright = 0.5f + 0.5f * static_cast<float>(cosAz); // 1 front .. 0 back
        const float a      = 0.25f + 0.75f * bright;                  // 1 = open, low = duller
        lpL_ += a * (ls - lpL_); ls = lpL_;
        lpR_ += a * (rs - lpR_); rs = lpR_;

        // Re-add the stereo side signal so the music keeps its width and fullness
        // while the mono image orbits.
        const float spatL = ls + side * width;
        const float spatR = rs - side * width;

        const float w = wet_.next();
        outL[i] = dryL * (1.0f - w) + spatL * w;
        outR[i] = dryR * (1.0f - w) + spatR * w;

        writePos_ = (writePos_ + 1) % static_cast<int>(ring_.size());
        if (movement_ > 0.0f) {
            azimuth_ += omega;
            if (azimuth_ >= kTwoPi) azimuth_ -= kTwoPi;
        }
    }
}

} // namespace sg
