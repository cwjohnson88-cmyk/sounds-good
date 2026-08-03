// Click hunter. Renders each engine the way the audio DEVICE does — in small
// repeated blocks — and across mid-stream parameter changes, then scans the
// output for discontinuities (the sample-to-sample jumps you hear as clicks).
//
// A steady tone has a bounded per-sample slew. A click is an isolated jump far
// above that. Reports the largest first-differences and where they happen, so we
// can tell DSP clicks (show here) from device/real-time clicks (don't).
#include "sg/capi.h"
#include "sg/WavWriter.h"
#include <vector>
#include <cstdio>
#include <cmath>
#include <algorithm>

using namespace sg;

static const double kPi2 = 6.283185307179586;
static int failures = 0;

// Scan a mono signal for clicks. `expectedSlew` = the largest legitimate
// per-sample change for this material; well above that is a click.
static void scanClicks(const char* name, const std::vector<float>& x,
                       double expectedSlew, int blockSize, int markAt = -1) {
    double worst = 0.0; int worstAt = -1; int clicks = 0;
    const double thresh = std::max(expectedSlew * 4.0, 0.02);
    for (size_t i = 1; i < x.size(); ++i) {
        const double d = std::fabs((double)x[i] - (double)x[i - 1]);
        if (d > worst) { worst = d; worstAt = (int)i; }
        if (d > thresh) {
            if (clicks < 6) {
                const bool boundary = blockSize > 0 && (i % blockSize == 0);
                const bool atMark = markAt >= 0 && std::abs((int)i - markAt) <= blockSize;
                std::printf("      click @%-7d jump=%.4f %s%s\n", (int)i, d,
                            boundary ? "(BLOCK BOUNDARY) " : "",
                            atMark ? "(AT PARAM CHANGE)" : "");
            }
            ++clicks;
        }
    }
    const bool ok = clicks == 0;
    std::printf("  [%s] %-28s worst=%.4f @%d  slew=%.4f  clicks=%d\n",
                ok ? "PASS" : "FAIL", name, worst, worstAt, expectedSlew, clicks);
    if (!ok) ++failures;
}

