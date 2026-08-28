// PROOF that rapid track/tuning changes don't stack decode workers into an
// out-of-memory death.
//
// Each ~2-minute stereo track is ~46 MB per full buffer, and a pitch-render
// holds two of them for ~1.5 s (the render sleeps 2 ms per chunk so it doesn't
// starve the audio thread). Before the fix, every retune/skip spawned a worker
// with no way to cancel, so hammering them stacked dozens of live 90 MB workers
// and the process sailed past the low-memory killer (~600 MB was seen in
// ApplicationExitInfo on the Redmi). This fires a burst of retunes and checks
// the peak working set stays bounded — i.e. superseded workers bail and free
// promptly instead of piling up.
#include "sg/capi.h"
#include "sg/WavWriter.h"
#include <vector>
#include <cmath>
#include <cstdio>
#include <thread>
#include <chrono>

#if defined(_WIN32)
#include <windows.h>
#include <psapi.h>
static double peakWorkingSetMB() {
    PROCESS_MEMORY_COUNTERS pmc{};
    if (GetProcessMemoryInfo(GetCurrentProcess(), &pmc, sizeof(pmc)))
        return pmc.PeakWorkingSetSize / (1024.0 * 1024.0);
    return -1.0;
}
#else
#include <sys/resource.h>
static double peakWorkingSetMB() {
    struct rusage ru{};
    getrusage(RUSAGE_SELF, &ru);
    return ru.ru_maxrss / 1024.0; // Linux reports KB
}
#endif

int main() {
    const int sr = 48000;
    const double secs = 120.0;              // ~46 MB per channel buffer
    const int n = static_cast<int>(secs * sr);
    std::printf("Sounds Great — memory stress (rapid retune, %.0fs source)\n", secs);

    // A simple tone source is enough — the cost is the buffers, not the content.
    std::vector<float> src(n);
    for (int i = 0; i < n; ++i) src[i] = std::sin(6.28318 * 220.0 * i / sr) * 0.5f;
    if (!sg::writeWavStereo16("out/stress_src.wav", src, src, sr)) {
        std::printf("FAIL: could not write source\n");
        return 1;
    }

    sg_music* m = sg_music_create(sr);
    if (!sg_music_load(m, "out/stress_src.wav")) { std::printf("FAIL: load\n"); return 1; }

    const double before = peakWorkingSetMB();
    std::printf("  peak before the burst: %.0f MB\n", before);

    // Hammer: alternate 432/440 and re-arm the preload as fast as we can, exactly
    // the shape of a user mashing skip with 432 on. Each call spawns a worker;
    // the point is that the OLD ones must bail, not accumulate.
    for (int i = 0; i < 40; ++i) {
        sg_music_set_tuning(m, (i & 1) ? 440.0 : 432.0);
        sg_music_preload(m, "out/stress_src.wav");
        std::this_thread::sleep_for(std::chrono::milliseconds(20));
    }
    // Let the last few settle.
    for (int i = 0; i < 30 && sg_music_is_rendering(m); ++i)
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
    std::this_thread::sleep_for(std::chrono::milliseconds(500));

    const double after = peakWorkingSetMB();
    const double oneBuf = secs * sr * 2 /*ch*/ * 4 /*float*/ / (1024.0 * 1024.0);
    std::printf("  one full stereo buffer: %.0f MB\n", oneBuf);
    std::printf("  peak after 40 rapid retunes: %.0f MB\n", after);

    // If superseded workers stacked, 40 of them at ~2x oneBuf would be gigabytes.
    // Bounded means they bailed: allow generous headroom over a handful of live
    // buffers (current + preload + a couple mid-flight) but nowhere near a stack
    // of 40.
    const double bound = before + 8.0 * oneBuf;
    const bool ok = after < bound;
    std::printf("  bound (before + 8 buffers = %.0f MB): %s\n", bound, ok ? "PASS" : "FAIL");
    sg_music_destroy(m);

    std::printf(ok ? "\nmem_stress_test PASS — workers bail, memory stays bounded\n"
                   : "\nmem_stress_test FAILED — decode workers are stacking\n");
    return ok ? 0 : 1;
}
