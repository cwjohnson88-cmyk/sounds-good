// Sounds Good — built-in "instrument" elements for the meditation composer
// (architecture spec §5.12: synth elements — drum, flute, bell, bowl, ...).
// Each is a small synthesized voice the user can add as a layer to play with,
// fully offline (no sample assets). Mono point source -> can be 3D-placed.
#pragma once
#include "sg/Dsp.h"
#include <cstdint>

namespace sg {

class Element {
public:
    enum Kind {
        Heartbeat = 0, SoftDrum = 1, Flute = 2, Bell = 3,
        WindChimes = 4, SingingBowl = 5, Harp = 6, WoodBlock = 7,
        kNumKinds = 8
    };

    void setSampleRate(double sr);
    void setKind(int kind);
    void reset();

    // Writes `frames` mono samples (overwrites out).
    void render(float* out, int frames);

private:
    inline float noise() {
        rng_ ^= rng_ << 13; rng_ ^= rng_ >> 17; rng_ ^= rng_ << 5;
        return static_cast<int32_t>(rng_) * (1.0f / 2147483648.0f);
    }
    void trigger();

    double sr_ = kDefaultSampleRate;
    int    kind_ = SoftDrum;

    // voice config (filled from a table per kind)
    double baseFreq_ = 110.0;
    int    nPartials_ = 1;
    double ratio_[4] = {1, 0, 0, 0};
    float  pamp_[4]  = {1, 0, 0, 0};
    bool   sustained_ = false;     // true = drone-like (flute/bowl)
    double interval_ = 0.6;        // retrigger seconds (struck/pulsed)
    double jitter_ = 0.0;          // random interval variation 0..1
    double attack_ = 0.002, decay_ = 0.3; // seconds
    float  vibRate_ = 0.0f, vibDepth_ = 0.0f; // pitch vibrato (flute)
    float  noiseMix_ = 0.0f;       // breath/shaker noise
    bool   pitched_ = false;       // pick a scale note each trigger
    double pitchDrop_ = 0.0;       // struck pitch envelope (drum)

    // runtime state
    double phase_[4] = {0, 0, 0, 0};
    double noteFreq_ = 110.0;
    double env_ = 0.0;             // amplitude envelope
    double attackInc_ = 1.0;       // per-sample attack rise
    double decayCoef_ = 0.999;     // per-sample decay multiply
    bool   inAttack_ = false;
    double timer_ = 0.0;           // seconds until next trigger
    double vibPhase_ = 0.0;
    double pdrop_ = 0.0;           // current pitch-drop amount
    int    beat_ = 0;              // for heartbeat lub-dub
    uint32_t rng_ = 0x1234567u;
};

} // namespace sg
