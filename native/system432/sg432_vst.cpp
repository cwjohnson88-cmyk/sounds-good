// SG 432 System Tuner — minimal VST2-compatible effect plugin.
//
// Purpose: system-wide 432 Hz retune on Windows. Loaded by Equalizer APO's
// VSTPlugin command (driver-level audio processing object host), so EVERY app's
// audio (Spotify, YouTube, games...) passes through it before the speakers.
// DSP = the same vendored Signalsmith Stretch used by the app's FilePlayer, at a
// fixed transpose of 432/440 (-31.77 cents), stereo, real-time.
//
// The plugin ABI below is a minimal clean-room implementation of the de-facto
// VST2 AEffect interface (no Steinberg SDK code). Only the opcodes Equalizer
// APO / simple hosts actually use are implemented; everything else returns 0.

#include <cstdint>
#include <cstring>
#include <vector>
#include <algorithm>
#include <immintrin.h>

#include "signalsmith-stretch.h"

struct AEffect; // fwd

typedef intptr_t (*audioMasterCallback)(AEffect*, int32_t, int32_t, intptr_t, void*, float);
typedef intptr_t (*DispatcherProc)(AEffect*, int32_t, int32_t, intptr_t, void*, float);
typedef void (*ProcessProc)(AEffect*, float**, float**, int32_t);
typedef void (*ProcessDoubleProc)(AEffect*, double**, double**, int32_t);
typedef void (*SetParameterProc)(AEffect*, int32_t, float);
typedef float (*GetParameterProc)(AEffect*, int32_t);

// VST 2.4 AEffect layout (8-byte default alignment on Win x64 matches the SDK).
struct AEffect {
    int32_t magic;                    // 'VstP'
    DispatcherProc dispatcher;
    ProcessProc process;              // deprecated accumulating path
    SetParameterProc setParameter;
    GetParameterProc getParameter;
    int32_t numPrograms;
    int32_t numParams;
    int32_t numInputs;
    int32_t numOutputs;
    int32_t flags;
    intptr_t resvd1;
    intptr_t resvd2;
    int32_t initialDelay;             // latency in samples (host PDC)
    int32_t realQualities;            // deprecated
    int32_t offQualities;             // deprecated
    float ioRatio;                    // deprecated
    void* object;                     // -> Sg432 instance
    void* user;
    int32_t uniqueID;
    int32_t version;
    ProcessProc processReplacing;
    ProcessDoubleProc processDoubleReplacing;
    char future[56];
};

static const int32_t kVstMagic = 0x56737450;      // 'VstP'
static const int32_t kFlagCanReplacing = 1 << 4;  // effFlagsCanReplacing

// Opcodes we honor.
enum {
    opClose = 1,
    opGetProgramName = 5,
    opSetSampleRate = 10,
    opSetBlockSize = 11,
    opMainsChanged = 12,
    opGetEffectName = 45,
    opGetVendorString = 47,
    opGetProductString = 48,
    opGetVendorVersion = 49,
    opGetVstVersion = 58,
};

struct Sg432 {
    signalsmith::stretch::SignalsmithStretch<float> stretch;
    float sampleRate = 48000.0f;
    int latencySamples = 0;
    std::vector<float> scratchL, scratchR;   // input copy (host may alias in==out)

    void configureFor(float sr) {
        sampleRate = sr;
        // Block size chosen EMPIRICALLY (see tools history / stretch matrix test):
        //   0.12s (presetDefault): +0.15..+0.55 Hz error, 120 ms latency
        //   0.09s               : -0.08..+0.12 Hz error,  90 ms latency  <- best
        //   0.06s               : +1.3..+2.0  Hz error,   60 ms latency (off-pitch!)
        // 0.09s is BOTH the most accurate and lower-latency than the default.
        // splitComputation=false: it raised reported latency 25% in measurements.
        const int block = std::max(256, static_cast<int>(sr * 0.09f));
        const int interval = std::max(64, block / 4);
        stretch.configure(2, block, interval, /*splitComputation=*/false);
        stretch.setTransposeFactor(432.0f / 440.0f);
        latencySamples = stretch.inputLatency() + stretch.outputLatency();
    }

