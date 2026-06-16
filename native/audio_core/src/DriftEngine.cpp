#include "sg/DriftEngine.h"
#include "miniaudio.h"
#include "sg/AudioBuffer.h"
#include <thread>
#include <chrono>

namespace sg {

DriftEngine::DriftEngine(double sampleRate) : sr_(sampleRate) {
    scape_.setSampleRate(sr_);
    scapeGain_.setSampleRate(sr_);
    scapeGain_.setTimeMs(25.0);
    scapeGain_.snapTo(1.0f);            // soundscape at full by default
    reverb_.setSampleRate(sr_);
    reverb_.setRoomSize(0.7f);
    reverb_.setDamping(0.5f);
    bed_.setSampleRate(sr_);
    bed_.setCarrier(100.0);
    bed_.setBeat(2.0);                  // ~2 Hz = delta (default)
    bed_.setChannelGains(0.0f, 0.0f);  // off until enabled
    tone_.setSampleRate(sr_);
    tone_.setWaveform(Waveform::Sine);
    tone_.setFrequency(396.0);
    toneGain_.setSampleRate(sr_);
    toneGain_.setTimeMs(25.0);
    toneGain_.snapTo(0.0f);
    master_.setSampleRate(sr_);
    master_.setTimeMs(12.0);
    master_.snapTo(volumeGain(volumeLevel_));
    fileGain_.setSampleRate(sr_);
    fileGain_.setTimeMs(25.0);
    fileGain_.snapTo(0.0f);
}

DriftEngine::~DriftEngine() { stop(); }

void DriftEngine::setScape(int s) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (s < 0) { scapeOn_ = false; return; }     // -1 = no soundscape (just run your track)
    scapeOn_ = true;
    scape_.setScape(static_cast<Scape>(s > 4 ? 4 : s)); // 0=rain 1=ocean 2=drone 3=river 4=brook
}
void DriftEngine::setBed(bool on, double beat, float level) {
    std::lock_guard<std::mutex> lk(mtx_);
    bed_.setBeat(beat);
    bed_.setChannelGains(on ? level : 0.0f, on ? level : 0.0f); // smoothed on/off + level
}
void DriftEngine::setTone(double hz, float level) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (hz > 0.0) { tone_.setFrequency(hz); toneGain_.setTarget(level); }
    else { toneGain_.setTarget(0.0f); }
}
void DriftEngine::setScapeLevel(float level) {
    std::lock_guard<std::mutex> lk(mtx_);
    scapeGain_.setTarget(level < 0 ? 0 : (level > 1 ? 1 : level));
}
void DriftEngine::setSpaceEnabled(bool on) {
    std::lock_guard<std::mutex> lk(mtx_);
    spaceOn_ = on; if (!on) reverb_.reset();
}
void DriftEngine::setSpaceAmount(float amount) {
    std::lock_guard<std::mutex> lk(mtx_);
    spaceAmt_ = amount < 0 ? 0 : (amount > 1 ? 1 : amount);
}
bool DriftEngine::loadFile(const char* path) {
    if (!path) return false;
    ma_decoder_config cfg = ma_decoder_config_init(ma_format_f32, 2, static_cast<ma_uint32>(sr_));
    ma_decoder dec;
    if (ma_decoder_init_file(path, &cfg, &dec) != MA_SUCCESS) return false;
    std::vector<float> inter;
    const ma_uint64 chunk = 8192;
    std::vector<float> tmp(static_cast<size_t>(chunk) * 2);
    ma_uint64 total = 0;
    for (;;) {
        ma_uint64 got = 0;
        ma_result r = ma_decoder_read_pcm_frames(&dec, tmp.data(), chunk, &got);
        if (got > 0) { inter.insert(inter.end(), tmp.begin(), tmp.begin() + static_cast<size_t>(got * 2)); total += got; }
        if (r != MA_SUCCESS || got < chunk) break;
    }
    ma_decoder_uninit(&dec);
    if (total == 0) return false;
    std::vector<float> fl(static_cast<size_t>(total)), fr(static_cast<size_t>(total));
    for (ma_uint64 i = 0; i < total; ++i) { fl[static_cast<size_t>(i)] = inter[static_cast<size_t>(i)*2]; fr[static_cast<size_t>(i)] = inter[static_cast<size_t>(i)*2+1]; }
    std::lock_guard<std::mutex> lk(mtx_);
    fileL_ = std::move(fl); fileR_ = std::move(fr);
    fileLen_ = static_cast<long long>(total); filePos_ = 0; fileOn_ = true;
    if (fileGain_.target() <= 0.0f) fileGain_.setTarget(0.7f); // audible by default
    return true;
}
void DriftEngine::setFileLevel(float level) {
    std::lock_guard<std::mutex> lk(mtx_);
    fileGain_.setTarget(level < 0 ? 0 : level);
}
void DriftEngine::clearFile() {
    std::lock_guard<std::mutex> lk(mtx_);
    fileOn_ = false; fileLen_ = 0; filePos_ = 0; fileGain_.snapTo(0.0f);
    fileL_.clear(); fileR_.clear();
}

void DriftEngine::setVolumeLevel(int level) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (level < 0) level = 0; if (level > 11) level = 11;
    volumeLevel_ = level;
    if (playing_) { master_.setTimeMs(12.0); master_.setTarget(volumeGain(level)); }
}

void DriftEngine::beginSleepFade(double seconds) {
    std::lock_guard<std::mutex> lk(mtx_);
    master_.setTimeMs(seconds * 1000.0 * 0.35); // exponential taper, ~silent by `seconds`
    master_.setTarget(0.0f);
}

