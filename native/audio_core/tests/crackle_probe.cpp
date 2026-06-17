// Diagnostic probe for the Sleep/Drift "crackle/tick" the user hears when a
// binaural bed + Space (reverb) run together. Renders the exact scenario offline
// and measures: level envelope over time (resonance buildup), sample-to-sample
// discontinuities (clicks), and how hard the limiter is working. Offline render
// can't reproduce a realtime CPU-deadline miss (denormals) — but if the SAMPLES
// themselves are bad (growing level / clipping / clicks) it's a signal bug, and
// if they're clean the crackle is a realtime/CPU issue (denormals) instead.
#include "sg/capi.h"
#include "sg/WavWriter.h"
#include <vector>
#include <cmath>
#include <cstdio>
#include <algorithm>

using namespace sg;

static void probe(const char* tag, bool bed, bool space, int seconds, const char* wav, int scape = -1) {
    const int sr = 48000, n = sr * seconds;
    sg_drift* d = sg_drift_create(sr);
    sg_drift_set_scape(d, scape);              // -1 = none
    sg_drift_set_bed(d, bed ? 1 : 0, 2.0, 0.5f); // delta bed, healthy level
    if (space) { sg_drift_set_space(d, 1); sg_drift_set_space_amount(d, 0.6f); }
    sg_drift_set_volume(d, 9);
    std::vector<float> L(n), R(n);
    int done = 0;
    while (done < n) { int f = std::min(1024, n - done); sg_drift_render_offline(d, L.data()+done, R.data()+done, f); done += f; }
    sg_drift_destroy(d);
    if (wav) writeWavStereo16(wav, L, R, sr);

    // Per-second peak (resonance buildup?)
    std::printf("[%s] per-second peak:", tag);
    for (int s = 0; s < seconds; ++s) {
        double pk = 0;
        for (int i = s*sr; i < (s+1)*sr; ++i) pk = std::max(pk, (double)std::fabs(L[i]));
        std::printf(" %.2f", pk);
    }
    std::printf("\n");

    // Max sample-to-sample jump (click detector) + where it happens.
    double maxJump = 0; int at = 0;
    for (int i = 1; i < n; ++i) {
        double dj = std::fabs((double)L[i] - L[i-1]);
        if (dj > maxJump) { maxJump = dj; at = i; }
    }
    // Count near-ceiling samples (limiter pinned -> distortion).
    long pinned = 0; for (int i = 0; i < n; ++i) if (std::fabs(L[i]) > 0.95) ++pinned;
    std::printf("[%s] maxJump=%.4f at %.2fs   nearCeiling=%.2f%%\n",
                tag, maxJump, at/(double)sr, 100.0*pinned/n);

    // Hunt for SMALL RECURRING ticks: a 2nd-difference spike is a kink the ear
    // hears as a faint tick even when the 1st difference is small. List the first
    // several above a low threshold + their spacing (periodic == a real artifact).
    const double thr = 0.004;
    int prevAt = -1, shown = 0, count = 0;
    std::printf("[%s] kinks>|%.3f|:", tag, thr);
    for (int i = 2; i < n; ++i) {
        double d2 = std::fabs((double)L[i] - 2.0*L[i-1] + L[i-2]);
        if (d2 > thr) {
            ++count;
            if (shown < 12) { std::printf(" %.3fs(+%dms)", i/(double)sr, prevAt<0?0:(i-prevAt)*1000/sr); ++shown; }
            prevAt = i;
        }
    }
    std::printf("   total=%d\n", count);
}

int main() {
    std::printf("== Drift crackle probe ==\n");
    probe("bed-only",   true,  false, 10, nullptr);
    probe("space-only", false, true,  10, nullptr);
    probe("bed+space",  true,  true,  10, "out/crackle_bed_space.wav");
    probe("bed+space-30s", true, true, 30, nullptr); // long run: does it grow?
    probe("rain+bed+space", true, true, 15, "out/crackle_full.wav", 0); // full realistic mix
    return 0;
}
