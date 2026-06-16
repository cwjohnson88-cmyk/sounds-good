#include "sg/VoiceEngine.h"
#include "miniaudio.h"
#include "sg/AudioBuffer.h"
#include <thread>
#include <chrono>
#include <algorithm>

namespace sg {

struct VoiceBand { double f; Biquad::Type type; double q; };
static const VoiceBand kVB[VoiceEngine::kVoiceBands] = {
    {  160.0, Biquad::LowShelf,  0.707},
    {  350.0, Biquad::Peaking,   1.0  },
    { 3000.0, Biquad::Peaking,   1.0  },
    { 7000.0, Biquad::Peaking,   1.4  },
    {11000.0, Biquad::HighShelf, 0.707},
};

VoiceEngine::VoiceEngine(double sampleRate) : sr_(sampleRate) {
    rumbleA_ = static_cast<float>(1.0 - std::exp(-kTwoPi * 85.0 / sr_)); // rumble HP corner
    for (int i = 0; i < kVoiceBands; ++i) { eq_[i].setSampleRate(sr_); configEqBand(i); }
    bg_.setSampleRate(sr_);
    tone_.setSampleRate(sr_);
    tone_.setWaveform(Waveform::Sine);
    tone_.setFrequency(396.0);
    toneGain_.setSampleRate(sr_);
    toneGain_.setTimeMs(25.0);
    toneGain_.snapTo(0.0f);
    bin_.setSampleRate(sr_);
    bin_.setWaveform(Waveform::Sine);
    bin_.setCarrier(200.0);
    bin_.setBeat(6.0);
    master_.setSampleRate(sr_);
    master_.setTimeMs(12.0);
    master_.snapTo(volumeGain(volumeLevel_));
}

VoiceEngine::~VoiceEngine() { stop(); stopRecord(); }

void VoiceEngine::configEqBand(int i) {
    eq_[i].set(kVB[i].type, kVB[i].f, kVB[i].q, eqGain_[i]);
}

// ---------------- recording ----------------
void VoiceEngine::appendCapture(const float* in, int frames) {
    if (!in) return;
    std::lock_guard<std::mutex> lk(mtx_);
    take_.insert(take_.end(), in, in + frames);
}

static void captureCallback(ma_device* dev, void* /*out*/, const void* input, ma_uint32 n) {
    auto* self = static_cast<VoiceEngine*>(dev->pUserData);
    if (self) self->appendCapture(static_cast<const float*>(input), static_cast<int>(n));
}

bool VoiceEngine::startRecord() {
    if (playing_) stop();
    if (recording_) return true;
    { std::lock_guard<std::mutex> lk(mtx_); take_.clear(); playhead_ = 0; }

    ma_device_config cfg = ma_device_config_init(ma_device_type_capture);
    cfg.capture.format   = ma_format_f32;
    cfg.capture.channels = 1;
    cfg.sampleRate       = static_cast<ma_uint32>(sr_);
    cfg.dataCallback     = captureCallback;
    cfg.pUserData        = this;

    auto* dev = new ma_device();
    if (ma_device_init(nullptr, &cfg, dev) != MA_SUCCESS) { delete dev; return false; }
    if (ma_device_start(dev) != MA_SUCCESS) { ma_device_uninit(dev); delete dev; return false; }
    captureDev_ = dev;
    recording_  = true;
    return true;
}

void VoiceEngine::stopRecord() {
    if (!captureDev_) { recording_ = false; return; }
    auto* dev = static_cast<ma_device*>(captureDev_);
    ma_device_uninit(dev); // stops the capture callback before returning
    delete dev;
    captureDev_ = nullptr;
    recording_  = false;

    // Auto-normalize: many mics record quietly. Boost the take to a healthy peak,
    // capped so near-silence isn't blown up into noise.
    std::lock_guard<std::mutex> lk(mtx_);
    float peak = 0.0f;
    for (float s : take_) peak = std::max(peak, std::fabs(s));
    if (peak > 0.0005f) {
        const float g = std::min(40.0f, 0.9f / peak);
        for (float& s : take_) s *= g;
    }
}

double VoiceEngine::recordedSeconds() { std::lock_guard<std::mutex> lk(mtx_); return take_.size() / sr_; }
int VoiceEngine::takeFrames() { std::lock_guard<std::mutex> lk(mtx_); return static_cast<int>(take_.size()); }

int VoiceEngine::copyTake(float* out, int maxFrames) {
    std::lock_guard<std::mutex> lk(mtx_);
    int n = std::min<int>(maxFrames, static_cast<int>(take_.size()));
    for (int i = 0; i < n; ++i) out[i] = take_[i];
    return n;
}

bool VoiceEngine::loadTakeFile(const char* path) {
    ma_decoder_config cfg = ma_decoder_config_init(ma_format_f32, 1, static_cast<ma_uint32>(sr_));
    ma_decoder dec;
    if (ma_decoder_init_file(path, &cfg, &dec) != MA_SUCCESS) return false;
    std::vector<float> buf;
    const ma_uint64 chunk = 8192;
    std::vector<float> tmp(chunk);
    for (;;) {
        ma_uint64 got = 0;
        ma_result r = ma_decoder_read_pcm_frames(&dec, tmp.data(), chunk, &got);
        if (got > 0) buf.insert(buf.end(), tmp.begin(), tmp.begin() + static_cast<size_t>(got));
        if (r != MA_SUCCESS || got < chunk) break;
    }
    ma_decoder_uninit(&dec);
    if (buf.empty()) return false;
    std::lock_guard<std::mutex> lk(mtx_);
    take_ = std::move(buf);
    playhead_ = 0;
    return true;
}

// ---------------- params ----------------
void VoiceEngine::setRumbleCut(bool on) { std::lock_guard<std::mutex> lk(mtx_); rumbleOn_ = on; }
void VoiceEngine::setGate(bool on) { std::lock_guard<std::mutex> lk(mtx_); gateOn_ = on; }
void VoiceEngine::setGateDepth(float d) { std::lock_guard<std::mutex> lk(mtx_); gateThreshLin_ = (d < 0 ? 0 : (d > 1 ? 1 : d)) * 0.1f; }
void VoiceEngine::setVoiceEqGain(int band, float dB) {
    if (band < 0 || band >= kVoiceBands) return;
    std::lock_guard<std::mutex> lk(mtx_);
    eqGain_[band] = dB; configEqBand(band);
}
void VoiceEngine::setVoiceVolume(float v) { std::lock_guard<std::mutex> lk(mtx_); voiceGain_ = v; }
void VoiceEngine::setLoop(bool on) { std::lock_guard<std::mutex> lk(mtx_); loop_ = on; }
void VoiceEngine::setBackground(int scape, float level) {
    std::lock_guard<std::mutex> lk(mtx_);
    bgOn_ = scape >= 0; bgLevel_ = level;
    if (scape >= 0) bg_.setScape(static_cast<Scape>(scape > 4 ? 4 : scape)); // 0-4: rain/ocean/drone/river/brook
}
void VoiceEngine::setTone(double hz, float level) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (hz > 0.0) { tone_.setFrequency(hz); toneGain_.setTarget(level); }
    else { toneGain_.setTarget(0.0f); }
}
void VoiceEngine::setBinaural(double carrier, double beat, float level) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (level > 0.0f && carrier > 0.0) { bin_.setCarrier(carrier); bin_.setBeat(beat); binLevel_ = level; binOn_ = true; }
    else { binOn_ = false; binLevel_ = 0.0f; }
}
void VoiceEngine::setVolumeLevel(int level) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (level < 0) level = 0; if (level > 11) level = 11;
    volumeLevel_ = level;
    if (playing_) { master_.setTimeMs(12.0); master_.setTarget(volumeGain(level)); }
}
void VoiceEngine::beginSleepFade(double seconds) {
    std::lock_guard<std::mutex> lk(mtx_);
    master_.setTimeMs(seconds * 1000.0 * 0.35); master_.setTarget(0.0f);
}

