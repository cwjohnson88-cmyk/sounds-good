// SG 432 System Tuner — minimal VST2-compatible effect plugin.
//
// Purpose: system-wide sound control on Windows. Loaded by Equalizer APO's
// VSTPlugin command (driver-level audio processing object host), so EVERY app's
// audio (Spotify, YouTube, games...) passes through it before the speakers.
//
// Chain (mirrors the app's FilePlayer): 432/440 pitch retune (Signalsmith
// Stretch) -> 6-band ParametricEq -> "Space" (mid/side widen + Freeverb room).
//
// LIVE SETTINGS: the plugin watches `sg432_settings.txt` next to its own DLL
// (polled every 500 ms on a tiny thread). The Sounds Great desktop app writes
// that file when the user moves the EQ/room controls — changes apply in-place,
// no plugin reload, no audio dropout. Format: key=value lines
//   eq0..eq5 = band gain dB (-12..12)   [60/200/600/2k/6k/12k]
//   space    = room amount 0..1 (0 = off)
//
// The plugin ABI below is a minimal clean-room implementation of the de-facto
// VST2 AEffect interface (no Steinberg SDK code). Only the opcodes Equalizer
// APO / simple hosts actually use are implemented; everything else returns 0.

#define NOMINMAX  // windows.h min/max macros break std::max/std::clamp
#include <windows.h>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>
#include <array>
#include <atomic>
#include <thread>
#include <algorithm>
#include <immintrin.h>

#include "signalsmith-stretch.h"
#include "sg/Eq.h"
#include "sg/Reverb.h"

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

// ---- settings file ----

static std::string dllDirectory() {
    HMODULE mod = nullptr;
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                       GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCSTR>(&dllDirectory), &mod);
    char path[MAX_PATH] = {0};
    GetModuleFileNameA(mod, path, MAX_PATH);
    std::string s(path);
    size_t slash = s.find_last_of("\\/");
    return slash == std::string::npos ? std::string(".") : s.substr(0, slash);
}

struct Settings {
    std::array<std::atomic<float>, 6> eq{};   // dB
    std::atomic<float> space{0.0f};           // 0..1
    std::atomic<uint32_t> version{0};         // bumped on every (re)load
};

static void loadSettingsFile(const std::string& path, Settings& out) {
    FILE* f = nullptr;
    if (fopen_s(&f, path.c_str(), "r") != 0 || !f) return;
    char line[256];
    while (fgets(line, sizeof(line), f)) {
        int band; float v;
        if (sscanf_s(line, "eq%d=%f", &band, &v) == 2) {
            if (band >= 0 && band < 6) out.eq[band].store(std::clamp(v, -12.0f, 12.0f));
        } else if (sscanf_s(line, "space=%f", &v) == 1) {
            out.space.store(std::clamp(v, 0.0f, 1.0f));
        }
    }
    fclose(f);
    out.version.fetch_add(1);
}

struct Sg432 {
    signalsmith::stretch::SignalsmithStretch<float> stretch;
    sg::ParametricEq eq;
    sg::Reverb reverb;
    float sampleRate = 48000.0f;
    int latencySamples = 0;
    std::vector<float> scratchL, scratchR, spaceMono;

    // live settings
    Settings settings;
    uint32_t appliedVersion = 0;
    float spaceTarget = 0.0f;
    float spaceAmt = 0.0f;          // smoothed toward target (click-free)
    std::string settingsPath;
    std::thread watcher;
    std::atomic<bool> stopWatcher{false};

    Sg432() {
        settingsPath = dllDirectory() + "\\sg432_settings.txt";
        loadSettingsFile(settingsPath, settings);   // initial read (may be absent)
        watcher = std::thread([this] {
            FILETIME last{};
            for (;;) {
                for (int i = 0; i < 10; ++i) {      // 10 x 50ms, responsive shutdown
                    if (stopWatcher.load()) return;
                    Sleep(50);
                }
                WIN32_FILE_ATTRIBUTE_DATA fad;
                if (GetFileAttributesExA(settingsPath.c_str(), GetFileExInfoStandard, &fad)) {
                    if (CompareFileTime(&fad.ftLastWriteTime, &last) != 0) {
                        last = fad.ftLastWriteTime;
                        loadSettingsFile(settingsPath, settings);
                    }
                }
            }
        });
    }

