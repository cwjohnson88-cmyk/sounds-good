#include "sg/AudioOutput.h"
#include "sg/AudioBuffer.h"
#include "miniaudio.h"
#include <thread>
#include <chrono>

namespace sg {

static void dataCallback(ma_device* device, void* output, const void* /*input*/, ma_uint32 frameCount) {
    auto* self = static_cast<AudioOutput*>(device->pUserData);
    if (self) self->renderInterleaved(static_cast<float*>(output), static_cast<int>(frameCount));
}

AudioOutput::AudioOutput(double sampleRate)
    : core_(sampleRate), sampleRate_(sampleRate) {}

AudioOutput::~AudioOutput() { stop(); }

void AudioOutput::renderInterleaved(float* out, int frames) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (static_cast<int>(tmpL_.size()) < frames) {
        tmpL_.assign(frames, 0.0f);
        tmpR_.assign(frames, 0.0f);
    }
    core_.render(tmpL_.data(), tmpR_.data(), frames);
    for (int i = 0; i < frames; ++i) {
        out[2 * i]     = tmpL_[i];
        out[2 * i + 1] = tmpR_[i];
    }
}

bool AudioOutput::start() {
    if (playing_) return true;
    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format   = ma_format_f32;
    cfg.playback.channels = 2;
    cfg.sampleRate        = static_cast<ma_uint32>(sampleRate_);
    cfg.dataCallback      = dataCallback;
    cfg.pUserData         = this;
    // Generous buffering so the callback never underruns under UI-thread load
    // (Flutter debug builds jank a lot). Latency is irrelevant for tone playback.
    cfg.performanceProfile      = ma_performance_profile_conservative;
    cfg.periodSizeInMilliseconds = kOutPeriodMs;
    cfg.periods                  = kOutPeriods; // generous buffering — Bluetooth-safe
    cfg.aaudio.usage     = ma_aaudio_usage_media;     // phone volume buttons control it
    cfg.opensl.streamType = ma_opensl_stream_type_media;

    auto* device = new ma_device();
    if (ma_device_init(nullptr, &cfg, device) != MA_SUCCESS) {
        delete device;
        return false;
    }
    { std::lock_guard<std::mutex> lk(mtx_); core_.beginFadeIn(); } // ramp up from silence
    if (ma_device_start(device) != MA_SUCCESS) {
        ma_device_uninit(device);
        delete device;
        return false;
    }
    device_  = device;
    playing_ = true;
    return true;
}

void AudioOutput::stop() {
    if (!device_) { playing_ = false; return; }
    // Ramp to silence first, let the audio callback render the fade, then close.
    { std::lock_guard<std::mutex> lk(mtx_); core_.beginFadeOut(); }
    std::this_thread::sleep_for(std::chrono::milliseconds(60));
    auto* device = static_cast<ma_device*>(device_);
    ma_device_uninit(device); // stops the callback before returning
    delete device;
    device_  = nullptr;
    playing_ = false;
}

} // namespace sg