// ---------------- playback ----------------
void VoiceEngine::beginOffline() {
    std::lock_guard<std::mutex> lk(mtx_);
    master_.snapTo(volumeGain(volumeLevel_));
    playhead_ = 0; rumbleLp_ = 0; gateEnv_ = 0; gateGain_ = 1.0f; gateOpen_ = false; gateHold_ = 0;
    for (int i = 0; i < kVoiceBands; ++i) eq_[i].reset();
}

void VoiceEngine::renderBlock(float* L, float* R, int frames) {
    std::lock_guard<std::mutex> lk(mtx_);
    // Size each scratch buffer on its own length. (Previously bg scratch was only
    // grown when cbL_ was short — but renderInterleaved grows cbL_ first, so this
    // guard was skipped and bgL_/bgR_ stayed empty -> OOB read once ambience is on.)
    if (static_cast<int>(cbL_.size()) < frames) { cbL_.assign(frames, 0.0f); cbR_.assign(frames, 0.0f); }
    if (static_cast<int>(bgL_.size()) < frames) { bgL_.assign(frames, 0.0f); bgR_.assign(frames, 0.0f); }
    const long long n = static_cast<long long>(take_.size());
    for (int i = 0; i < frames; ++i) {
        float v = 0.0f;
        if (n > 0) {
            const long long p = playhead_ + i;
            if (p < n) v = take_[static_cast<size_t>(p)];
            else if (loop_) v = take_[static_cast<size_t>(p % n)];
        }
        if (rumbleOn_) { rumbleLp_ += rumbleA_ * (v - rumbleLp_); v -= rumbleLp_; }
        if (gateOn_) {
            const float x = std::fabs(v);
            // Envelope follower: fast attack, smooth release.
            if (x > gateEnv_) gateEnv_ += (x - gateEnv_) * 0.05f;
            else gateEnv_ += (x - gateEnv_) * 0.0006f;
            // Hysteresis (open at threshold, close at half) + hold so brief dips
            // between words don't slam the gate shut -> no chatter/choppiness.
            const float openT = gateThreshLin_;
            const float closeT = gateThreshLin_ * 0.5f;
            const int holdSamples = static_cast<int>(sr_ * 0.12); // ~120 ms
            if (gateEnv_ > openT) { gateOpen_ = true; gateHold_ = holdSamples; }
            else if (gateEnv_ < closeT) { if (gateHold_ > 0) --gateHold_; else gateOpen_ = false; }
            const float target = gateOpen_ ? 1.0f : 0.12f; // gentler floor (was 0.06)
            const float coef = target > gateGain_ ? 0.01f : 0.0008f; // smooth attack/release
            gateGain_ += (target - gateGain_) * coef;
            v *= gateGain_;
        }
        for (int b = 0; b < kVoiceBands; ++b) v = eq_[b].process(v);
        v *= voiceGain_;
        L[i] = v; R[i] = v;
    }
    playhead_ += frames;
    if (n > 0) { if (loop_) playhead_ %= n; else if (playhead_ > n) playhead_ = n; }

    if (bgOn_) {
        for (int i = 0; i < frames; ++i) { bgL_[i] = 0.0f; bgR_[i] = 0.0f; }
        bg_.render(bgL_.data(), bgR_.data(), frames);
        for (int i = 0; i < frames; ++i) { L[i] += bgL_[i] * bgLevel_; R[i] += bgR_[i] * bgLevel_; }
    }
    if (binOn_) { // binaural beat bed (two-ear; added pre-master)
        bin_.setChannelGains(binLevel_, binLevel_);
        bin_.render(L, R, frames);
    }
    for (int i = 0; i < frames; ++i) {
        const float t = static_cast<float>(tone_.next()) * toneGain_.next(); // Solfeggio/Chakra tone layer
        const float m = master_.next();
        L[i] = limiter_.process((L[i] + t) * m);
        R[i] = limiter_.process((R[i] + t) * m);
    }
}