int main() {
    const int sr = 48000;
    const int block = 480; // ~10 ms — a realistic device callback size
    std::printf("Sounds Good — CLICK HUNT (sr=%d, block=%d)\n", sr, block);
    auto slew = [&](double f, double a) { return kPi2 * f / sr * a; };

    // A synthetic 220 Hz "voice take" WAV the voice engine can load.
    {
        std::vector<float> take(sr);
        for (int i = 0; i < sr; ++i) take[i] = 0.3f * (float)std::sin(kPi2 * 220.0 * i / sr);
        writeWavStereo16("out/click_take.wav", take, take, sr);
    }

    // --- Playground: binaural steady, small blocks ------------------------
    {
        sg_engine* e = sg_create(sr);
        sg_set_mode(e, 0); sg_set_carrier(e, 200.0); sg_set_beat(e, 10.0);
        sg_set_channel_gains(e, 0.5f, 0.5f); sg_set_volume_level(e, 7);
        std::vector<float> out; out.reserve(sr * 2);
        std::vector<float> L(block), R(block);
        for (int done = 0; done < sr * 2; done += block) {
            sg_render(e, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_destroy(e);
        scanClicks("playground binaural", out, slew(205.0, 0.5 * 0.7), block);
    }

    // --- Playground: isochronic (gated) — the gate must not click ---------
    {
        sg_engine* e = sg_create(sr);
        sg_set_mode(e, 1); sg_set_carrier(e, 200.0); sg_set_beat(e, 10.0);
        sg_set_volume_level(e, 7);
        std::vector<float> out; out.reserve(sr * 2);
        std::vector<float> L(block), R(block);
        for (int done = 0; done < sr * 2; done += block) {
            sg_render(e, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_destroy(e);
        scanClicks("playground isochronic", out, slew(200.0, 0.7), block);
    }

    // --- Playground: switching tone type mid-playback must not click ------
    // The Tuner lets you flip Binaural <-> Flat tone while it's sounding. The
    // two generators sit at different phases, so a bare swap would step the
    // waveform. Verify the crossfade covers it.
    {
        sg_engine* e = sg_create(sr);
        sg_set_mode(e, 0); sg_set_carrier(e, 200.0); sg_set_beat(e, 10.0);
        sg_set_channel_gains(e, 0.5f, 0.5f); sg_set_volume_level(e, 7);
        std::vector<float> out; out.reserve(sr * 2);
        std::vector<float> L(block), R(block);
        for (int done = 0; done < sr * 2; done += block) {
            if (done == sr / 2)     sg_set_mode(e, 1); // -> flat tone
            if (done == sr)         sg_set_mode(e, 0); // -> back to binaural
            if (done == sr * 3 / 2) sg_set_mode(e, 1);
            sg_render(e, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_destroy(e);
        scanClicks("playground mode switch", out, slew(205.0, 0.7), block);
    }

    // --- Playground: sweeping the carrier across the full dial ------------
    // 0.1 Hz -> 24 kHz (the whole dial, which now ends at Nyquist). Frequency
    // changes keep the phase continuous, and the anti-alias guard fades rather
    // than cutting at the top, so the whole sweep must stay clean.
    {
        sg_engine* e = sg_create(sr);
        sg_set_mode(e, 1); sg_set_carrier(e, 0.1); sg_set_beat(e, 10.0);
        sg_set_volume_level(e, 7);
        std::vector<float> out; out.reserve(sr * 3);
        std::vector<float> L(block), R(block);
        const int total = sr * 3;
        const double maxLog = std::log10(sr * 0.5); // dial top = Nyquist
        for (int done = 0; done < total; done += block) {
            // exponential sweep 0.1 Hz -> 24 kHz across the render
            const double t = static_cast<double>(done) / total;
            sg_set_carrier(e, std::pow(10.0, -1.0 + t * (maxLog + 1.0)));
            sg_render(e, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_destroy(e);
        // Slew allowance tracks the fastest signal the sweep actually produces.
        scanClicks("playground full-range sweep", out, slew(sr * 0.5, 0.7), block);
    }

    // --- Voice: steady playback with ambience + tone (the screenshot case)-
    {
        sg_voice* v = sg_voice_create(sr);
        sg_voice_load_file(v, "out/click_take.wav");
        sg_voice_set_rumble(v, 1); sg_voice_set_gate(v, 0); sg_voice_set_loop(v, 1);
        sg_voice_set_voice_volume(v, 0.8f);
        sg_voice_set_background(v, 0, 0.4f); // Rain
        sg_voice_set_tone(v, 396.0, 0.4f);
        std::vector<float> out; out.reserve(sr * 2);
        std::vector<float> L(block), R(block);
        for (int done = 0; done < sr * 2; done += block) {
            sg_voice_render_offline(v, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_voice_destroy(v);
        scanClicks("voice steady (rain+tone)", out, slew(396.0, 0.6), block);
    }

    // --- Voice: switch EQ preset MID-STREAM (the De-tinny click?) ----------
    {
        sg_voice* v = sg_voice_create(sr);
        sg_voice_load_file(v, "out/click_take.wav");
        sg_voice_set_rumble(v, 0); sg_voice_set_gate(v, 0); sg_voice_set_loop(v, 1);
        for (int b = 0; b < 5; ++b) sg_voice_set_eq(v, b, 0.0f);
        std::vector<float> out; out.reserve(sr);
        std::vector<float> L(block), R(block);
        const int half = sr / 2; int done = 0;
        for (; done < half; done += block) {
            sg_voice_render_offline(v, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_voice_set_eq(v, 0, 4.0f); sg_voice_set_eq(v, 1, 3.0f);
        sg_voice_set_eq(v, 3, -8.0f); sg_voice_set_eq(v, 4, -10.0f); // "De-tinny"
        for (; done < sr; done += block) {
            sg_voice_render_offline(v, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_voice_destroy(v);
        scanClicks("voice EQ preset switch", out, slew(220.0, 0.5), block, half);
    }

    // --- Voice: toggle ambience ON mid-stream -----------------------------
    {
        sg_voice* v = sg_voice_create(sr);
        sg_voice_load_file(v, "out/click_take.wav");
        sg_voice_set_rumble(v, 0); sg_voice_set_loop(v, 1);
        std::vector<float> out; out.reserve(sr);
        std::vector<float> L(block), R(block);
        const int half = sr / 2; int done = 0;
        for (; done < half; done += block) {
            sg_voice_render_offline(v, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_voice_set_background(v, 1, 0.5f); // Ocean ON, abrupt
        for (; done < sr; done += block) {
            sg_voice_render_offline(v, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_voice_destroy(v);
        scanClicks("voice ambience toggle", out, slew(220.0, 0.5), block, half);
    }

    // --- Voice: toggle TONE layer ON mid-stream ---------------------------
    {
        sg_voice* v = sg_voice_create(sr);
        sg_voice_load_file(v, "out/click_take.wav");
        sg_voice_set_rumble(v, 0); sg_voice_set_loop(v, 1);
        std::vector<float> out; out.reserve(sr);
        std::vector<float> L(block), R(block);
        const int half = sr / 2; int done = 0;
        for (; done < half; done += block) {
            sg_voice_render_offline(v, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_voice_set_tone(v, 528.0, 0.4f); // tone ON
        for (; done < sr; done += block) {
            sg_voice_render_offline(v, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_voice_destroy(v);
        scanClicks("voice tone toggle", out, slew(528.0, 0.5), block, half);
    }

    // --- Scene: multiple tone layers, steady (mixing/limiter continuity) ---
    // (Tones only — soundscapes are broadband noise by design, which a simple
    // slew detector can't distinguish from clicks; their smoothness is implicit.)
    {
        sg_scene* s = sg_scene_create(sr);
        sg_scene_add_tone(s, 220.0, 0.35f);
        sg_scene_add_tone(s, 330.0, 0.35f);
        std::vector<float> out; out.reserve(sr * 2);
        std::vector<float> L(block), R(block);
        for (int done = 0; done < sr * 2; done += block) {
            sg_scene_render_offline(s, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
        }
        sg_scene_destroy(s);
        scanClicks("scene multi-tone mix", out, slew(330.0, 0.7), block);
    }

    // --- Scene: 3D-placed tone moving around the head (composer path) ------
    {
        sg_scene* s = sg_scene_create(sr);
        const int id = sg_scene_add_tone(s, 220.0, 0.5f);
        std::vector<float> out; out.reserve(sr * 2);
        std::vector<float> L(block), R(block);
        const double twoPi = 6.283185307179586;
        int step = 0;
        for (int done = 0; done < sr * 2; done += block) {
            const double frac = (double)done / (sr * 2);
            sg_scene_set_layer_position(s, id, -twoPi * 0.5 + twoPi * frac, 0.0, 1.0); // orbit
            sg_scene_render_offline(s, L.data(), R.data(), block);
            for (int i = 0; i < block; ++i) out.push_back(L[i]);
            ++step;
        }
        sg_scene_destroy(s);
        scanClicks("scene 3D orbiting tone", out, slew(220.0, 0.6), block);
    }

    std::printf(failures ? "\n%d CLICK CHECK(S) FAILED\n" : "\nNO CLICKS DETECTED\n", failures);
    return failures ? 1 : 0;
}
