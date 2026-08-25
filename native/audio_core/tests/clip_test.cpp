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

    // --- A NEGATIVE length must not become the "runs to the end" sentinel ----
    // len == 0 deliberately means open-ended. Clamping a negative len to 0 made
    // an inverted range (stop before start) play FOREVER instead of not at all.
    {
        sg_scene* n = sg_scene_create(sr);
        const int id3 = sg_scene_add_tone(n, 440.0, 0.8f);
        sg_scene_set_layer_clip_mode(n, id3, 1);
        sg_scene_clip_add(n, id3, 1.0, -5.0, 0.0, 0.0, 0.0, 1.0f); // inverted
        const int m = static_cast<int>(4.0 * sr);
        std::vector<float> a(m), b(m);
        sg_scene_seek(n, 0.0);
        for (int done = 0; done < m; ) {
            const int f = std::min(1024, m - done);
            sg_scene_render_offline(n, a.data() + done, b.data() + done, f);
            done += f;
        }
        check(rmsAt(a, 2.0, sr) < 1e-4, "negative length does NOT play to the end of the session");
        sg_scene_destroy(n);
    }

    // --- Staged commit replaces a lane atomically ---------------------------
    {
        sg_scene* n = sg_scene_create(sr);
        const int id4 = sg_scene_add_tone(n, 440.0, 0.8f);
        sg_scene_set_layer_clip_mode(n, id4, 1);
        sg_scene_clip_add(n, id4, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0f); // old lane
        sg_scene_clips_stage_begin(n);
        sg_scene_clips_stage_add(n, 2.0, 1.0, 0.0, 0.0, 0.0, 1.0f);
        sg_scene_clips_stage_add(n, 4.0, 1.0, 0.0, 0.0, 0.0, 1.0f);
        sg_scene_clips_stage_commit(n, id4);
        check(sg_scene_clip_count(n, id4) == 2, "staged commit replaced the lane wholesale");

        const int m = static_cast<int>(6.0 * sr);
        std::vector<float> a(m), b(m);
        sg_scene_seek(n, 0.0);
        for (int done = 0; done < m; ) {
            const int f = std::min(1024, m - done);
            sg_scene_render_offline(n, a.data() + done, b.data() + done, f);
            done += f;
        }
        check(rmsAt(a, 0.0, sr) < 1e-4, "the replaced clip is gone");
        check(rmsAt(a, 2.0, sr) > 0.05, "staged clip 1 plays");
        check(rmsAt(a, 4.0, sr) > 0.05, "staged clip 2 plays");
        sg_scene_destroy(n);
    }

    // --- An export must OPEN with the fade, not a burst ---------------------
    // beginOffline() reset position/oscillator/HRTF but not the gain smoother,
    // so it still held the level from the last live playback and spent ~20 ms
    // ramping DOWN to the fade-in — every export started with a blast.
    {
        sg_scene* n = sg_scene_create(sr);
        const int id5 = sg_scene_add_tone(n, 440.0, 0.8f);
        sg_scene_set_layer_clip_mode(n, id5, 1);
        sg_scene_clip_add(n, id5, 0.0, 5.0, 0.0, 2.0, 0.0, 1.0f); // 2 s fade-in
        // Play it live for a moment so the gain smoother sits at full level.
        std::vector<float> w(sr / 2), x(sr / 2);
        sg_scene_seek(n, 3.0);                    // past the fade, full level
        sg_scene_render_offline(n, w.data(), x.data(), sr / 2);

        sg_scene_begin_offline(n);                // now export from the top
        const int m = static_cast<int>(1.0 * sr);
        std::vector<float> a(m), b(m);
        for (int done = 0; done < m; ) {
            const int f = std::min(1024, m - done);
            sg_scene_render_offline(n, a.data() + done, b.data() + done, f);
            done += f;
        }
        // 2 s fade-in means the first 100 ms must be near silent, and in any
        // case far quieter than the steady level.
        double peak = 0;
        for (int i = 0; i < sr / 10; ++i) peak = std::max(peak, std::fabs((double)a[i]));
        std::printf("    export opening peak in first 100 ms: %.4f\n", peak);
        check(peak < 0.08, "export opens with the fade, not a full-level burst");
        sg_scene_destroy(n);
    }

    std::printf(failures ? "\n%d CHECK(S) FAILED\n" : "\nALL CLIP CHECKS PASSED\n", failures);
    return failures ? 1 : 0;
}
