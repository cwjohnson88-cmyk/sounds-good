#include "sg/PitchShifter.h"
#include "signalsmith-stretch.h"
#include <cmath>

namespace sg {

struct PitchShifter::Impl {
    signalsmith::stretch::SignalsmithStretch<float> stretch;
};

PitchShifter::PitchShifter() : impl_(std::make_unique<Impl>()) {}
PitchShifter::~PitchShifter() = default;

void PitchShifter::prepare(double sampleRate, int channels) {
    impl_->stretch.presetDefault(channels, static_cast<float>(sampleRate));
    applyFactor();
}

void PitchShifter::setTuning(double targetA) { targetA_ = targetA; applyFactor(); }
void PitchShifter::setCents(double cents)    { cents_ = cents; applyFactor(); }

void PitchShifter::setFactor(double factor) {
    factor_ = factor;
    impl_->stretch.setTransposeFactor(static_cast<float>(factor_));
}

void PitchShifter::applyFactor() {
    factor_ = (targetA_ / 440.0) * std::pow(2.0, cents_ / 1200.0);
    impl_->stretch.setTransposeFactor(static_cast<float>(factor_));
}

int  PitchShifter::latencySamples() const { return impl_->stretch.outputLatency(); }
void PitchShifter::reset()                { impl_->stretch.reset(); }

void PitchShifter::process(const float* const* in, float* const* out, int frames) {
    impl_->stretch.process(in, frames, out, frames);
}

} // namespace sg
