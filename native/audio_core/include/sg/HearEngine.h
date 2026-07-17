// Sounds Good — shared C++ audio core
// HearEngine — live "Sound Amplifier": microphone -> clean-up -> EQ -> boost ->
// limiter -> earbuds, continuously (full-duplex device). Lets the phone act as
// an ambient sound booster through the user's earbuds (quiet lectures, TV at
// low volume, conversation across the room).
//
// Chain per block:
//   mic (mono) -> rumble high-pass (~100 Hz) -> optional noise gate ->
//   boost gain (0..11 -> 0..+33 dB, smoothed) * L/R balance ->
//   6-band ParametricEq (clarity shaping) -> SoftLimiter (hard safety ceiling)
//
// SAFETY: the limiter is not optional — a sudden loud sound near the mic must
// never slam the user's ears. Everything upstream can boost; the limiter caps.
//
// NOTE: headphones/earbuds required in practice — speaker output would feed
// back into the mic (howl). The UI carries that warning.
#pragma once
#include <mutex>
#include <vector>
#include "Dsp.h"
#include "Eq.h"

namespace sg {

class HearEngine {
public:
    explicit HearEngine(double sampleRate = kDefaultSampleRate);
    ~HearEngine();

    bool start();                 // open the duplex (mic+playback) device
    void stop();
    bool isRunning() const { return running_; }

    void setBoost(int level);     // 0..11 -> level*3 dB gain (0 = unity)
    void setBalance(float bal);   // -1 = left only .. 0 = both .. +1 = right only
    void setEqBand(int band, float dB);
    void setGate(bool on);

    // The full processing chain, block-level. Public so tests can verify the
    // gain/balance/limiter behavior offline without a live device.
    void processBlock(const float* monoIn, float* L, float* R, int frames);

    // Duplex device callback entry: mono capture in, interleaved stereo out.
    void renderDuplex(const float* in, float* interleavedOut, int frames);

private:
    double sr_;
    bool running_ = false;
    void* device_ = nullptr;      // ma_device*, opaque here

    std::mutex mtx_;
    SmoothedValue boost_;         // linear gain, smoothed (no zipper)
    SmoothedValue gainL_, gainR_; // balance
    ParametricEq eq_;
    SoftLimiter limiter_{0.9f};   // slightly conservative ceiling for ears

    // rumble high-pass state (one-pole, ~100 Hz)
    bool  rumbleOn_ = true;
    float rumbleLp_ = 0.0f;
    float rumbleA_  = 0.0f;

    // noise gate (same hysteresis+hold design as VoiceEngine's, gentler floor)
    bool  gateOn_ = false;
    float gateEnv_ = 0.0f, gateGain_ = 1.0f, gateThreshLin_ = 0.02f;
    bool  gateOpen_ = false;
    int   gateHold_ = 0;

    std::vector<float> tmpL_, tmpR_;
};

} // namespace sg