void DriftEngine::beginOffline() {
    std::lock_guard<std::mutex> lk(mtx_);
    master_.snapTo(volumeGain(volumeLevel_));
    filePos_ = 0;
}

void DriftEngine::renderBlock(float* L, float* R, int frames) {
    std::lock_guard<std::mutex> lk(mtx_);
    for (int i = 0; i < frames; ++i) { L[i] = 0.0f; R[i] = 0.0f; }
    if (scapeOn_) {                     // soundscape at its own (smoothed) level
        if (static_cast<int>(sbL_.size()) < frames) { sbL_.assign(frames, 0.0f); sbR_.assign(frames, 0.0f); }
        for (int i = 0; i < frames; ++i) { sbL_[i] = 0.0f; sbR_[i] = 0.0f; }
        scape_.render(sbL_.data(), sbR_.data(), frames);
        for (int i = 0; i < frames; ++i) { const float g = scapeGain_.next(); L[i] += sbL_[i] * g; R[i] += sbR_[i] * g; }
    }
    bed_.render(L, R, frames);          // channel gains (smoothed) control on/off + level
    if (fileOn_ && fileLen_ > 0) {      // dropped-in track (loops under the mix)
        for (int i = 0; i < frames; ++i) {
            const long long p = filePos_ + i;
            float l = 0, r = 0;
            if (p < fileLen_) { l = fileL_[static_cast<size_t>(p)]; r = fileR_[static_cast<size_t>(p)]; }
            else if (fileLoop_) { l = fileL_[static_cast<size_t>(p % fileLen_)]; r = fileR_[static_cast<size_t>(p % fileLen_)]; }
            const float g = fileGain_.next();
            L[i] += l * g; R[i] += r * g;
        }
        filePos_ += frames;
        if (fileLoop_) { filePos_ %= fileLen_; } else if (filePos_ > fileLen_) { filePos_ = fileLen_; }
    }
    // Tone layer mixed in before Space so the reverb covers it too.
    for (int i = 0; i < frames; ++i) {
        const float t = static_cast<float>(tone_.next()) * toneGain_.next();
        L[i] += t; R[i] += t;
    }
    // "Space" — gentle stereo widen + room reverb over the whole mix.
    if (spaceOn_) {
        const float amt = spaceAmt_;
        if (static_cast<int>(spaceMono_.size()) < frames) spaceMono_.assign(frames, 0.0f);
        const float w = 1.0f + amt * 0.5f;
        for (int i = 0; i < frames; ++i) {
            spaceMono_[i] = (L[i] + R[i]) * 0.5f;
            const float mid = (L[i] + R[i]) * 0.5f;
            const float side = (L[i] - R[i]) * 0.5f * w;
            L[i] = mid + side; R[i] = mid - side;
        }
        reverb_.processAdd(spaceMono_.data(), L, R, frames, amt * 0.55f);
    }
    for (int i = 0; i < frames; ++i) {
        const float m = master_.next();
        L[i] = limiter_.process(L[i] * m);
        R[i] = limiter_.process(R[i] * m);
    }
}

void DriftEngine::renderInterleaved(float* out, int frames) {
    if (static_cast<int>(cbL_.size()) < frames) { cbL_.assign(frames, 0.0f); cbR_.assign(frames, 0.0f); }
    renderBlock(cbL_.data(), cbR_.data(), frames);
    for (int i = 0; i < frames; ++i) { out[2 * i] = cbL_[i]; out[2 * i + 1] = cbR_[i]; }
}

static void driftCallback(ma_device* dev, void* out, const void* /*in*/, ma_uint32 n) {
    auto* self = static_cast<DriftEngine*>(dev->pUserData);
    if (self) self->renderInterleaved(static_cast<float*>(out), static_cast<int>(n));
}

bool DriftEngine::start() {
    if (playing_) return true;
    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format   = ma_format_f32;
    cfg.playback.channels = 2;
    cfg.sampleRate        = static_cast<ma_uint32>(sr_);
    cfg.dataCallback      = driftCallback;
    cfg.pUserData         = this;
    cfg.performanceProfile       = ma_performance_profile_conservative;
    cfg.periodSizeInMilliseconds = kOutPeriodMs;
    cfg.periods = kOutPeriods;
    cfg.aaudio.usage     = ma_aaudio_usage_media;     // phone volume buttons control it
    cfg.opensl.streamType = ma_opensl_stream_type_media;

    auto* device = new ma_device();
    if (ma_device_init(nullptr, &cfg, device) != MA_SUCCESS) { delete device; return false; }
    { std::lock_guard<std::mutex> lk(mtx_); master_.setTimeMs(12.0); master_.snapTo(0.0f); master_.setTarget(volumeGain(volumeLevel_)); }
    if (ma_device_start(device) != MA_SUCCESS) { ma_device_uninit(device); delete device; return false; }
    device_  = device;
    playing_ = true;
    return true;
}

void DriftEngine::stop() {
    if (!device_) { playing_ = false; return; }
    { std::lock_guard<std::mutex> lk(mtx_); master_.setTimeMs(40.0); master_.setTarget(0.0f); }
    std::this_thread::sleep_for(std::chrono::milliseconds(80));
    auto* device = static_cast<ma_device*>(device_);
    ma_device_uninit(device);
    delete device;
    device_  = nullptr;
    playing_ = false;
}

} // namespace sg
