// Sounds Good — true time-stretch pitch shift (architecture spec §5.4).
// Retunes audio (432/440/444 + fine cents) WITHOUT changing tempo — the core of
// "Tune Your Own Music". Wraps Signalsmith Stretch (MIT) behind a pimpl so the
// heavy header lives in one .cpp and the backend stays swappable.
#pragma once
#include <memory>

namespace sg {

class PitchShifter {
public:
    PitchShifter();
    ~PitchShifter();

    void prepare(double sampleRate, int channels);

    // Tuning controls. factor = (targetA / 440) * 2^(cents/1200).
    void setTuning(double targetA);  // e.g. 432, 440, 444
    void setCents(double cents);     // fine offset
    void setFactor(double factor);   // direct pitch multiplier (1.0 = unchanged)
    double factor() const { return factor_; }

    int  latencySamples() const;
    void reset();

    // Pitch-shift `frames` per channel, constant tempo (output length == input).
    // in/out are arrays of `channels` pointers, each `frames` long.
    void process(const float* const* in, float* const* out, int frames);

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
    double targetA_ = 440.0;
    double cents_   = 0.0;
    double factor_  = 1.0;
    void applyFactor();
};

} // namespace sg
