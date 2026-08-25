#include "sg/SceneEngine.h"
#include "miniaudio.h"
#include "sg/AudioBuffer.h"
#include <thread>
#include <chrono>
#include <algorithm>

namespace sg {

SceneEngine::SceneEngine(double sampleRate) : sr_(sampleRate) {
    master_.setSampleRate(sr_);
    master_.setTimeMs(12.0);
    master_.snapTo(volumeGain(volumeLevel_));
    reverb_.setSampleRate(sr_);
    reverb_.setRoomSize(0.72f);
    reverb_.setDamping(0.45f);
}

SceneEngine::~SceneEngine() { stop(); }

void SceneEngine::ensureTemp(int frames) {
    if (static_cast<int>(tmpL_.size()) < frames) {
        tmpL_.assign(frames, 0.0f); tmpR_.assign(frames, 0.0f);
        tmpM_.assign(frames, 0.0f); revSend_.assign(frames, 0.0f);
    }
}

int SceneEngine::addTone(double hz, float level) {
    Layer l;
    l.id = nextId_++;
    l.type = Tone;
    l.osc.setSampleRate(sr_);
    l.osc.setWaveform(Waveform::Sine);
    l.osc.setFrequency(hz);
    l.gain.setSampleRate(sr_); l.gain.setTimeMs(20.0); l.gain.snapTo(level); l.level = level;
    l.hrtf.prepare(sr_);
    std::lock_guard<std::mutex> lk(mtx_);
    layers_.push_back(std::move(l));
    return layers_.back().id;
}

int SceneEngine::addElement(int kind, float level) {
    Layer l;
    l.id = nextId_++;
    l.type = Elem;
    l.elem.setSampleRate(sr_);
    l.elem.setKind(kind);
    l.gain.setSampleRate(sr_); l.gain.setTimeMs(20.0); l.gain.snapTo(level); l.level = level;
    l.hrtf.prepare(sr_);
    std::lock_guard<std::mutex> lk(mtx_);
    layers_.push_back(std::move(l));
    return layers_.back().id;
}

int SceneEngine::addBinaural(double carrier, double beat, float level) {
    Layer l;
    l.id = nextId_++;
    l.type = Binaural;
    l.bin.setSampleRate(sr_);
    l.bin.setWaveform(Waveform::Sine);
    l.bin.setCarrier(carrier);
    l.bin.setBeat(beat);
    l.bin.setChannelGains(1.0f, 1.0f); // layer gain applied separately
    l.gain.setSampleRate(sr_); l.gain.setTimeMs(20.0); l.gain.snapTo(level); l.level = level;
    l.hrtf.prepare(sr_);
    std::lock_guard<std::mutex> lk(mtx_);
    layers_.push_back(std::move(l));
    return layers_.back().id;
}

int SceneEngine::addSoundscape(int scape, float level) {
    Layer l;
    l.id = nextId_++;
    l.type = Scape;
    l.scape.setSampleRate(sr_);
    l.scape.setScape(static_cast<sg::Scape>(scape < 0 ? 0 : (scape > 4 ? 4 : scape))); // 0..4: rain/ocean/drone/river/brook
    l.gain.setSampleRate(sr_); l.gain.setTimeMs(20.0); l.gain.snapTo(level); l.level = level;
    l.hrtf.prepare(sr_);
    std::lock_guard<std::mutex> lk(mtx_);
    layers_.push_back(std::move(l));
    return layers_.back().id;
}

int SceneEngine::addFile(const char* path, bool loop, float level) {
    std::vector<float> bl, br;
    if (!decodeFile(path, bl, br)) return 0;
    Layer l;
    l.id = nextId_++;
    l.type = File;
    l.bufL = std::move(bl);
    l.bufR = std::move(br);
    l.loop = loop;
    l.gain.setSampleRate(sr_); l.gain.setTimeMs(20.0); l.gain.snapTo(level); l.level = level;
    l.hrtf.prepare(sr_);
    std::lock_guard<std::mutex> lk(mtx_);
    layers_.push_back(std::move(l));
    return layers_.back().id;
}

void SceneEngine::setLayerLevel(int id, float level) {
    std::lock_guard<std::mutex> lk(mtx_);
    for (auto& l : layers_) if (l.id == id) { l.level = level; l.gain.setTarget(level * timelineGain(l)); return; }
}

void SceneEngine::setLayerSchedule(int id, double startSec, double fadeInSec, double stopSec, double fadeOutSec) {
    std::lock_guard<std::mutex> lk(mtx_);
    for (auto& l : layers_) if (l.id == id) {
        l.tStart = startSec < 0 ? 0 : startSec;
        l.tFadeIn = fadeInSec < 0 ? 0 : fadeInSec;
        l.tStop = stopSec < 0 ? 0 : stopSec;
        l.tFadeOut = fadeOutSec < 0 ? 0 : fadeOutSec;
        return;
    }
}

// Per-track envelope from the shared session clock: 0 before start, ramps up over
// fadeIn, full, ramps down over fadeOut before stop, 0 after stop (tStop=0=never).
float SceneEngine::timelineGain(const Layer& l) const {
    const double t = sessionSec_;
    if (t < l.tStart) return 0.0f;
    double g = 1.0;
    const double local = t - l.tStart;
    if (l.tFadeIn > 0.0 && local < l.tFadeIn) g = local / l.tFadeIn;
    if (l.tStop > 0.0) {
        if (t >= l.tStop) return 0.0f;
        if (l.tFadeOut > 0.0 && t > l.tStop - l.tFadeOut) {
            const double go = (l.tStop - t) / l.tFadeOut;
            if (go < g) g = go;
        }
    }
    if (g < 0.0) g = 0.0; else if (g > 1.0) g = 1.0;
    return static_cast<float>(g);
}

SceneEngine::Layer* SceneEngine::findLayer(int id) {
    for (auto& l : layers_) if (l.id == id) return &l;
    return nullptr;
}

// A clip with len<=0 runs to the end of the session, which is how an "until you
// stop it" bed is expressed. Otherwise it covers [start, start+len).
float SceneEngine::clipGain(const Layer& l, int* outIdx) const {
    if (l.clips.empty()) {
        if (outIdx) *outIdx = -1;
        // In clip mode an empty lane is genuinely silent. Otherwise fall back to
        // the single-region schedule (how pre-clip scenes still play).
        return l.clipMode ? 0.0f : timelineGain(l);
    }
    const double t = sessionSec_;
    for (size_t i = 0; i < l.clips.size(); ++i) {
        const Clip& c = l.clips[i];
        if (t < c.start) continue;
        const bool open = c.len <= 0.0;
        if (!open && t >= c.start + c.len) continue;
        double g = 1.0;
        const double local = t - c.start;
        if (c.fadeIn > 0.0 && local < c.fadeIn) g = local / c.fadeIn;
        if (!open && c.fadeOut > 0.0) {
            const double end = c.start + c.len;
            if (t > end - c.fadeOut) {
                const double go = (end - t) / c.fadeOut;
                if (go < g) g = go;
            }
        }
        if (g < 0.0) g = 0.0; else if (g > 1.0) g = 1.0;
        if (outIdx) *outIdx = static_cast<int>(i);
        return static_cast<float>(g * c.gain);
    }
    if (outIdx) *outIdx = -1;
    return 0.0f;                            // between clips: silent
}

int SceneEngine::addClip(int layerId, double start, double len, double srcOffset,
                         double fadeIn, double fadeOut, float gain) {
    std::lock_guard<std::mutex> lk(mtx_);
    Layer* l = findLayer(layerId);
    if (!l) return -1;
    Clip c;
    c.start = start < 0 ? 0 : start;
    // len == 0 is the deliberate "runs to the end of the session" sentinel, so a
    // NEGATIVE len must not be clamped to 0 — an inverted range (stop before
    // start) would then play forever instead of not at all. Collapse it to a
    // finite, inaudible sliver instead.
    c.len = len < 0 ? kMinClipLen : len;
    c.srcOffset = srcOffset < 0 ? 0 : srcOffset;
    c.fadeIn = fadeIn < 0 ? 0 : fadeIn;
    c.fadeOut = fadeOut < 0 ? 0 : fadeOut;
    c.gain = gain < 0 ? 0 : (gain > 1 ? 1 : gain);
    l->clips.push_back(c);
    return static_cast<int>(l->clips.size()) - 1;
}

bool SceneEngine::updateClip(int layerId, int index, double start, double len, double srcOffset,
                             double fadeIn, double fadeOut, float gain) {
    std::lock_guard<std::mutex> lk(mtx_);
    Layer* l = findLayer(layerId);
    if (!l || index < 0 || index >= static_cast<int>(l->clips.size())) return false;
    Clip& c = l->clips[static_cast<size_t>(index)];
    c.start = start < 0 ? 0 : start;
    // len == 0 is the deliberate "runs to the end of the session" sentinel, so a
    // NEGATIVE len must not be clamped to 0 — an inverted range (stop before
    // start) would then play forever instead of not at all. Collapse it to a
    // finite, inaudible sliver instead.
    c.len = len < 0 ? kMinClipLen : len;
    c.srcOffset = srcOffset < 0 ? 0 : srcOffset;
    c.fadeIn = fadeIn < 0 ? 0 : fadeIn;
    c.fadeOut = fadeOut < 0 ? 0 : fadeOut;
    c.gain = gain < 0 ? 0 : (gain > 1 ? 1 : gain);
    return true;
}

bool SceneEngine::removeClip(int layerId, int index) {
    std::lock_guard<std::mutex> lk(mtx_);
    Layer* l = findLayer(layerId);
    if (!l || index < 0 || index >= static_cast<int>(l->clips.size())) return false;
    l->clips.erase(l->clips.begin() + index);
    l->activeClip = -1;
    return true;
}

void SceneEngine::stageBegin() {
    staging_.clear(); // UI thread only; the audio callback never reads staging_
}

void SceneEngine::stageAdd(double start, double len, double srcOffset,
                           double fadeIn, double fadeOut, float gain) {
    Clip c;
    c.start = start < 0 ? 0 : start;
    c.len = len < 0 ? kMinClipLen : len;
    c.srcOffset = srcOffset < 0 ? 0 : srcOffset;
    c.fadeIn = fadeIn < 0 ? 0 : fadeIn;
    c.fadeOut = fadeOut < 0 ? 0 : fadeOut;
    c.gain = gain < 0 ? 0 : (gain > 1 ? 1 : gain);
    staging_.push_back(c);
}

void SceneEngine::commitStaged(int layerId) {
    // clipGain returns the FIRST clip in LIST order covering the playhead, so
    // list order decides which of two overlapping clips is heard. Sorting by
    // start time makes that deterministic (the earlier clip wins) instead of
    // depending on the order the UI happened to add them in.
    std::sort(staging_.begin(), staging_.end(),
              [](const Clip& a, const Clip& b) { return a.start < b.start; });
    std::lock_guard<std::mutex> lk(mtx_);
    if (Layer* l = findLayer(layerId)) {
        l->clips = staging_;   // single swap: the callback sees old OR new, never half
        l->activeClip = -1;    // re-derived on the next block
    }
    staging_.clear();
}

void SceneEngine::setLayerClipMode(int layerId, bool on) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (Layer* l = findLayer(layerId)) l->clipMode = on;
}

