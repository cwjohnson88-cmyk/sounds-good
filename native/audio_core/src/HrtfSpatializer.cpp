#include "sg/HrtfSpatializer.h"
#include "phonon.h"
#include <cmath>
#include <cstring>
#include <mutex>
#include <utility>
#include <algorithm>

namespace sg {

static const int kFrameSize = 512; // Steam Audio fixed processing block (~10.7ms @48k)

// Shared, process-global context + HRTF (creating an HRTF is expensive; one is
// enough for all sources). Created lazily, never released (lives for the app).
namespace {
IPLContext g_ctx = nullptr;
IPLHRTF    g_hrtf = nullptr;
int        g_hrtfSr = 0;
std::mutex g_mtx;

bool ensureGlobals(int sr) {
    std::lock_guard<std::mutex> lk(g_mtx);
    if (!g_ctx) {
        IPLContextSettings cs{};
        cs.version = STEAMAUDIO_VERSION;
        if (iplContextCreate(&cs, &g_ctx) != IPL_STATUS_SUCCESS) { g_ctx = nullptr; return false; }
    }
    if (!g_hrtf || g_hrtfSr != sr) {
        if (g_hrtf) iplHRTFRelease(&g_hrtf);
        IPLAudioSettings as{}; as.samplingRate = sr; as.frameSize = kFrameSize;
        IPLHRTFSettings hs{}; hs.type = IPL_HRTFTYPE_DEFAULT; hs.volume = 1.0f; hs.normType = IPL_HRTFNORMTYPE_NONE;
        if (iplHRTFCreate(g_ctx, &as, &hs, &g_hrtf) != IPL_STATUS_SUCCESS) { g_hrtf = nullptr; return false; }
        g_hrtfSr = sr;
    }
    return true;
}

// Per-source Steam Audio objects + SIMD-aligned scratch buffers (allocated by
// Steam Audio so the AVX paths don't fault on misaligned user memory).
struct Impl {
    IPLBinauralEffect effect = nullptr;
    IPLAudioBuffer    in{};
    IPLAudioBuffer    out{};
    bool              alloc = false;
};

void freeImpl(void* p) {
    if (!p) return;
    Impl* impl = static_cast<Impl*>(p);
    if (impl->alloc) { iplAudioBufferFree(g_ctx, &impl->in); iplAudioBufferFree(g_ctx, &impl->out); }
    if (impl->effect) iplBinauralEffectRelease(&impl->effect);
    delete impl;
}
} // namespace

static inline float onePoleCoef(double cutoff, double sr) {
    if (cutoff >= sr * 0.45) return 1.0f;
    return static_cast<float>(1.0 - std::exp(-6.283185307179586 * cutoff / sr));
}

void HrtfSpatializer::prepare(double sr) {
    sr_ = sr;
    if (!ensureGlobals(static_cast<int>(sr))) return;
    IPLAudioSettings as{}; as.samplingRate = static_cast<int>(sr); as.frameSize = kFrameSize;
    IPLBinauralEffectSettings es{}; es.hrtf = g_hrtf;
    Impl* impl = new Impl();
    if (iplBinauralEffectCreate(g_ctx, &as, &es, &impl->effect) != IPL_STATUS_SUCCESS) { delete impl; return; }
    iplAudioBufferAllocate(g_ctx, 1, kFrameSize, &impl->in);
    iplAudioBufferAllocate(g_ctx, 2, kFrameSize, &impl->out);
    impl->alloc = true;
    impl_ = impl;
    inFifo_.reserve(16384); outL_.reserve(16384); outR_.reserve(16384);
}

HrtfSpatializer::~HrtfSpatializer() {
    freeImpl(impl_);
    impl_ = nullptr;
}

HrtfSpatializer::HrtfSpatializer(HrtfSpatializer&& o) noexcept
    : impl_(o.impl_), sr_(o.sr_), dx_(o.dx_), dy_(o.dy_), dz_(o.dz_),
      airCoef_(o.airCoef_), airLp_(o.airLp_), distGain_(o.distGain_),
      inFifo_(std::move(o.inFifo_)), outL_(std::move(o.outL_)), outR_(std::move(o.outR_)) {
    o.impl_ = nullptr; // source no longer owns the handle
}

HrtfSpatializer& HrtfSpatializer::operator=(HrtfSpatializer&& o) noexcept {
    if (this != &o) {
        freeImpl(impl_);
        impl_ = o.impl_; o.impl_ = nullptr;
        sr_ = o.sr_; dx_ = o.dx_; dy_ = o.dy_; dz_ = o.dz_;
        airCoef_ = o.airCoef_; airLp_ = o.airLp_; distGain_ = o.distGain_;
        inFifo_ = std::move(o.inFifo_); outL_ = std::move(o.outL_); outR_ = std::move(o.outR_);
    }
    return *this;
}

void HrtfSpatializer::setPosition(double az, double el, double dist) {
    const double ce = std::cos(el);
    dx_ = static_cast<float>(std::sin(az) * ce);   // +x = right
    dy_ = static_cast<float>(std::sin(el));        // +y = up
    dz_ = static_cast<float>(-std::cos(az) * ce);  // -z = front
    const double airCut = std::max(2500.0, std::min(19000.0, 19000.0 - (dist - 1.0) * 8000.0));
    airCoef_ = onePoleCoef(airCut, sr_);
    // Gentle distance taper on the DIRECT sound (the room reverb carries most of
    // the distance impression, so this stays mild). Orbiting at fixed distance is
    // unaffected; only moving in/out changes it.
    const double dn = std::min(1.0, std::max(0.0, (dist - 0.2) / 2.8)); // 0 near .. 1 far
    distGain_ = static_cast<float>(1.0 - 0.40 * dn); // 1.0 near -> 0.6 far
}

void HrtfSpatializer::reset() {
    inFifo_.clear(); outL_.clear(); outR_.clear(); airLp_ = 0.0f;
    if (impl_) { Impl* impl = static_cast<Impl*>(impl_); if (impl->effect) iplBinauralEffectReset(impl->effect); }
}

void HrtfSpatializer::process(const float* monoIn, float* outL, float* outR, int frames, bool add) {
    if (!impl_) { // Steam Audio unavailable — passthrough so it's never silent
        for (int i = 0; i < frames; ++i) { const float v = monoIn[i]; if (add) { outL[i] += v; outR[i] += v; } else { outL[i] = v; outR[i] = v; } }
        return;
    }
    Impl* impl = static_cast<Impl*>(impl_);

    // distance air-absorption, then queue mono input
    for (int i = 0; i < frames; ++i) { airLp_ += airCoef_ * (monoIn[i] - airLp_); inFifo_.push_back(airLp_); }

    while (static_cast<int>(inFifo_.size()) >= kFrameSize) {
        std::memcpy(impl->in.data[0], inFifo_.data(), sizeof(float) * kFrameSize);
        inFifo_.erase(inFifo_.begin(), inFifo_.begin() + kFrameSize);
        IPLBinauralEffectParams p{};
        p.direction = IPLVector3{ dx_, dy_, dz_ };
        p.interpolation = IPL_HRTFINTERPOLATION_BILINEAR;
        p.spatialBlend = 1.0f;
        p.hrtf = g_hrtf;
        p.peakDelays = nullptr;
        iplBinauralEffectApply(impl->effect, &p, &impl->in, &impl->out);
        outL_.insert(outL_.end(), impl->out.data[0], impl->out.data[0] + kFrameSize);
        outR_.insert(outR_.end(), impl->out.data[1], impl->out.data[1] + kFrameSize);
    }

    const int avail = static_cast<int>(std::min<size_t>(static_cast<size_t>(frames), outL_.size()));
    const float g = distGain_;
    for (int i = 0; i < frames; ++i) {
        const float l = (i < avail ? outL_[static_cast<size_t>(i)] : 0.0f) * g;
        const float r = (i < avail ? outR_[static_cast<size_t>(i)] : 0.0f) * g;
        if (add) { outL[i] += l; outR[i] += r; } else { outL[i] = l; outR[i] = r; }
    }
    if (avail > 0) {
        outL_.erase(outL_.begin(), outL_.begin() + avail);
        outR_.erase(outR_.begin(), outR_.begin() + avail);
    }
}

} // namespace sg
