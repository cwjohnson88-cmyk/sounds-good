#include "sg/Spatializer3D.h"
#include <cmath>
#include <algorithm>

namespace sg {

// Head/geometry constants for the parametric model.
static constexpr double kMaxItdSec = 0.00068;   // ~0.68 ms max interaural delay
static constexpr double kPiHalf    = 1.5707963267948966;

static inline float onePole(double cutoffHz, double sr) {
    if (cutoffHz >= sr * 0.45) return 1.0f;       // effectively open
    return static_cast<float>(1.0 - std::exp(-kTwoPi * cutoffHz / sr));
}
static inline double clampd(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }

void Spatializer3D::setSampleRate(double sr) {
    sr_ = sr;
    const int n = std::max(64, static_cast<int>(kMaxItdSec * sr_) + 8); // ITD + interp margin
    ring_.assign(static_cast<size_t>(n) * 2, 0.0f); // power-of-two-ish headroom
    reset();
}

void Spatializer3D::reset() {
    std::fill(ring_.begin(), ring_.end(), 0.0f);
    writePos_ = 0;
    lpL_ = lpR_ = 0.0f;
    primed_ = false;
    cAz_ = tAz_; cEl_ = tEl_; cDist_ = tDist_;
}

void Spatializer3D::setPosition(double azimuth, double elevation, double distance) {
    // keep azimuth target within pi of the current value so glides take the short
    // way around instead of sweeping across the back.
    const double pi = kTwoPi * 0.5;
    while (azimuth - cAz_ >  pi) azimuth -= kTwoPi;
    while (azimuth - cAz_ < -pi) azimuth += kTwoPi;
    tAz_   = azimuth;
    tEl_   = clampd(elevation, -kPiHalf, kPiHalf);
    tDist_ = clampd(distance, 0.1, 8.0);
}

inline float Spatializer3D::readRing(double delaySamples) const {
    const int n = static_cast<int>(ring_.size());
    double rp = static_cast<double>(writePos_) - delaySamples;
    while (rp < 0) rp += n;
    while (rp >= n) rp -= n;
    int i0 = static_cast<int>(rp);
    double frac = rp - i0;
    int i1 = i0 + 1; if (i1 >= n) i1 -= n;
    return ring_[i0] * static_cast<float>(1.0 - frac) + ring_[i1] * static_cast<float>(frac);
}

void Spatializer3D::updateBlockTargets(int frames) {
    // block-rate smoothing of the geometry toward the target
    double coef = 1.0;
    if (primed_) {
        const double tau = std::max(1.0, glideMs_ * 0.001 * sr_);
        coef = 1.0 - std::exp(-static_cast<double>(frames) / tau);
    }
    cAz_   += (tAz_   - cAz_)   * coef;
    cEl_   += (tEl_   - cEl_)   * coef;
    cDist_ += (tDist_ - cDist_) * coef;
    primed_ = true;

    const double cosEl = std::cos(cEl_);           // overhead -> 0 (centered)
    const double s     = std::sin(cAz_);           // +right
    const double shadow = std::fabs(s) * cosEl;    // 0..1 how shadowed the far ear is

    // --- ITD: delay the FAR ear ---
    const double itd = kMaxItdSec * s * cosEl * sr_; // samples, signed (+ = right source)
    prevDelL_ = delL_; prevDelR_ = delR_;
    delL_ = itd > 0 ? itd : 0.0;    // right source -> left ear (far) delayed
    delR_ = itd < 0 ? -itd : 0.0;

    // --- ILD: far-EAR level drop only (directional). Distance does NOT change
    //     overall loudness — a source stays equally loud as it moves in/out;
    //     distance is conveyed by tone (air absorption below), not volume. ---
    const float farAtten = 1.0f - 0.45f * static_cast<float>(shadow); // down to ~0.55
    prevGainL_ = gainL_; prevGainR_ = gainR_;
    gainL_ = (itd > 0 ? farAtten : 1.0f); // left is far when source is right
    gainR_ = (itd < 0 ? farAtten : 1.0f);

    // --- ALL brightness cues folded into the per-ear one-pole low-pass (no biquad
    //     => no coefficient zipper/crackle while dragging):
    //       * distance  -> far is duller (air absorption)
    //       * FRONT/BACK -> behind is strongly muffled, front is open/bright. This
    //         is THE cue that separates front from back (ITD/ILD are symmetric
    //         front-to-back), so it's made pronounced.
    //       * elevation -> below is duller, at/above ear level is open
    //       * far ear   -> extra head-shadow muffling. ---
    const double airCut    = clampd(19000.0 - (cDist_ - 1.0) * 8000.0, 2500.0, 19000.0);
    const double backness  = (1.0 - std::cos(cAz_)) * 0.5;          // 0 front .. 1 behind
    const double belowness = cEl_ < 0.0 ? (-cEl_ / kPiHalf) : 0.0;  // 0 at/above ear .. 1 straight down
    const double brightMul = (1.0 - 0.80 * backness) * (1.0 - 0.70 * belowness); // behind/below = duller
    const double commonCut = clampd(airCut * brightMul, 1100.0, 19000.0);
    const double shadowCut  = 19000.0 - 16000.0 * shadow;           // far ear head-shadow
    const double cutL = (itd > 0) ? std::min(commonCut, shadowCut) : commonCut;
    const double cutR = (itd < 0) ? std::min(commonCut, shadowCut) : commonCut;
    coefLpL_ = onePole(cutL, sr_);
    coefLpR_ = onePole(cutR, sr_);
}

void Spatializer3D::process(const float* monoIn, float* outL, float* outR, int frames, bool add) {
    if (ring_.empty()) setSampleRate(sr_);
    updateBlockTargets(frames);

    const int n = static_cast<int>(ring_.size());
    const float invF = frames > 0 ? 1.0f / frames : 0.0f;
    for (int i = 0; i < frames; ++i) {
        ring_[writePos_] = monoIn[i];

        const float t = i * invF; // 0..1 across block for click-free interpolation
        const double dL = prevDelL_ + (delL_ - prevDelL_) * t;
        const double dR = prevDelR_ + (delR_ - prevDelR_) * t;
        const float  gL = prevGainL_ + (gainL_ - prevGainL_) * t;
        const float  gR = prevGainR_ + (gainR_ - prevGainR_) * t;

        float sL = readRing(dL);
        float sR = readRing(dR);

        // brightness cues (air / front-back / elevation / head-shadow) — one-pole
        lpL_ += coefLpL_ * (sL - lpL_); sL = lpL_;
        lpR_ += coefLpR_ * (sR - lpR_); sR = lpR_;

        sL *= gL; sR *= gR;

        if (add) { outL[i] += sL; outR[i] += sR; }
        else     { outL[i]  = sL; outR[i]  = sR; }

        if (++writePos_ >= n) writePos_ = 0;
    }
}

} // namespace sg