void SceneEngine::clearClips(int layerId) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (Layer* l = findLayer(layerId)) { l->clips.clear(); l->activeClip = -1; }
}

int SceneEngine::clipCount(int layerId) {
    std::lock_guard<std::mutex> lk(mtx_);
    Layer* l = findLayer(layerId);
    return l ? static_cast<int>(l->clips.size()) : 0;
}

void SceneEngine::setLayerLoop(int id, bool on) {
    std::lock_guard<std::mutex> lk(mtx_);
    for (auto& l : layers_) if (l.id == id) { l.loop = on; return; }
}

double SceneEngine::positionSec() {
    std::lock_guard<std::mutex> lk(mtx_);
    return sessionSec_;
}

// Caller must already hold mtx_. Split out so start() can re-derive file
// positions for the CURRENT playhead without taking the (non-recursive) lock a
// second time.
void SceneEngine::seekLocked(double sec) {
    sessionSec_ = sec < 0 ? 0 : sec;
    for (auto& l : layers_) {
        if (l.type == File) {
            const double local = sessionSec_ - l.tStart;
            long long p = local <= 0 ? 0 : static_cast<long long>(local * sr_);
            const long long n = static_cast<long long>(l.bufL.size());
            if (n > 0) { if (l.loop) p %= n; else if (p > n) p = n; }
            l.pos = p;
        }
    }
}

