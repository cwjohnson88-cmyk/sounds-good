#include "sg/Generators.h"

namespace sg {

// ---- BinauralGenerator ----------------------------------------------------
void BinauralGenerator::setSampleRate(double sr) {
    oscL_.setSampleRate(sr);
    oscR_.setSampleRate(sr);
    gL_.setSampleRate(sr);
    gR_.setSampleRate(sr);
    refresh();
}
void BinauralGenerator::setCarrier(double hz) { carrier_ = hz; refresh(); }
void BinauralGenerator::setBeat(double hz)    { beat_ = hz;    refresh(); }
void BinauralGenerator::setWaveform(Waveform w) {
    oscL_.setWaveform(w);
    oscR_.setWaveform(w);
}
void BinauralGenerator::setChannelGains(float left, float right) {
    gL_.setTarget(left);
    gR_.setTarget(right);
}
void BinauralGenerator::refresh() {
    oscL_.setFrequency(leftFreq());
    oscR_.setFrequency(rightFreq());
}
void BinauralGenerator::render(float* outL, float* outR, int frames) {
    for (int i = 0; i < frames; ++i) {
        outL[i] += oscL_.next() * gL_.next();
        outR[i] += oscR_.next() * gR_.next();
    }
}

// ---- IsochronicGenerator --------------------------------------------------
void IsochronicGenerator::setSampleRate(double sr) {
    sampleRate_ = sr;
    osc_.setSampleRate(sr);
    gain_.setSampleRate(sr);
}
void IsochronicGenerator::setCarrier(double hz) { carrier_ = hz; osc_.setFrequency(hz); }
void IsochronicGenerator::setBeat(double hz)    { beat_ = hz; }
void IsochronicGenerator::setWaveform(Waveform w) { osc_.setWaveform(w); }
void IsochronicGenerator::setGain(float g)      { gain_.setTarget(g); }
void IsochronicGenerator::render(float* outL, float* outR, int frames) {
    // Steady, un-pulsed single tone (mono, speaker-safe). The beat/pulse rate is
    // intentionally NOT applied here — this is a flat tone at the carrier pitch.
    for (int i = 0; i < frames; ++i) {
        const float s = static_cast<float>(osc_.next()) * gain_.next();
        outL[i] += s;
        outR[i] += s;
    }
}

} // namespace sg
