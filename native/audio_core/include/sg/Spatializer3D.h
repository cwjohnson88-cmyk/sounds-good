// Sounds Good — full-sphere 3D binaural placer (architecture spec §5.8 / §5.12).
// Places a MONO point source anywhere around the listener's head: azimuth (the
// horizontal circle), elevation (above/below), and distance (near/far). Built
// for the meditation composer, where each element (drum, bell, chant, ...) is an
// independent positioned object. Headphones only.
//
// Parametric binaural model (not measured HRTF), chosen so it is cheap enough to
// run many sources at once on a phone and needs no data files:
//   * azimuth  -> interaural time difference (delay) + interaural level
//                 difference + far-ear head-shadow low-pass
//   * elevation-> spectral cue: pinna brightens sources from above, dulls those
//                 from below (high-shelf that tracks elevation), and elevation
//                 reduces the left/right time/level split (overhead ~ centered)
//   * distance -> gain attenuation + air-absorption low-pass (far = duller)
// Geometry is smoothed at block rate and interpolated per sample, so click/drag
// moves in the UI glide click-free. The same interface can later be backed by
// convolved HRTF (spec §11).
#pragma once
#include "sg/Dsp.h"
#include <vector>

namespace sg {

class Spatializer3D {
public:
    void setSampleRate(double sr);
    void reset();

    // Geometry. azimuth: 0 = front, +right, range -pi..pi. elevation: 0 = ear
    // level, +pi/2 = directly above, -pi/2 = below. distance: normalized, 1 =
    // reference radius, <1 nearer (louder), >1 farther (quieter, duller).
    void setPosition(double azimuth, double elevation, double distance);
    void setGlideMs(double ms) { glideMs_ = ms; }

    // Renders `frames` of the mono source into outL/outR. add=true sums into the
    // buffers (mixing several sources); add=false overwrites.
    void process(const float* monoIn, float* outL, float* outR, int frames, bool add);

private:
    void   updateBlockTargets(int frames);
    inline float readRing(double delaySamples) const;

    double sr_ = kDefaultSampleRate;
    double glideMs_ = 60.0;
    bool   primed_  = false;

    // target geometry (set by setPosition) and block-smoothed "current" geometry
    double tAz_ = 0, tEl_ = 0, tDist_ = 1.0;
    double cAz_ = 0, cEl_ = 0, cDist_ = 1.0;

    // ITD delay line (mono)
    std::vector<float> ring_;
    int    writePos_ = 0;

    // per-block derived targets (interpolated per sample from prev_*)
    double delL_ = 0, delR_ = 0;     // ear delays in samples
    float  gainL_ = 1, gainR_ = 1;   // ILD * distance, per ear
    double prevDelL_ = 0, prevDelR_ = 0;
    float  prevGainL_ = 1, prevGainR_ = 1;

    // per-ear one-pole low-pass carrying ALL brightness cues (air absorption +
    // front/back + above/below + far-ear head-shadow). A one-pole's coefficient
    // can glide every block with no zipper/crackle, unlike a recomputed biquad.
    float lpL_ = 0, lpR_ = 0;
    float coefLpL_ = 1, coefLpR_ = 1; // one-pole coefficients (1 = open/bypass)
};

} // namespace sg
