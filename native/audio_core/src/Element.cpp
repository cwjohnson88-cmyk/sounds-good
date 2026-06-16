#include "sg/Element.h"
#include <cmath>
#include <algorithm>

namespace sg {

// Major-pentatonic ratios for the "pitched" elements (chimes/harp) — always
// pleasant in any combination.
static const double kScale[6] = {1.0, 1.125, 1.25, 1.5, 1.6667, 2.0};

void Element::setSampleRate(double sr) { sr_ = sr; setKind(kind_); }

void Element::setKind(int kind) {
    kind_ = std::min(static_cast<int>(kNumKinds) - 1, std::max(0, kind));
    // sensible defaults, then override per kind
    nPartials_ = 1; ratio_[0] = 1; pamp_[0] = 1; for (int i = 1; i < 4; ++i) { ratio_[i] = 0; pamp_[i] = 0; }
    sustained_ = false; interval_ = 0.6; jitter_ = 0.0; attack_ = 0.003; decay_ = 0.3;
    vibRate_ = 0; vibDepth_ = 0; noiseMix_ = 0; pitched_ = false; pitchDrop_ = 0.0; baseFreq_ = 110.0;

    switch (kind_) {
        case Heartbeat:
            baseFreq_ = 55.0; attack_ = 0.004; decay_ = 0.16; pitchDrop_ = 0.7; interval_ = 0.5;
            break;
        case SoftDrum:
            baseFreq_ = 90.0; nPartials_ = 2; ratio_[0] = 1; ratio_[1] = 1.7; pamp_[0] = 1.0f; pamp_[1] = 0.35f;
            attack_ = 0.003; decay_ = 0.28; pitchDrop_ = 0.45; interval_ = 0.62; jitter_ = 0.05;
            break;
        case Flute:
            baseFreq_ = 440.0; nPartials_ = 2; ratio_[0] = 1; ratio_[1] = 2.0; pamp_[0] = 1.0f; pamp_[1] = 0.18f;
            sustained_ = true; attack_ = 0.16; vibRate_ = 5.0f; vibDepth_ = 0.006f; noiseMix_ = 0.05f;
            break;
        case Bell:
            baseFreq_ = 440.0; nPartials_ = 4; ratio_[0] = 1; ratio_[1] = 2.76; ratio_[2] = 5.40; ratio_[3] = 8.93;
            pamp_[0] = 1.0f; pamp_[1] = 0.6f; pamp_[2] = 0.35f; pamp_[3] = 0.2f;
            attack_ = 0.002; decay_ = 2.6; interval_ = 5.0; jitter_ = 0.25; pitched_ = true;
            break;
        case WindChimes:
            baseFreq_ = 880.0; nPartials_ = 3; ratio_[0] = 1; ratio_[1] = 2.76; ratio_[2] = 5.40;
            pamp_[0] = 0.9f; pamp_[1] = 0.4f; pamp_[2] = 0.22f;
            attack_ = 0.002; decay_ = 1.7; interval_ = 1.1; jitter_ = 0.7; pitched_ = true;
            break;
        case SingingBowl:
            baseFreq_ = 220.0; nPartials_ = 3; ratio_[0] = 1.0; ratio_[1] = 2.003; ratio_[2] = 2.70;
            pamp_[0] = 1.0f; pamp_[1] = 0.5f; pamp_[2] = 0.3f;
            sustained_ = true; attack_ = 0.5;
            break;
        case Harp:
            baseFreq_ = 220.0; nPartials_ = 2; ratio_[0] = 1; ratio_[1] = 2.0; pamp_[0] = 1.0f; pamp_[1] = 0.3f;
            attack_ = 0.003; decay_ = 1.1; interval_ = 1.0; jitter_ = 0.35; pitched_ = true;
            break;
        case WoodBlock:
            baseFreq_ = 900.0; nPartials_ = 2; ratio_[0] = 1; ratio_[1] = 2.1; pamp_[0] = 1.0f; pamp_[1] = 0.4f;
            attack_ = 0.001; decay_ = 0.07; interval_ = 0.7; jitter_ = 0.1;
            break;
        default: break;
    }
    reset();
}

void Element::reset() {
    for (int i = 0; i < 4; ++i) phase_[i] = 0.0;
    env_ = 0.0; inAttack_ = false; vibPhase_ = 0.0; pdrop_ = 0.0; beat_ = 0;
    noteFreq_ = baseFreq_;
    timer_ = 0.0;            // trigger immediately on first render
    if (sustained_) trigger(); // attack once and sustain
}

void Element::trigger() {
    noteFreq_ = pitched_ ? baseFreq_ * kScale[static_cast<int>((noise() * 0.5f + 0.5f) * 6) % 6] : baseFreq_;
    env_ = 0.0; inAttack_ = true;
    pdrop_ = pitchDrop_;
    attackInc_ = 1.0 / std::max(1.0, attack_ * sr_);
    decayCoef_ = std::exp(-1.0 / std::max(1.0, decay_ * sr_));

    double iv = interval_ * (1.0 + jitter_ * (noise() * 0.5));
    if (kind_ == Heartbeat) {           // lub-dub: a quick second, weaker beat
        iv = (beat_ % 2 == 0) ? 0.20 : (interval_ * 2.0 - 0.20);
        env_ = 0.0;                      // (amplitude weighting applied in render via beat_)
    }
    timer_ = iv;
}

void Element::render(float* out, int frames) {
    const double pitchDropCoef = std::exp(-1.0 / (0.030 * sr_)); // ~30ms pitch drop
    for (int i = 0; i < frames; ++i) {
        if (!sustained_) {
            timer_ -= 1.0 / sr_;
            if (timer_ <= 0.0) { ++beat_; trigger(); }
        }
        // envelope
        if (inAttack_) { env_ += attackInc_; if (env_ >= 1.0) { env_ = 1.0; inAttack_ = false; } }
        else if (!sustained_) { env_ *= decayCoef_; }

        // pitch (drum drop + flute vibrato)
        double f = noteFreq_;
        if (pdrop_ > 0.0001) { f *= (1.0 + pdrop_); pdrop_ *= pitchDropCoef; }
        if (vibDepth_ > 0.0f) {
            vibPhase_ += vibRate_ / sr_; if (vibPhase_ >= 1.0) vibPhase_ -= 1.0;
            f *= (1.0 + vibDepth_ * std::sin(kTwoPi * vibPhase_));
        }

        float s = 0.0f;
        for (int k = 0; k < nPartials_; ++k) {
            phase_[k] += f * ratio_[k] / sr_;
            if (phase_[k] >= 1.0) phase_[k] -= std::floor(phase_[k]);
            s += static_cast<float>(std::sin(kTwoPi * phase_[k])) * pamp_[k];
        }
        s *= 0.5f; // headroom across partials

        if (noiseMix_ > 0.0f) s += noise() * noiseMix_ * 0.5f; // breath

        float amp = static_cast<float>(env_);
        if (kind_ == Heartbeat && (beat_ % 2 == 1)) amp *= 0.55f; // softer "dub"
        if (sustained_) amp *= (0.85f + 0.15f * static_cast<float>(std::sin(kTwoPi * (vibPhase_ + 0.0)))); // gentle life

        out[i] = s * amp;
    }
}

} // namespace sg