    void process(float** in, float** out, int n) {
        // Flush denormals in this thread (driver-level DSP hygiene).
        _mm_setcsr(_mm_getcsr() | 0x8040);
        if (static_cast<int>(scratchL.size()) < n) { scratchL.resize(n); scratchR.resize(n); }
        std::memcpy(scratchL.data(), in[0], sizeof(float) * n);
        std::memcpy(scratchR.data(), in[1] ? in[1] : in[0], sizeof(float) * n);
        float* ins[2] = { scratchL.data(), scratchR.data() };
        float* outs[2] = { out[0], out[1] ? out[1] : out[0] };
        stretch.process(ins, n, outs, n);
    }
};

static void copyName(void* dst, const char* s) {
    if (dst) { std::strncpy(static_cast<char*>(dst), s, 31); static_cast<char*>(dst)[31] = 0; }
}

static intptr_t dispatcher(AEffect* fx, int32_t op, int32_t /*idx*/, intptr_t val, void* ptr, float opt) {
    Sg432* p = static_cast<Sg432*>(fx->object);
    switch (op) {
        case opClose: delete p; fx->object = nullptr; delete fx; return 0;
        case opGetProgramName: copyName(ptr, "432"); return 0;
        case opSetSampleRate: if (p && opt > 0) { p->configureFor(opt); fx->initialDelay = p->latencySamples; } return 0;
        case opSetBlockSize: return 0;
        case opMainsChanged: if (p && val == 1) p->stretch.reset(); return 0;
        case opGetEffectName: copyName(ptr, "SG 432 System Tuner"); return 1;
        case opGetVendorString: copyName(ptr, "Sounds Great"); return 1;
        case opGetProductString: copyName(ptr, "SG 432"); return 1;
        case opGetVendorVersion: return 1000;
        case opGetVstVersion: return 2400;
        default: return 0;
    }
}

static void processReplacing(AEffect* fx, float** in, float** out, int32_t n) {
    Sg432* p = static_cast<Sg432*>(fx->object);
    if (p && n > 0) p->process(in, out, n);
}

// Deprecated accumulating path: render to temp then add.
static void processAccumulating(AEffect* fx, float** in, float** out, int32_t n) {
    Sg432* p = static_cast<Sg432*>(fx->object);
    if (!p || n <= 0) return;
    static thread_local std::vector<float> tl, tr;
    if (static_cast<int>(tl.size()) < n) { tl.resize(n); tr.resize(n); }
    float* tmp[2] = { tl.data(), tr.data() };
    p->process(in, tmp, n);
    for (int i = 0; i < n; ++i) { out[0][i] += tl[i]; if (out[1]) out[1][i] += tr[i]; }
}

static void setParameter(AEffect*, int32_t, float) {}
static float getParameter(AEffect*, int32_t) { return 0.0f; }

extern "C" __declspec(dllexport) AEffect* VSTPluginMain(audioMasterCallback /*audioMaster*/) {
    Sg432* p = new Sg432();
    p->configureFor(48000.0f);

    AEffect* fx = new AEffect();
    std::memset(fx, 0, sizeof(AEffect));
    fx->magic = kVstMagic;
    fx->dispatcher = dispatcher;
    fx->process = processAccumulating;
    fx->setParameter = setParameter;
    fx->getParameter = getParameter;
    fx->numPrograms = 1;
    fx->numParams = 0;
    fx->numInputs = 2;
    fx->numOutputs = 2;
    fx->flags = kFlagCanReplacing;
    fx->initialDelay = p->latencySamples;
    fx->ioRatio = 1.0f;
    fx->object = p;
    fx->uniqueID = 0x53673432;  // 'Sg42'
    fx->version = 1000;
    fx->processReplacing = processReplacing;
    return fx;
}