void SceneEngine::seekSec(double sec) {
    std::lock_guard<std::mutex> lk(mtx_);
    seekLocked(sec);
}

void SceneEngine::setLayerPosition(int id, double azimuth, double elevation, double distance) {
    std::lock_guard<std::mutex> lk(mtx_);
    for (auto& l : layers_) if (l.id == id) {
        l.az = azimuth; l.el = elevation; l.dist = distance;
        l.hrtf.setPosition(azimuth, elevation, distance);
        l.spatial = true;
        // farther sources are roomier: more reverb send with distance.
        const double dn = std::min(1.0, std::max(0.0, (distance - 0.2) / 2.8));
        l.revSend = static_cast<float>(0.08 + 0.42 * dn); // near ~dry .. far ~wet
        return;
    }
}

void SceneEngine::setLayerSpatial(int id, bool on) {
    std::lock_guard<std::mutex> lk(mtx_);
    for (auto& l : layers_) if (l.id == id) { l.spatial = on; return; }
}

void SceneEngine::setLayerOrbit(int id, bool on, double revsPerSec) {
    std::lock_guard<std::mutex> lk(mtx_);
    for (auto& l : layers_) if (l.id == id) { l.orbit = on; l.orbitRate = revsPerSec; return; }
}

void SceneEngine::setReverbAmount(float amount) {
    std::lock_guard<std::mutex> lk(mtx_);
    reverbAmount_ = amount < 0.0f ? 0.0f : (amount > 2.0f ? 2.0f : amount);
}

