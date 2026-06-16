// Sounds Good — Voice affirmation recorder (architecture spec §5.7).
// Records the user's voice (mic capture), then plays a take through a clean-up +
// voice-EQ chain, layered under an optional soundscape bed. On-device only.
//   playback chain: take -> rumble high-pass -> noise gate -> 5-band voice EQ
//                    -> voice gain  (+ soundscape bed)  -> master -> limiter
#pragma once
#include "sg/Dsp.h"
#include "sg/Eq.h"         // Biquad (voice EQ bands)
#include "sg/Generators.h" // BinauralGenerator (binaural beat bed)
#include "sg/Soundscape.h" // background bed
#include <vector>
#include <mutex>

namespace sg {

class VoiceEngine {
public:
    static constexpr int kVoiceBands = 5; // 160 / 350 / 3k / 7k / 11k

    explicit VoiceEngine(double sampleRate = kDefaultSampleRate);
    ~VoiceEngine();

    // --- recording ---
    bool   startRecord();
    void   stopRecord();
    bool   isRecording() const { return recording_; }
    double recordedSeconds();
    int    takeFrames();                          // length of the current take
    int    copyTake(float* out, int maxFrames);   // copy take to Dart (for saving)
    bool   loadTakeFile(const char* path);        // decode a saved take into the buffer

    // --- playback ---
    bool play();
    void stop();
    bool isPlaying() const { return playing_; }
    void beginSleepFade(double seconds);

    // --- params ---
    void setRumbleCut(bool on);
    void setGate(bool on);
    void setGateDepth(float d);          // 0..1
    void setVoiceEqGain(int band, float dB);
    void setVoiceVolume(float v);        // 0..1
    void setLoop(bool on);
    void setBackground(int scape, float level); // scape <0 = off
    void setTone(double hz, float level);       // optional Solfeggio/Chakra tone under the voice
    void setBinaural(double carrier, double beat, float level); // optional binaural beat bed (level<=0 off)
    void setVolumeLevel(int level);

    // Offline render of the playback chain (tests/export).
    void renderBlock(float* left, float* right, int frames);
    void renderInterleaved(float* out, int frames);
    void appendCapture(const float* in, int frames); // called by the capture callback

    double sampleRate() const { return sr_; }
    void   beginOffline(); // reset playhead/filters + master to full for an offline export

private:
    double sr_;
    std::mutex mtx_;

    std::vector<float> take_;     // mono recording
    long long          playhead_ = 0;
    bool   recording_ = false;
    bool   playing_   = false;
    void*  captureDev_ = nullptr;
    void*  playDev_    = nullptr;

    // clean-up
    bool  rumbleOn_ = true;
    float rumbleLp_ = 0.0f, rumbleA_ = 0.0f;
    bool  gateOn_ = false;
    float gateThreshLin_ = 0.032f, gateEnv_ = 0.0f, gateGain_ = 1.0f;
    bool  gateOpen_ = false;   // hysteresis state (prevents open/close chatter)
    int   gateHold_ = 0;       // samples left to hold the gate open after signal dips

    // voice EQ
    Biquad eq_[kVoiceBands];
    float  eqGain_[kVoiceBands] = {0, 0, 0, 0, 0};

    float voiceGain_ = 0.8f;
    bool  loop_ = true;

    // background bed (optional) + tone layer
    Soundscape    bg_;
    bool          bgOn_ = false;
    float         bgLevel_ = 0.3f;
    Oscillator    tone_;
    SmoothedValue toneGain_;
    BinauralGenerator bin_;        // optional binaural beat bed
    bool          binOn_ = false;
    float         binLevel_ = 0.0f;

    SoftLimiter   limiter_;
    SmoothedValue master_;
    int  volumeLevel_ = 8;

    std::vector<float> cbL_, cbR_, bgL_, bgR_;
    void configEqBand(int i);
};

} // namespace sg
