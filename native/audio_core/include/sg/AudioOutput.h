// Sounds Good — real-time audio output (architecture spec §3 native glue).
// Wraps an AudioCore and streams it to the system audio device via miniaudio
// (WASAPI on Windows, AAudio/OpenSL on Android, CoreAudio on Apple). The device
// callback runs on the audio thread; parameter changes from the UI thread are
// serialized with mutex() so reads/writes of the core don't race.
//
// NOTE (future): the mutex in the audio path is fine for this app's low rate of
// parameter changes, but a lock-free parameter queue would be the textbook
// upgrade if we ever automate many params per block.
#pragma once
#include "sg/AudioCore.h"
#include <mutex>
#include <vector>

namespace sg {

class AudioOutput {
public:
    explicit AudioOutput(double sampleRate = kDefaultSampleRate);
    ~AudioOutput();

    bool start();              // open + start the device; true on success
    void stop();               // stop + close the device
    bool isPlaying() const { return playing_; }
    double sampleRate() const { return sampleRate_; }

    // Access the DSP engine. Callers that mutate it while playing must hold
    // mutex() (the C ABI wrappers do this).
    AudioCore& core() { return core_; }
    std::mutex& mutex() { return mtx_; }

    // Called by the device callback on the audio thread.
    void renderInterleaved(float* out, int frames);

private:
    AudioCore           core_;
    mutable std::mutex  mtx_;
    double              sampleRate_;
    bool                playing_ = false;
    void*               device_ = nullptr; // ma_device* (opaque; keeps miniaudio out of this header)
    std::vector<float>  tmpL_, tmpR_;
};

} // namespace sg