void SceneEngine::setLayerBinaural(int id, double carrier, double beat) {
    std::lock_guard<std::mutex> lk(mtx_);
    for (auto& l : layers_) if (l.id == id && l.type == Binaural) { l.bin.setCarrier(carrier); l.bin.setBeat(beat); return; }
}

void SceneEngine::removeLayer(int id) {
    std::lock_guard<std::mutex> lk(mtx_);
    layers_.erase(std::remove_if(layers_.begin(), layers_.end(),
                                 [id](const Layer& l) { return l.id == id; }), layers_.end());
}

void SceneEngine::clear() { std::lock_guard<std::mutex> lk(mtx_); layers_.clear(); }
int  SceneEngine::layerCount() { std::lock_guard<std::mutex> lk(mtx_); return static_cast<int>(layers_.size()); }

void SceneEngine::setVolumeLevel(int level) {
    std::lock_guard<std::mutex> lk(mtx_);
    if (level < 0) level = 0; if (level > 11) level = 11;
    volumeLevel_ = level;
    if (playing_) master_.setTarget(volumeGain(level));
}

bool SceneEngine::decodeFile(const char* path, std::vector<float>& outL, std::vector<float>& outR) {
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
    outL.resize(static_cast<size_t>(total));
    outR.resize(static_cast<size_t>(total));
    for (ma_uint64 i = 0; i < total; ++i) { outL[static_cast<size_t>(i)] = inter[static_cast<size_t>(i)*2]; outR[static_cast<size_t>(i)] = inter[static_cast<size_t>(i)*2+1]; }
    return true;
}

void SceneEngine::beginOffline() {
    std::lock_guard<std::mutex> lk(mtx_);
    offline_ = true; // export render: engine drives orbit so it bakes into the file
    master_.snapTo(volumeGain(volumeLevel_));
    reverb_.reset();
    sessionSec_ = 0.0; // export plays the timeline from the top
    for (auto& l : layers_) {
        l.pos = 0; l.osc.reset(); l.hrtf.reset(); l.wasActive = false;
        // Snap each layer's gain to what the envelope says AT t=0. Without this
        // the SmoothedValue still held the level from the last live playback and
        // spent ~20 ms ramping down to the fade-in — so every export opened with
        // a burst at full level instead of the fade the user drew.
        int idx = -1;
        l.gain.snapTo(l.level * clipGain(l, &idx));
        l.activeClip = idx;
    }
}

