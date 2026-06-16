#include "sg/Eq.h"

namespace sg {

struct BandDef { double freq; Biquad::Type type; double q; };

// Band layout from the Tune-Your-Music prototype.
static const BandDef kBands[ParametricEq::kNumBands] = {
    {   60.0, Biquad::LowShelf,  0.707},
    {  200.0, Biquad::Peaking,   1.0  },
    {  600.0, Biquad::Peaking,   1.0  },
    { 2000.0, Biquad::Peaking,   1.0  },
    { 6000.0, Biquad::Peaking,   1.2  },
    {12000.0, Biquad::HighShelf, 0.707},
};

void ParametricEq::setSampleRate(double sr) {
    sr_ = sr;
    for (int i = 0; i < kNumBands; ++i) {
        l_[i].setSampleRate(sr);
        r_[i].setSampleRate(sr);
        recompute(i);
    }
}

void ParametricEq::recompute(int i) {
    l_[i].set(kBands[i].type, kBands[i].freq, kBands[i].q, gains_[i]);
    r_[i].set(kBands[i].type, kBands[i].freq, kBands[i].q, gains_[i]);
}

void ParametricEq::setBandGain(int index, double gainDb) {
    if (index < 0 || index >= kNumBands) return;
    gains_[index] = gainDb;
    recompute(index);
}

void ParametricEq::setGains(const float* dB, int n) {
    for (int i = 0; i < n && i < kNumBands; ++i) { gains_[i] = dB[i]; recompute(i); }
}

void ParametricEq::reset() {
    for (int i = 0; i < kNumBands; ++i) { l_[i].reset(); r_[i].reset(); }
}

double ParametricEq::bandFreq(int index) const {
    return (index >= 0 && index < kNumBands) ? kBands[index].freq : 0.0;
}

void ParametricEq::process(float* left, float* right, int frames) {
    for (int i = 0; i < frames; ++i) {
        float l = left[i], r = right[i];
        for (int b = 0; b < kNumBands; ++b) { l = l_[b].process(l); r = r_[b].process(r); }
        left[i] = l;
        right[i] = r;
    }
}

} // namespace sg
