// Sounds Good — tone generators (architecture spec §4).
//   BinauralGenerator  : independent L/R tones; beat = |L - R|; needs headphones.
//   IsochronicGenerator: single tone gated at the beat rate; works on speakers.
// Both map directly onto the Frequency Playground prototype
// (docs/prototypes/frequency-playground.html).
#pragma once
#include "sg/Dsp.h"

namespace sg {

// Binaural: two oscillators, one per ear. The brain perceives the difference.
//   leftFreq  = max(20, carrier - beat/2)
//   rightFreq = carrier + beat/2
class BinauralGenerator {
public:
    BinauralGenerator() {
        gL_.snapTo(0.5f); gR_.snapTo(0.5f);
        gL_.setTimeMs(8.0); gR_.setTimeMs(8.0);
    }
    void setSampleRate(double sr);
    void setCarrier(double hz);
    void setBeat(double hz);
    void setWaveform(Waveform w);
    void setChannelGains(float left, float right); // 0..1 each

    double carrier() const   { return carrier_; }
    double beat() const      { return beat_; }       // == |L - R|
    // Floor at 0.1 Hz, not 20 Hz: the Tuner can dial carriers down into the
    // sub-audible range, and clamping the left ear to 20 Hz there would break
    // the beat (L and R would no longer differ by the requested amount).
    double leftFreq() const  { return std::max(0.1, carrier_ - beat_ * 0.5); }
    double rightFreq() const { return carrier_ + beat_ * 0.5; }

    // Adds this generator's output into outL/outR (does not clear them).
    void render(float* outL, float* outR, int frames);

private:
    void refresh();
    Oscillator    oscL_, oscR_;
    double        carrier_ = 200.0;
    double        beat_    = 10.0;
    SmoothedValue gL_, gR_; // per-channel level, smoothed to avoid clicks
};

// Isochronic / monaural: one tone, amplitude-gated at the beat rate with a
// raised-cosine gate (gate = 0.5 - 0.5*cos), which avoids the clicks a hard gate
// would make. Output is identical on both channels, so it works on speakers.
class IsochronicGenerator {
public:
    IsochronicGenerator() { gain_.snapTo(0.5f); gain_.setTimeMs(8.0); }
    void setSampleRate(double sr);
    void setCarrier(double hz);
    void setBeat(double hz);     // pulse rate
    void setWaveform(Waveform w);
    void setGain(float g);       // 0..1

    double carrier() const { return carrier_; }
    double beat() const    { return beat_; }

    void render(float* outL, float* outR, int frames);

private:
    Oscillator    osc_;
    double        sampleRate_ = kDefaultSampleRate;
    double        carrier_    = 200.0;
    double        beat_       = 10.0;
    double        gatePhase_  = 0.0; // [0,1)
    SmoothedValue gain_;            // smoothed to avoid clicks
};

} // namespace sg