void SceneEngine::renderBlock(float* L, float* R, int frames) {
    std::lock_guard<std::mutex> lk(mtx_);
    ensureTemp(frames);
    for (int i = 0; i < frames; ++i) { L[i] = 0.0f; R[i] = 0.0f; revSend_[i] = 0.0f; }

    const double twoPi = 6.283185307179586;
    for (auto& l : layers_) {
        const bool sp = l.spatial; // 3D-placed: build mono, run the binaural placer
        // Timeline: a track is silent before its start and after its stop. Skip it
        // entirely while inactive so file tracks wait at their cue (pos stays put),
        // and drive its gain from the schedule envelope while active.
        int clipIdx = -1;
        const float env = clipGain(l, &clipIdx);
        // Silent when no clip covers the playhead (or the schedule says so). Skip
        // the whole track so file clips wait at their cue instead of running on.
        const bool active = (l.clips.empty() && !l.clipMode)
            ? !(sessionSec_ < l.tStart || (l.tStop > 0.0 && sessionSec_ >= l.tStop))
            : clipIdx >= 0;
        if (!active) {
            // Reset the 3D placer ON THE TRANSITION out of a clip. Skipping the
            // layer means its HRTF never runs, so its overlap-add FIFO keeps the
            // tail of the clip that just ended (~20 ms) and replays it at the
            // head of the NEXT clip — audible on every 3D-placed track.
            if (l.wasActive) { l.hrtf.reset(); l.wasActive = false; }
            l.gain.snapTo(0.0f);
            l.activeClip = -1;
            continue;
        }
        l.wasActive = true;
        l.activeClip = clipIdx;
        l.gain.setTarget(l.level * env);
        // Live orbit is driven smoothly from the UI; during an OFFLINE export the
        // UI isn't running, so the engine advances the orbit itself -> it bakes in.
        if (offline_ && sp && l.orbit && l.orbitRate != 0.0) {
            l.az -= l.orbitRate * twoPi * (static_cast<double>(frames) / sr_); // clockwise (match live UI)
            while (l.az > 3.14159265358979) l.az -= twoPi;
            while (l.az < -3.14159265358979) l.az += twoPi;
            l.hrtf.setPosition(l.az, l.el, l.dist); // distance/revSend unchanged
        }
        switch (l.type) {
            case Tone:
                if (sp) {
                    for (int i = 0; i < frames; ++i) tmpM_[i] = static_cast<float>(l.osc.next()) * l.gain.next();
                    l.hrtf.process(tmpM_.data(), L, R, frames, true);
                    for (int i = 0; i < frames; ++i) revSend_[i] += tmpM_[i] * l.revSend;
                } else {
                    for (int i = 0; i < frames; ++i) { const float s = static_cast<float>(l.osc.next()) * l.gain.next(); L[i] += s; R[i] += s; }
                }
                break;
            case Elem:
                l.elem.render(tmpM_.data(), frames); // raw mono instrument
                if (sp) {
                    for (int i = 0; i < frames; ++i) tmpM_[i] *= l.gain.next();
                    l.hrtf.process(tmpM_.data(), L, R, frames, true);
                    for (int i = 0; i < frames; ++i) revSend_[i] += tmpM_[i] * l.revSend;
                } else {
                    for (int i = 0; i < frames; ++i) { const float v = tmpM_[i] * l.gain.next(); L[i] += v; R[i] += v; }
                }
                break;
            case Binaural:
                // Already a two-ear effect — render stereo directly, never through
                // the mono 3D placer (that would collapse the binaural beat).
                for (int i = 0; i < frames; ++i) { tmpL_[i] = 0.0f; tmpR_[i] = 0.0f; }
                l.bin.render(tmpL_.data(), tmpR_.data(), frames);
                for (int i = 0; i < frames; ++i) { const float g = l.gain.next(); L[i] += tmpL_[i] * g; R[i] += tmpR_[i] * g; }
                break;
            case Scape:
                for (int i = 0; i < frames; ++i) { tmpL_[i] = 0.0f; tmpR_[i] = 0.0f; }
                l.scape.render(tmpL_.data(), tmpR_.data(), frames);
                if (sp) {
                    for (int i = 0; i < frames; ++i) { const float g = l.gain.next(); tmpM_[i] = (tmpL_[i] + tmpR_[i]) * 0.5f * g; }
                    l.hrtf.process(tmpM_.data(), L, R, frames, true);
                    for (int i = 0; i < frames; ++i) revSend_[i] += tmpM_[i] * l.revSend;
                } else {
                    for (int i = 0; i < frames; ++i) { const float g = l.gain.next(); L[i] += tmpL_[i] * g; R[i] += tmpR_[i] * g; }
                }
                break;
            case File: {
                const long long n = static_cast<long long>(l.bufL.size());
                // With clips, the read position is DERIVED from the playhead each
                // block rather than accumulated: clip offset + how far into the
                // clip we are. That makes it sample-accurate across seeks and
                // across jumps between clips, with no running counter to drift.
                if (l.activeClip >= 0 && l.activeClip < static_cast<int>(l.clips.size())) {
                    const Clip& c = l.clips[static_cast<size_t>(l.activeClip)];
                    const double srcSec = c.srcOffset + (sessionSec_ - c.start);
                    long long p = srcSec <= 0 ? 0 : static_cast<long long>(srcSec * sr_);
                    if (n > 0) { if (l.loop) p %= n; else if (p > n) p = n; }
                    l.pos = p;
                }
                if (sp) {
                    for (int i = 0; i < frames; ++i) {
                        float sl = 0, sr = 0;
                        if (n > 0) {
                            const long long p = l.pos + i;
                            if (p < n) { sl = l.bufL[static_cast<size_t>(p)]; sr = l.bufR[static_cast<size_t>(p)]; }
                            else if (l.loop) { sl = l.bufL[static_cast<size_t>(p % n)]; sr = l.bufR[static_cast<size_t>(p % n)]; }
                        }
                        tmpM_[i] = (sl + sr) * 0.5f * l.gain.next();
                    }
                    l.hrtf.process(tmpM_.data(), L, R, frames, true);
                    for (int i = 0; i < frames; ++i) revSend_[i] += tmpM_[i] * l.revSend;
                } else {
                    for (int i = 0; i < frames; ++i) {
                        float sl = 0, sr = 0;
                        if (n > 0) {
                            const long long p = l.pos + i;
                            if (p < n) { sl = l.bufL[static_cast<size_t>(p)]; sr = l.bufR[static_cast<size_t>(p)]; }
                            else if (l.loop) { sl = l.bufL[static_cast<size_t>(p % n)]; sr = l.bufR[static_cast<size_t>(p % n)]; }
                        }
                        const float g = l.gain.next();
                        L[i] += sl * g; R[i] += sr * g;
                    }
                }
                if (l.activeClip < 0) {   // legacy path only — clip mode re-derives it
                    l.pos += frames;
                    if (n > 0) { if (l.loop) l.pos %= n; else if (l.pos > n) l.pos = n; }
                }
                break;
            }
        }
    }

    sessionSec_ += static_cast<double>(frames) / sr_; // advance the shared playhead

    // shared room reverb on the 3D-placed sources -> externalization + distance
    reverb_.processAdd(revSend_.data(), L, R, frames, reverbAmount_);

    for (int i = 0; i < frames; ++i) {
        const float m = master_.next();
        L[i] = limiter_.process(L[i] * m);
        R[i] = limiter_.process(R[i] * m);
    }
}

