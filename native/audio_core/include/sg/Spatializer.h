// Sounds Good — spatial / "8D" audio layer (architecture spec §5.8).
// A binaural panner that positions the (summed-to-mono) signal around the
// listener and can slowly orbit it — the effect popularly called "8D audio".
// Headphones only. Toggleable, with a click-free wet/dry crossfade so it can be
// turned on/off during playback.
//
// This is a pragmatic binaural model (interaural time + level differences +
// far-ear head-shadow low-pass), not full measured HRTF. It gives a clear
// around-the-head orbit now; a future upgrade can swap in true HRTF (e.g. Steam
// Audio) behind the same interface. See spec §11.
#pragma once
#include "sg/Dsp.h"
#include <vector>

namespace sg {

class Spatializer {
public:
    void setSampleRate(double sr);
    void setEnabled(bool on);          // wet target 1/0 (smoothed)
    void setMovement(float rate0to1);  // orbit speed; 0 = hold current position
    void setAzimuth(double radians);   // manual position (used when movement == 0)
    void reset();

    // In place: treats outL/outR as the source, replaces with the spatialized
    // mix according to the current wet level (wet==0 is exact passthrough).
    void process(float* outL, float* outR, int frames);

private:
    float readFrac(double delaySamples) const; // fractional read from the ring

    double             sr_       = kDefaultSampleRate;
    std::vector<float> ring_;                 // mono delay line for ITD
    int                writePos_ = 0;
    double             azimuth_  = 0.0;       // radians
    float              movement_ = 0.3f;      // 0..1
    SmoothedValue      wet_;                   // 0..1 dry/wet
    float              lpL_ = 0.0f, lpR_ = 0.0f; // far-ear head-shadow LP state
};

} // namespace sg
