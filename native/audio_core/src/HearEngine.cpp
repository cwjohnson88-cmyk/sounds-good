#include "sg/HearEngine.h"
#include "miniaudio.h"
#include <cmath>
#include <algorithm>

namespace sg {

HearEngine::HearEngine(double sampleRate) : sr_(sampleRate) {
    boost_.setSampleRate(sr_); boost_.setTimeMs(30.0); boost_.snapTo(1.0f);
    gainL_.setSampleRate(sr_); gainL_.setTimeMs(20.0); gainL_.snapTo(1.0f);
    gainR_.setSampleRate(sr_); gainR_.setTimeMs(20.0); gainR_.snapTo(1.0f);
    eq_.setSampleRate(sr_);
    // one-pole HP coefficient for ~100 Hz rumble cut
    rumbleA_ = static_cast<float>(1.0 - std::exp(-2.0 * 3.14159265358979 * 100.0 / sr_));
}

HearEngine::~HearEngine() { stop(); }

void HearEngine::setBoost(int level) {
    level = std::clamp(level, 0, 11);
    // 3 dB per step: 0 = unity passthrough, 11 = +33 dB (limiter keeps it safe).
    const float g = std::pow(10.0f, (level * 3.0f) / 20.0f);
    std::lock_guard<std::mutex> lk(mtx_);
    boost_.setTarget(g);
}

void HearEngine::setBalance(float bal) {
    bal = std::clamp(bal, -1.0f, 1.0f);
    std::lock_guard<std::mutex> lk(mtx_);
    // Constant-feel pan: center = both 1.0; extremes mute the other ear.
    gainL_.setTarget(bal <= 0.0f ? 1.0f : 1.0f - bal);
    gainR_.setTarget(bal >= 0.0f ? 1.0f : 1.0f + bal);
}

void HearEngine::setEqBand(int band, float dB) {
    std::lock_guard<std::mutex> lk(mtx_);
    eq_.setBandGain(band, dB);
}

void HearEngine::setGate(bool on) {
    std::lock_guard<std::mutex> lk(mtx_);
    gateOn_ = on;
    if (!on) { gateGain_ = 1.0f; gateEnv_ = 0.0f; gateOpen_ = false; gateHold_ = 0; }
}

void HearEngine::processBlock(const float* monoIn, float* L, float* R, int frames) {
    std::lock_guard<std::mutex> lk(mtx_);
    for (int i = 0; i < frames; ++i) {
        float v = monoIn[i];
        if (rumbleOn_) { rumbleLp_ += rumbleA_ * (v - rumbleLp_); v -= rumbleLp_; }
        if (gateOn_) {
            const float x = std::fabs(v);
            if (x > gateEnv_) gateEnv_ += (x - gateEnv_) * 0.05f;
            else gateEnv_ += (x - gateEnv_) * 0.0006f;
            const float openT = gateThreshLin_;
            const float closeT = gateThreshLin_ * 0.5f;
            const int holdSamples = static_cast<int>(sr_ * 0.12);
            if (gateEnv_ > openT) { gateOpen_ = true; gateHold_ = holdSamples; }
            else if (gateEnv_ < closeT) { if (gateHold_ > 0) --gateHold_; else gateOpen_ = false; }
            const float target = gateOpen_ ? 1.0f : 0.15f;
            const float coef = target > gateGain_ ? 0.01f : 0.0008f;
            gateGain_ += (target - gateGain_) * coef;
            v *= gateGain_;
        }
        const float g = boost_.next();
        L[i] = v * g * gainL_.next();
        R[i] = v * g * gainR_.next();
    }
    eq_.process(L, R, frames);
    for (int i = 0; i < frames; ++i) {
        L[i] = limiter_.process(L[i]);
        R[i] = limiter_.process(R[i]);
    }
}

void HearEngine::renderDuplex(const float* in, float* interleavedOut, int frames) {
    if (static_cast<int>(tmpL_.size()) < frames) { tmpL_.assign(frames, 0.0f); tmpR_.assign(frames, 0.0f); }
    processBlock(in, tmpL_.data(), tmpR_.data(), frames);
    for (int i = 0; i < frames; ++i) {
        interleavedOut[2 * i]     = tmpL_[i];
        interleavedOut[2 * i + 1] = tmpR_[i];
    }
}

static void hearCallback(ma_device* dev, void* out, const void* in, ma_uint32 n) {
    auto* self = static_cast<HearEngine*>(dev->pUserData);
    if (self && in && out) self->renderDuplex(static_cast<const float*>(in),
                                              static_cast<float*>(out), static_cast<int>(n));
}

bool HearEngine::start() {
    if (running_) return true;
    { std::lock_guard<std::mutex> lk(mtx_);
      rumbleLp_ = 0; gateEnv_ = 0; gateGain_ = 1.0f; gateOpen_ = false; gateHold_ = 0;
      eq_.reset(); }

    ma_device_config cfg = ma_device_config_init(ma_device_type_duplex);
    cfg.capture.format    = ma_format_f32;
    cfg.capture.channels  = 1;
    cfg.playback.format   = ma_format_f32;
    cfg.playback.channels = 2;
    cfg.sampleRate        = static_cast<ma_uint32>(sr_);
    cfg.dataCallback      = hearCallback;
    cfg.pUserData         = this;
    // Lower buffering than the music engines: this is a LIVE monitor, so every
    // ms counts (Bluetooth adds its own delay downstream regardless). The DSP
    // here is light, so smaller periods hold up.
    cfg.periodSizeInMilliseconds = 20;
    cfg.periods = 4;
    cfg.aaudio.usage      = ma_aaudio_usage_media;     // volume buttons control it
    cfg.opensl.streamType = ma_opensl_stream_type_media;

    auto* dev = new ma_device();
    if (ma_device_init(nullptr, &cfg, dev) != MA_SUCCESS) { delete dev; return false; }
    if (ma_device_start(dev) != MA_SUCCESS) { ma_device_uninit(dev); delete dev; return false; }
    device_ = dev;
    running_ = true;
    return true;
}

void HearEngine::stop() {
    if (!device_) { running_ = false; return; }
    auto* dev = static_cast<ma_device*>(device_);
    ma_device_uninit(dev);
    delete dev;
    device_ = nullptr;
    running_ = false;
}

} // namespace sg
