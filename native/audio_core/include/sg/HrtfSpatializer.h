// Sounds Good — real HRTF binaural placer (architecture spec §5.8 / §11).
// Wraps Steam Audio's binaural effect: a MONO point source -> proper HRTF
// binaural with genuine front/back + above/below (the spectral pinna cues a
// parametric model can't fake). Distance is conveyed by an air-absorption
// low-pass (far = duller), NOT loudness, per the user's preference.
//
// Header is Steam-Audio-free (opaque void* handle) so phonon.h only needs to be
// on the include path for HrtfSpatializer.cpp. One instance per composer layer.
#pragma once
#include <vector>

namespace sg {

class HrtfSpatializer {
public:
    HrtfSpatializer() = default;
    ~HrtfSpatializer();

    // Owns a raw handle -> move-only (copying would double-free). Move is needed
    // because layers live in a std::vector that relocates its elements.
    HrtfSpatializer(const HrtfSpatializer&) = delete;
    HrtfSpatializer& operator=(const HrtfSpatializer&) = delete;
    HrtfSpatializer(HrtfSpatializer&& o) noexcept;
    HrtfSpatializer& operator=(HrtfSpatializer&& o) noexcept;

    void prepare(double sampleRate);          // creates the binaural effect (shared ctx/HRTF)
    bool ready() const { return impl_ != nullptr; }

    // azimuth 0 = front, +right; elevation +pi/2 = above; distance 1 = reference.
    void setPosition(double azimuth, double elevation, double distance);
    void reset();

    // mono in -> binaural; add=true sums into outL/outR (mixing), else overwrites.
    void process(const float* monoIn, float* outL, float* outR, int frames, bool add);

private:
    void*  impl_ = nullptr;          // holds IPLBinauralEffect + SIMD-aligned IPLAudioBuffers
    double sr_ = 48000.0;
    float  dx_ = 0, dy_ = 0, dz_ = -1; // direction unit vector (right-handed, -z = front)
    float  airCoef_ = 1.0f, airLp_ = 0.0f; // distance air-absorption one-pole
    float  distGain_ = 1.0f;           // gentle direct-sound distance taper

    // fixed-frame adapter: Steam Audio processes a fixed block size; the device
    // gives us variable sizes, so we buffer in/out around it.
    std::vector<float> inFifo_, outL_, outR_;
};

} // namespace sg
