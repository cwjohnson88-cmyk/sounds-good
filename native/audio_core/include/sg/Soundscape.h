// Sounds Good — procedural soundscapes (architecture spec §5.6 / §5.11).
// Synthesized ambiences: Rain (band-limited noise), Ocean (low noise with a slow
// swell), Warm drone (stacked low sines), Raging river (powerful broadband rush
// with a low roar + surges), Babbling brook (calm, gently flowing stream).
// Stereo (decorrelated L/R for width). No samples; pure DSP so it loops forever,
// gapless.
#pragma once
#include "sg/Dsp.h"
#include <cstdint>

namespace sg {

enum class Scape { Rain = 0, Ocean = 1, Drone = 2, RagingRiver = 3, BabblingBrook = 4 };

class Soundscape {
public:
    void setSampleRate(double sr);
    void setScape(Scape s) { scape_ = s; }
    Scape scape() const { return scape_; }

    // Adds the soundscape into outL/outR (does not clear them).
    void render(float* outL, float* outR, int frames);

private:
    // Two independent white-noise streams for stereo width.
    inline float white(uint32_t& s) {
        s ^= s << 13; s ^= s >> 17; s ^= s << 5;
        return static_cast<int32_t>(s) * (1.0f / 2147483648.0f);
    }

    double sr_   = kDefaultSampleRate;
    Scape  scape_ = Scape::Rain;

    uint32_t rngL_ = 0x9E3779B9u, rngR_ = 0x243F6A88u;

    // one-pole filter coefficients (set from cutoffs in setSampleRate)
    float aRainHP_ = 0, aRainLP_ = 0, aOceanLP_ = 0, aDroneLP_ = 0;
    float aRiverHP_ = 0, aRiverLP_ = 0, aRiverSubLP_ = 0;
    float aBrookHP_ = 0, aBrookLP_ = 0;
    // per-channel filter state
    float rainHpL_ = 0, rainHpR_ = 0, rainLpL_ = 0, rainLpR_ = 0;
    float oceanLpL_ = 0, oceanLpR_ = 0;
    float droneLpL_ = 0, droneLpR_ = 0;
    float riverHpL_ = 0, riverHpR_ = 0, riverLpL_ = 0, riverLpR_ = 0, riverSubL_ = 0, riverSubR_ = 0;
    float brookHpL_ = 0, brookHpR_ = 0, brookLpL_ = 0, brookLpR_ = 0, brookLp2L_ = 0, brookLp2R_ = 0;
    double oceanPhase_ = 0.0;
    double riverPhaseA_ = 0.0, riverPhaseB_ = 0.0; // slow surge LFOs
    double brookPhaseA_ = 0.0, brookPhaseB_ = 0.0; // gentle flow LFOs

    Oscillator drone_[4];
};

} // namespace sg