void SceneEngine::renderInterleaved(float* out, int frames) {
    if (static_cast<int>(cbL_.size()) < frames) { cbL_.assign(frames, 0.0f); cbR_.assign(frames, 0.0f); }
    renderBlock(cbL_.data(), cbR_.data(), frames);
    for (int i = 0; i < frames; ++i) { out[2 * i] = cbL_[i]; out[2 * i + 1] = cbR_[i]; }
}

static void sceneCallback(ma_device* dev, void* out, const void* /*in*/, ma_uint32 n) {
    auto* self = static_cast<SceneEngine*>(dev->pUserData);
    if (self) self->renderInterleaved(static_cast<float*>(out), static_cast<int>(n));
}

bool SceneEngine::start() {
    if (playing_) return true;
    offline_ = false; // live playback: orbit is driven from the UI
    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format = ma_format_f32;
    cfg.playback.channels = 2;
    cfg.sampleRate = static_cast<ma_uint32>(sr_);
    cfg.dataCallback = sceneCallback;
    cfg.pUserData = this;
    cfg.performanceProfile = ma_performance_profile_conservative;
    cfg.periodSizeInMilliseconds = kOutPeriodMs;
    cfg.periods = kOutPeriods;
    cfg.aaudio.usage     = ma_aaudio_usage_media;     // phone volume buttons control it
    cfg.opensl.streamType = ma_opensl_stream_type_media;

    auto* dev = new ma_device();
    if (ma_device_init(nullptr, &cfg, dev) != MA_SUCCESS) { delete dev; return false; }
    { std::lock_guard<std::mutex> lk(mtx_); master_.setTimeMs(12.0); master_.snapTo(0.0f); master_.setTarget(volumeGain(volumeLevel_));
      // RESUME from wherever the playhead is, don't rewind to 0. This used to
      // force sessionSec_ = 0, which made it impossible to audition a section:
      // scrub to 2:30, press Play, and it snapped back to the top. The UI is
      // responsible for seeking to 0 when it wants a restart (it already does
      // that at end-of-track).
      seekLocked(sessionSec_); }
    if (ma_device_start(dev) != MA_SUCCESS) { ma_device_uninit(dev); delete dev; return false; }
    device_ = dev;
    playing_ = true;
    return true;
}

void SceneEngine::stop() {
    if (!device_) { playing_ = false; return; }
    { std::lock_guard<std::mutex> lk(mtx_); master_.setTimeMs(40.0); master_.setTarget(0.0f); }
    std::this_thread::sleep_for(std::chrono::milliseconds(70));
    auto* dev = static_cast<ma_device*>(device_);
    ma_device_uninit(dev);
    delete dev;
    device_ = nullptr;
    playing_ = false;
}

} // namespace sg