void VoiceEngine::renderInterleaved(float* out, int frames) {
    if (static_cast<int>(cbL_.size()) < frames) { cbL_.assign(frames, 0.0f); cbR_.assign(frames, 0.0f); }
    renderBlock(cbL_.data(), cbR_.data(), frames);
    for (int i = 0; i < frames; ++i) { out[2 * i] = cbL_[i]; out[2 * i + 1] = cbR_[i]; }
}

static void voicePlayCallback(ma_device* dev, void* out, const void* /*in*/, ma_uint32 n) {
    auto* self = static_cast<VoiceEngine*>(dev->pUserData);
    if (self) self->renderInterleaved(static_cast<float*>(out), static_cast<int>(n));
}

bool VoiceEngine::play() {
    if (recording_) return false;
    if (playing_) return true;
    { std::lock_guard<std::mutex> lk(mtx_);
      playhead_ = 0; rumbleLp_ = 0; gateEnv_ = 0; gateGain_ = 1.0f; gateOpen_ = false; gateHold_ = 0;
      for (int i = 0; i < kVoiceBands; ++i) eq_[i].reset();
      master_.setTimeMs(12.0); master_.snapTo(0.0f); master_.setTarget(volumeGain(volumeLevel_)); }

    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format   = ma_format_f32;
    cfg.playback.channels = 2;
    cfg.sampleRate        = static_cast<ma_uint32>(sr_);
    cfg.dataCallback      = voicePlayCallback;
    cfg.pUserData         = this;
    cfg.performanceProfile       = ma_performance_profile_conservative;
    cfg.periodSizeInMilliseconds = kOutPeriodMs;
    cfg.periods = kOutPeriods;
    cfg.aaudio.usage     = ma_aaudio_usage_media;     // phone volume buttons control it
    cfg.opensl.streamType = ma_opensl_stream_type_media;

    auto* dev = new ma_device();
    if (ma_device_init(nullptr, &cfg, dev) != MA_SUCCESS) { delete dev; return false; }
    if (ma_device_start(dev) != MA_SUCCESS) { ma_device_uninit(dev); delete dev; return false; }
    playDev_ = dev;
    playing_ = true;
    return true;
}

void VoiceEngine::stop() {
    if (!playDev_) { playing_ = false; return; }
    { std::lock_guard<std::mutex> lk(mtx_); master_.setTimeMs(40.0); master_.setTarget(0.0f); }
    std::this_thread::sleep_for(std::chrono::milliseconds(70));
    auto* dev = static_cast<ma_device*>(playDev_);
    ma_device_uninit(dev);
    delete dev;
    playDev_ = nullptr;
    playing_ = false;
}

} // namespace sg
