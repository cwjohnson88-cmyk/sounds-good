// Offline verification host for sg432_vst.dll.
// Loads the DLL exactly like a VST2 host, streams a 440 Hz sine through
// processReplacing in small chunks, then PROVES the output is 432 Hz
// (rising-zero-crossing frequency estimate) and measures the real latency.
// Exit 0 = all checks pass.

#include <windows.h>
#include <cstdint>
#include <cstdio>
#include <cmath>
#include <vector>

struct AEffect;
typedef intptr_t (*audioMasterCallback)(AEffect*, int32_t, int32_t, intptr_t, void*, float);
typedef intptr_t (*DispatcherProc)(AEffect*, int32_t, int32_t, intptr_t, void*, float);
typedef void (*ProcessProc)(AEffect*, float**, float**, int32_t);
typedef void (*ProcessDoubleProc)(AEffect*, double**, double**, int32_t);
typedef void (*SetParameterProc)(AEffect*, int32_t, float);
typedef float (*GetParameterProc)(AEffect*, int32_t);

struct AEffect {
    int32_t magic;
    DispatcherProc dispatcher;
    ProcessProc process;
    SetParameterProc setParameter;
    GetParameterProc getParameter;
    int32_t numPrograms, numParams, numInputs, numOutputs;
    int32_t flags;
    intptr_t resvd1, resvd2;
    int32_t initialDelay;
    int32_t realQualities, offQualities;
    float ioRatio;
    void* object;
    void* user;
    int32_t uniqueID, version;
    ProcessProc processReplacing;
    ProcessDoubleProc processDoubleReplacing;
    char future[56];
};

typedef AEffect* (*PluginMain)(audioMasterCallback);

static intptr_t hostCallback(AEffect*, int32_t opcode, int32_t, intptr_t, void*, float) {
    if (opcode == 1) return 2400; // audioMasterVersion
    return 0;
}

// Frequency estimate from rising zero crossings over [t0,t1) seconds.
static double estimateHz(const std::vector<float>& x, double sr, double t0, double t1) {
    size_t a = static_cast<size_t>(t0 * sr), b = static_cast<size_t>(t1 * sr);
    if (b > x.size()) b = x.size();
    double first = -1, last = -1; long crossings = 0;
    for (size_t i = a + 1; i < b; ++i) {
        if (x[i - 1] <= 0.0f && x[i] > 0.0f) {
            // linear-interpolated crossing time
            double frac = -x[i - 1] / double(x[i] - x[i - 1]);
            double t = (i - 1 + frac) / sr;
            if (first < 0) first = t;
            last = t;
            ++crossings;
        }
    }
    if (crossings < 2) return 0.0;
    return (crossings - 1) / (last - first);
}

static bool runAtRate(PluginMain entry, double sr, double* outLatencyMs) {
    AEffect* fx = entry(hostCallback);
    if (!fx || fx->magic != 0x56737450) { printf("FAIL: bad AEffect magic\n"); return false; }

    fx->dispatcher(fx, 10, 0, 0, nullptr, static_cast<float>(sr)); // setSampleRate
    fx->dispatcher(fx, 11, 0, 512, nullptr, 0);                    // setBlockSize
    fx->dispatcher(fx, 12, 0, 1, nullptr, 0);                      // mainsChanged: resume

    const double secs = 8.0;
    const int total = static_cast<int>(sr * secs);
    std::vector<float> inL(total), inR(total), outL(total, 0), outR(total, 0);
    for (int i = 0; i < total; ++i) {
        float s = 0.5f * static_cast<float>(sin(2.0 * 3.14159265358979 * 440.0 * i / sr));
        inL[i] = inR[i] = s;
    }

    const int chunk = 512;
    for (int off = 0; off < total; off += chunk) {
        int n = (total - off < chunk) ? (total - off) : chunk;
        float* ins[2] = { inL.data() + off, inR.data() + off };
        float* outs[2] = { outL.data() + off, outR.data() + off };
        fx->processReplacing(fx, ins, outs, n);
    }

    // Latency: first sample of audible output.
    int firstLoud = -1;
    for (int i = 0; i < total; ++i) { if (fabsf(outL[i]) > 0.005f) { firstLoud = i; break; } }
    double latMs = firstLoud >= 0 ? 1000.0 * firstLoud / sr : -1;
    double reportedMs = 1000.0 * fx->initialDelay / sr;
    if (outLatencyMs) *outLatencyMs = latMs;

    // Frequency checks on the steady middle.
    double fIn = estimateHz(inL, sr, 4.0, 7.0);
    double fOut = estimateHz(outL, sr, 4.0, 7.0);

    // RMS sanity (not silent, not clipped).
    double rms = 0; int cnt = 0;
    for (int i = static_cast<int>(4 * sr); i < static_cast<int>(7 * sr); ++i) { rms += outL[i] * outL[i]; ++cnt; }
    rms = sqrt(rms / cnt);

    printf("  [%d Hz] input measured %.3f Hz | output measured %.3f Hz | target 432.000\n",
           static_cast<int>(sr), fIn, fOut);
    printf("  [%d Hz] latency: measured %.1f ms, plugin reports %.1f ms | steady RMS %.3f\n",
           static_cast<int>(sr), latMs, reportedMs, rms);

    bool ok = true;
    if (fabs(fIn - 440.0) > 0.5) { printf("FAIL: input measurement sanity (%.3f != 440)\n", fIn); ok = false; }
    if (fabs(fOut - 432.0) > 0.7) { printf("FAIL: output not 432 (%.3f)\n", fOut); ok = false; }
    if (rms < 0.1 || rms > 0.8) { printf("FAIL: output level abnormal (rms %.3f)\n", rms); ok = false; }
    if (latMs < 0 || latMs > 150.0) { printf("FAIL: latency out of bounds (%.1f ms)\n", latMs); ok = false; }

    fx->dispatcher(fx, 1, 0, 0, nullptr, 0); // close
    return ok;
}

int main() {
    HMODULE lib = LoadLibraryA("sg432_vst.dll");
    if (!lib) { printf("FAIL: cannot load sg432_vst.dll\n"); return 1; }
    PluginMain entry = reinterpret_cast<PluginMain>(GetProcAddress(lib, "VSTPluginMain"));
    if (!entry) { printf("FAIL: VSTPluginMain not exported\n"); return 1; }

    bool ok = true; double lat48 = 0, lat44 = 0;
    printf("SG 432 System Tuner verification\n");
    ok &= runAtRate(entry, 48000.0, &lat48);
    ok &= runAtRate(entry, 44100.0, &lat44);
    printf(ok ? "ALL PASS\n" : "FAILED\n");
    return ok ? 0 : 1;
}
