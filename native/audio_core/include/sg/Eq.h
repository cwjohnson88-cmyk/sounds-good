// Sounds Good — parametric EQ (architecture spec §4 / §5.4).
// A chain of biquad filters (RBJ cookbook): low-shelf, peaking bands, high-shelf.
// Used to shape imported music in "Tune Your Own Music"; reusable elsewhere.
#pragma once
#include "sg/Dsp.h"
#include <cmath>

namespace sg {

// One biquad section, Transposed Direct Form II. 0 dB == exact passthrough.
class Biquad {
public:
    enum Type { Peaking, LowShelf, HighShelf };

    void setSampleRate(double sr) { sr_ = sr; }
    void reset() { z1_ = z2_ = 0.0; }

    void set(Type type, double freq, double q, double gainDb) {
        const double A     = std::pow(10.0, gainDb / 40.0);
        const double w0    = kTwoPi * freq / sr_;
        const double cw    = std::cos(w0);
        const double sw    = std::sin(w0);
        const double alpha = sw / (2.0 * q);
        const double sqA   = std::sqrt(A);
        double b0, b1, b2, a0, a1, a2;
        switch (type) {
            case Peaking:
                b0 = 1 + alpha * A; b1 = -2 * cw; b2 = 1 - alpha * A;
                a0 = 1 + alpha / A; a1 = -2 * cw; a2 = 1 - alpha / A;
                break;
            case LowShelf:
                b0 =     A * ((A + 1) - (A - 1) * cw + 2 * sqA * alpha);
                b1 = 2 * A * ((A - 1) - (A + 1) * cw);
                b2 =     A * ((A + 1) - (A - 1) * cw - 2 * sqA * alpha);
                a0 =         (A + 1) + (A - 1) * cw + 2 * sqA * alpha;
                a1 =    -2 * ((A - 1) + (A + 1) * cw);
                a2 =         (A + 1) + (A - 1) * cw - 2 * sqA * alpha;
                break;
            case HighShelf:
                b0 =      A * ((A + 1) + (A - 1) * cw + 2 * sqA * alpha);
                b1 = -2 * A * ((A - 1) + (A + 1) * cw);
                b2 =      A * ((A + 1) + (A - 1) * cw - 2 * sqA * alpha);
                a0 =          (A + 1) - (A - 1) * cw + 2 * sqA * alpha;
                a1 =      2 * ((A - 1) - (A + 1) * cw);
                a2 =          (A + 1) - (A - 1) * cw - 2 * sqA * alpha;
                break;
            default:
                b0 = 1; b1 = 0; b2 = 0; a0 = 1; a1 = 0; a2 = 0;
        }
        b0_ = b0 / a0; b1_ = b1 / a0; b2_ = b2 / a0;
        a1_ = a1 / a0; a2_ = a2 / a0;
    }

    inline float process(float x) {
        const double y = b0_ * x + z1_;
        z1_ = b1_ * x - a1_ * y + z2_;
        z2_ = b2_ * x - a2_ * y;
        return static_cast<float>(y);
    }

private:
    double sr_ = kDefaultSampleRate;
    double b0_ = 1, b1_ = 0, b2_ = 0, a1_ = 0, a2_ = 0;
    double z1_ = 0, z2_ = 0;
};

// 6-band parametric EQ (matches the prototype's bands), stereo.
class ParametricEq {
public:
    static constexpr int kNumBands = 6;

    void setSampleRate(double sr);
    void setBandGain(int index, double gainDb); // dB, recomputes that band
    void setGains(const float* dB, int n);
    void reset();
    int numBands() const { return kNumBands; }
    double bandFreq(int index) const;

    void process(float* left, float* right, int frames); // in-place chain

private:
    void recompute(int index);
    double  sr_ = kDefaultSampleRate;
    double  gains_[kNumBands] = {0, 0, 0, 0, 0, 0};
    Biquad  l_[kNumBands], r_[kNumBands];
};

} // namespace sg
