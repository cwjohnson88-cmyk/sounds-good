// Clips: can ONE track's sound enter and leave several times in a session?
//
// The old engine gave each track a single start/stop, so a sound appeared once.
// This checks the clip list end to end: a tone track placed at 1-2 s and again
// at 4-5 s must be audible in exactly those windows and silent between them,
// with the gaps genuinely silent rather than quiet.
#include "sg/capi.h"
#include <vector>
#include <cmath>
#include <cstdio>
#include <algorithm>

static int failures = 0;
static void check(bool ok, const char* what) {
    std::printf("  [%s] %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) ++failures;
}

// Loudness of one second of the rendered mix.
static double rmsAt(const std::vector<float>& x, double sec, int sr) {
    const size_t a = static_cast<size_t>(sec * sr);
    const size_t b = std::min(x.size(), a + static_cast<size_t>(sr));
    if (a >= b) return 0.0;
    double s = 0;
    for (size_t i = a; i < b; ++i) s += static_cast<double>(x[i]) * x[i];
    return std::sqrt(s / (b - a));
}

int main() {
    const int sr = 48000;
    const double total = 7.0;
    std::printf("Sounds Great - composer clips (sr=%d)\n", sr);

    sg_scene* s = sg_scene_create(sr);
    const int id = sg_scene_add_tone(s, 440.0, 0.8f);
    check(id > 0, "tone track created");

    // Two placements of the SAME track: 1-2 s and 4-5 s.
    const int c0 = sg_scene_clip_add(s, id, 1.0, 1.0, 0.0, 0.0, 0.0, 1.0f);
    const int c1 = sg_scene_clip_add(s, id, 4.0, 1.0, 0.0, 0.0, 0.0, 1.0f);
    check(c0 == 0 && c1 == 1, "two clips added to one track");
    check(sg_scene_clip_count(s, id) == 2, "clip count == 2");

    const int n = static_cast<int>(total * sr);
    std::vector<float> L(n), R(n);
    sg_scene_seek(s, 0.0);
    for (int done = 0; done < n; ) {
        const int f = std::min(1024, n - done);
        sg_scene_render_offline(s, L.data() + done, R.data() + done, f);
        done += f;
    }

    const double q0 = rmsAt(L, 0.0, sr);   // before the first clip
    const double a1 = rmsAt(L, 1.0, sr);   // inside clip 1
    const double q1 = rmsAt(L, 2.5, sr);   // the gap between clips
    const double a2 = rmsAt(L, 4.0, sr);   // inside clip 2
    const double q2 = rmsAt(L, 6.0, sr);   // after the last clip
    std::printf("    rms  before=%.4f  clip1=%.4f  gap=%.4f  clip2=%.4f  after=%.4f\n",
                q0, a1, q1, a2, q2);
    check(a1 > 0.05, "clip 1 (1-2 s) is audible");
    check(a2 > 0.05, "clip 2 (4-5 s) is audible");
    check(q0 < 1e-4, "silent before the first clip");
    check(q1 < 1e-4, "silent in the gap between clips");
    check(q2 < 1e-4, "silent after the last clip");
    check(std::fabs(a1 - a2) < 0.02, "both placements play at the same level");

    // Editing a clip must move the sound, not duplicate it.
    sg_scene_clip_update(s, id, 1, 5.5, 1.0, 0.0, 0.0, 0.0, 1.0f);
    std::fill(L.begin(), L.end(), 0.0f);
    std::fill(R.begin(), R.end(), 0.0f);
    sg_scene_seek(s, 0.0);
    for (int done = 0; done < n; ) {
        const int f = std::min(1024, n - done);
        sg_scene_render_offline(s, L.data() + done, R.data() + done, f);
        done += f;
    }
    check(rmsAt(L, 4.0, sr) < 1e-4, "old position is empty after the clip is moved");
    check(rmsAt(L, 5.5, sr) > 0.05, "sound is at the new position");

    // Removing one clip leaves the other alone.
    sg_scene_clip_remove(s, id, 1);
    check(sg_scene_clip_count(s, id) == 1, "clip removed, one left");

    // A track with NO clips must still obey the old single schedule, so existing
    // saved scenes keep playing exactly as before.
    const int id2 = sg_scene_add_tone(s, 220.0, 0.8f);
    sg_scene_set_layer_schedule(s, id2, 2.0, 0.0, 3.0, 0.0);
    sg_scene_clip_clear(s, id);            // silence the clip track for this check
    sg_scene_remove_layer(s, id);
    std::fill(L.begin(), L.end(), 0.0f);
    std::fill(R.begin(), R.end(), 0.0f);
    sg_scene_seek(s, 0.0);
    for (int done = 0; done < n; ) {
        const int f = std::min(1024, n - done);
        sg_scene_render_offline(s, L.data() + done, R.data() + done, f);
        done += f;
    }
    check(rmsAt(L, 2.0, sr) > 0.05, "legacy schedule still plays in its window");
    check(rmsAt(L, 5.0, sr) < 1e-4, "legacy schedule still stops at its stop time");

    sg_scene_destroy(s);
    std::printf(failures ? "\n%d CHECK(S) FAILED\n" : "\nALL CLIP CHECKS PASSED\n", failures);
    return failures ? 1 : 0;
}