    ~Sg432() {
        stopWatcher.store(true);
        if (watcher.joinable()) watcher.join();
    }

    void configureFor(float sr) {
        sampleRate = sr;
        // Block size chosen EMPIRICALLY (stretch config matrix, see repo history):
        //   0.12s (presetDefault): +0.15..+0.55 Hz error, 120 ms latency
        //   0.09s               : -0.08..+0.12 Hz error,  90 ms latency  <- best
        //   0.06s               : +1.3..+2.0  Hz error,   60 ms latency (off-pitch!)
        // 0.09s is BOTH the most accurate and lower-latency than the default.
        const int block = std::max(256, static_cast<int>(sr * 0.09f));
        const int interval = std::max(64, block / 4);
        stretch.configure(2, block, interval, /*splitComputation=*/false);
        stretch.setTransposeFactor(432.0f / 440.0f);
        latencySamples = stretch.inputLatency() + stretch.outputLatency();
        eq.setSampleRate(sr);
        eq.reset();
        reverb.setSampleRate(sr);   // same room voicing as the app's FilePlayer
        reverb.setRoomSize(0.7f);
        reverb.setDamping(0.5f);
        reverb.reset();
        appliedVersion = 0;         // force re-apply of gains at the new rate
    }

    void applySettingsIfChanged() {
        const uint32_t v = settings.version.load();
        if (v == appliedVersion) return;
        appliedVersion = v;
        float g[6];
        for (int i = 0; i < 6; ++i) g[i] = settings.eq[i].load();
        eq.setGains(g, 6);
        spaceTarget = settings.space.load();
    }

    void process(float** in, float** out, int n) {
        // Flush denormals in this thread (driver-level DSP hygiene).
        _mm_setcsr(_mm_getcsr() | 0x8040);
        if (static_cast<int>(scratchL.size()) < n) {
            scratchL.resize(n); scratchR.resize(n); spaceMono.resize(n);
        }
        applySettingsIfChanged();
        std::memcpy(scratchL.data(), in[0], sizeof(float) * n);
        std::memcpy(scratchR.data(), in[1] ? in[1] : in[0], sizeof(float) * n);
        float* ins[2] = { scratchL.data(), scratchR.data() };
        float* L = out[0];
        float* R = out[1] ? out[1] : out[0];
        float* outs[2] = { L, R };
        stretch.process(ins, n, outs, n);
        eq.process(L, R, n);
        // Space: identical recipe to the app's FilePlayer (mid/side widen +
        // Freeverb room). Amount smoothed per block so file updates are
        // click-free; skip entirely when (near) zero.
        spaceAmt += 0.15f * (spaceTarget - spaceAmt);
        const float amt = spaceAmt;
        if (amt > 0.003f) {
            for (int i = 0; i < n; ++i) spaceMono[i] = (L[i] + R[i]) * 0.5f;
            const float w = 1.0f + amt * 0.5f; // gentle mid/side widening
            for (int i = 0; i < n; ++i) {
                const float mid = (L[i] + R[i]) * 0.5f;
                const float side = (L[i] - R[i]) * 0.5f * w;
                L[i] = mid + side; R[i] = mid - side;
            }
            reverb.processAdd(spaceMono.data(), L, R, n, amt * 0.55f);
        }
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
        case opMainsChanged: if (p && val == 1) { p->stretch.reset(); p->eq.reset(); p->reverb.reset(); } return 0;
        case opGetEffectName: copyName(ptr, "SG 432 System Tuner"); return 1;
        case opGetVendorString: copyName(ptr, "Sounds Great"); return 1;
        case opGetProductString: copyName(ptr, "SG 432"); return 1;
        case opGetVendorVersion: return 1100;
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
    fx->version = 1100;
    fx->processReplacing = processReplacing;
    return fx;
}
