#include "sg/Reverb.h"
#include <cmath>
#include <algorithm>

namespace sg {

// Classic Freeverb tunings (samples @ 44.1 kHz), scaled to the actual rate.
static const int kComb[8]  = {1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617};
static const int kAll[4]   = {556, 441, 341, 225};
static const int kStereo   = 23; // right-channel offset for L/R decorrelation
static const float kInGain = 0.015f;

static int scaled(int base, double sr) { return std::max(1, static_cast<int>(base * (sr / 44100.0))); }

void Reverb::setSampleRate(double sr) {
    sr_ = sr;
    for (int i = 0; i < kNumComb; ++i) {
        combL_[i].buf.assign(static_cast<size_t>(scaled(kComb[i], sr)), 0.0f);
        combR_[i].buf.assign(static_cast<size_t>(scaled(kComb[i] + kStereo, sr)), 0.0f);
        combL_[i].idx = combR_[i].idx = 0; combL_[i].store = combR_[i].store = 0.0f;
    }
    for (int i = 0; i < kNumAll; ++i) {
        allL_[i].buf.assign(static_cast<size_t>(scaled(kAll[i], sr)), 0.0f);
        allR_[i].buf.assign(static_cast<size_t>(scaled(kAll[i] + kStereo, sr)), 0.0f);
        allL_[i].idx = allR_[i].idx = 0;
    }
    preLen_ = std::max(1, static_cast<int>(0.018 * sr)); // ~18 ms pre-delay
    pre_.assign(static_cast<size_t>(preLen_) + 1, 0.0f);
    preIdx_ = 0;
    applyParams();
}

void Reverb::applyParams() {
    const float fb = roomSize_ * 0.28f + 0.7f; // ~0.7..0.98
    const float d1 = damp_ * 0.4f;
    for (int i = 0; i < kNumComb; ++i) {
        combL_[i].feedback = combR_[i].feedback = fb;
        combL_[i].damp1 = combR_[i].damp1 = d1;
        combL_[i].damp2 = combR_[i].damp2 = 1.0f - d1;
    }
}

void Reverb::setRoomSize(float v) { roomSize_ = std::min(1.0f, std::max(0.0f, v)); applyParams(); }
void Reverb::setDamping(float v)  { damp_ = std::min(1.0f, std::max(0.0f, v)); applyParams(); }

void Reverb::reset() {
    for (int i = 0; i < kNumComb; ++i) {
        std::fill(combL_[i].buf.begin(), combL_[i].buf.end(), 0.0f);
        std::fill(combR_[i].buf.begin(), combR_[i].buf.end(), 0.0f);
        combL_[i].store = combR_[i].store = 0.0f;
    }
    for (int i = 0; i < kNumAll; ++i) {
        std::fill(allL_[i].buf.begin(), allL_[i].buf.end(), 0.0f);
        std::fill(allR_[i].buf.begin(), allR_[i].buf.end(), 0.0f);
    }
    std::fill(pre_.begin(), pre_.end(), 0.0f); preIdx_ = 0;
}

void Reverb::processAdd(const float* in, float* outL, float* outR, int frames, float wet) {
    if (wet <= 0.0f) return;
    const int psz = static_cast<int>(pre_.size());
    for (int i = 0; i < frames; ++i) {
        // pre-delay: feed the room a few ms late so the dry transient lands first
        pre_[static_cast<size_t>(preIdx_)] = in[i];
        int rd = preIdx_ - preLen_; if (rd < 0) rd += psz;
        const float x = pre_[static_cast<size_t>(rd)] * kInGain;
        if (++preIdx_ >= psz) preIdx_ = 0;
        float wl = 0.0f, wr = 0.0f;
        for (int c = 0; c < kNumComb; ++c) { wl += combL_[c].process(x); wr += combR_[c].process(x); }
        for (int a = 0; a < kNumAll; ++a) { wl = allL_[a].process(wl); wr = allR_[a].process(wr); }
        outL[i] += wl * wet;
        outR[i] += wr * wet;
    }
}

} // namespace sg
