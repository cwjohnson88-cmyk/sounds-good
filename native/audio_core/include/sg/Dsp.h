// Sounds Good — shared C++ audio core
// Foundational DSP primitives. Header-only, no platform dependencies, float math.
// These are the building blocks every module reuses (architecture spec §4).
#pragma once
#include <cmath>
#include <algorithm>

namespace sg {

constexpr double kTwoPi = 6.283185307179586476925286766559;
constexpr double kDefaultSampleRate = 48000.0;

enum class Waveform { Sine = 0, Triangle = 1, Square = 2, Sawtooth = 3 };

// ---------------------------------------------------------------------------
// Oscillator — sample-accurate phase, normalized to [0,1).
// Naive (not band-limited): fine for the low-frequency tone generation this app
// does. If we later generate high carriers with square/saw, revisit with PolyBLEP.
// ---------------------------------------------------------------------------
class Oscillator {
public:
    void  setSampleRate(double sr) { sampleRate_ = sr; refreshLimit(); }
    void  setFrequency(double hz)  { freq_ = hz; refreshLimit(); }
    void  setWaveform(Waveform w)  { wave_ = w; }
    void  reset()                  { phase_ = 0.0; }
    double frequency() const       { return freq_; }

    // Highest frequency this sample rate can actually carry (Nyquist).
    double ceilingHz() const { return sampleRate_ * 0.5; }
    // True when the requested frequency is above what the device can reproduce,
    // so the oscillator is muted rather than emitting an aliased (wrong) tone.
    bool aboveCeiling() const { return limit_ <= 0.0f; }

    inline float next() {
        const double v = shape(phase_);
        phase_ += freq_ / sampleRate_;
        if (phase_ >= 1.0) phase_ -= std::floor(phase_);
        else if (phase_ < 0.0) phase_ -= std::floor(phase_);
        return static_cast<float>(v) * limit_;
    }

private:
    // Anti-alias guard. Sampling can only represent frequencies below Nyquist
    // (sampleRate/2). Past that, the naive phase accumulator FOLDS the tone back
    // down: ask for 30 kHz at 48 kHz and you get 18 kHz — a different note than
    // the one the user dialed. So we fade the output out just under Nyquist and
    // mute at/above it. The taper band (0.48–0.5 x sr, i.e. 23.0–24.0 kHz at
    // 48 k) is kept narrow so the whole dial — which now stops AT Nyquist — is
    // live, and it sits far above human hearing, so the fade costs nothing
    // audible while still avoiding the click a hard cutoff would make on a sweep.
    inline void refreshLimit() {
        const double f = std::fabs(freq_);
        const double fadeFrom = sampleRate_ * 0.48, fadeTo = sampleRate_ * 0.5;
        if (f <= fadeFrom)     limit_ = 1.0f;
        else if (f >= fadeTo)  limit_ = 0.0f;
        else                   limit_ = static_cast<float>((fadeTo - f) / (fadeTo - fadeFrom));
    }

    inline double shape(double p) const {
        switch (wave_) {
            case Waveform::Sine:     return std::sin(kTwoPi * p);
            case Waveform::Triangle: return 2.0 * std::fabs(2.0 * (p - std::floor(p + 0.5))) - 1.0;
            case Waveform::Square:   return p < 0.5 ? 1.0 : -1.0;
            case Waveform::Sawtooth: return 2.0 * p - 1.0;
        }
        return 0.0;
    }
    double   sampleRate_ = kDefaultSampleRate;
    double   freq_       = 440.0;
    double   phase_      = 0.0;
    float    limit_      = 1.0f; // Nyquist guard gain (see refreshLimit)
    Waveform wave_       = Waveform::Sine;
};

// ---------------------------------------------------------------------------
// Tuning math (spec §4): cents = 1200 * log2(target / ref).
//   432 Hz -> -31.77 cents,  444 Hz -> +15.67 cents (vs A=440).
// The native build uses true time-stretch (SoundTouch) for retuning audio; this
// is the exact cents/ratio math the tuning UI and the pitch engine both rely on.
// ---------------------------------------------------------------------------
inline double centsFromA(double targetA, double refA = 440.0) {
    return 1200.0 * std::log2(targetA / refA);
}
inline double ratioFromCents(double cents) {
    return std::pow(2.0, cents / 1200.0);
}

// ---------------------------------------------------------------------------
// Volume scale 1..11 (spec §7). 10 = unity; 11 = a genuine boost past unity,
// made safe by the master SoftLimiter so it sounds fuller, not clipped.
// ---------------------------------------------------------------------------
inline float volumeGain(int level) {
    if (level <= 10) return static_cast<float>(level) / 10.0f;
    return 1.0f + static_cast<float>(level - 10) * 0.35f; // 11 -> 1.35
}

// ---------------------------------------------------------------------------
// SoftLimiter — master soft limiter (spec §4). tanh soft-knee: smoothly bounds
// the signal to +/- ceiling so volume 11 pushes loud without harsh clipping.
// Near-linear for small signals; |out| < ceiling for any input.
// ---------------------------------------------------------------------------
class SoftLimiter {
public:
    explicit SoftLimiter(float ceiling = 0.98f) : ceiling_(ceiling) {}
    void setCeiling(float c) { ceiling_ = c; }
    float ceiling() const    { return ceiling_; }
    inline float process(float x) const {
        return ceiling_ * std::tanh(x / ceiling_);
    }
private:
    float ceiling_;
};

// ---------------------------------------------------------------------------
// SmoothedValue — one-pole parameter smoother. Ramps current -> target over a
// short time constant so gain/level changes don't step (which causes clicks /
// zipper noise). Also used for click-free start/stop fades.
// ---------------------------------------------------------------------------
class SmoothedValue {
public:
    void setSampleRate(double sr) { sr_ = sr; updateCoeff(); }
    void setTimeMs(double ms)     { timeMs_ = ms; updateCoeff(); }
    void setTarget(float t)       { target_ = t; }
    void snapTo(float v)          { current_ = target_ = v; }
    float target() const          { return target_; }
    float current() const         { return current_; }
    // True once the ramp has effectively reached its target, so callers can skip
    // the extra work a transition needs (e.g. rendering two generators at once).
    bool  settled(float eps = 1e-4f) const { return std::fabs(target_ - current_) <= eps; }
    inline float next() {
        current_ += (target_ - current_) * coeff_;
        return current_;
    }
private:
    void updateCoeff() {
        const double n = timeMs_ * 0.001 * sr_; // samples in the time constant
        coeff_ = (n > 0.0) ? static_cast<float>(1.0 - std::exp(-1.0 / n)) : 1.0f;
    }
    double sr_     = kDefaultSampleRate;
    double timeMs_ = 8.0;
    float  coeff_  = 1.0f;
    float  current_ = 0.0f;
    float  target_  = 0.0f;
};

} // namespace sg
