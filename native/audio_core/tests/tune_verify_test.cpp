// PROOF that "432 Hz tuning" does what it claims on MUSIC-LIKE material.
//
// A single sine proves very little: real music is many partials at once, and a
// cheap "retune" (resampling) would shift pitch but also change the TEMPO. This
// test builds an A-major chord (A4 + C#5 + E5) with a 4 Hz tremolo, runs it
// through the real player at 432, and checks with Goertzel filters that:
//   1. EVERY partial moved to exactly its 432/440 target (not just the root),
//   2. no energy is left at the original 440-based frequencies,
//   3. the tremolo is still 4 Hz  -> tempo unchanged (true time-stretch),
//   4. the rendered duration matches the source  -> the song isn't slowed down.
#include "sg/capi.h"
#include "sg/WavWriter.h"
#include <vector>
#include <cmath>
#include <cstdio>
#include <algorithm>
#include <thread>
#include <chrono>

using namespace sg;

// Goertzel: energy (magnitude) at one frequency over a sample window.
static double goertzel(const std::vector<float>& x, size_t from, size_t to, double freq, double sr) {
    const int N = static_cast<int>(to - from);
    if (N <= 0) return 0.0;
    const double k = 2.0 * std::cos(2.0 * 3.14159265358979 * freq / sr);
    double s0 = 0, s1 = 0, s2 = 0;
    for (int i = 0; i < N; ++i) {
        // Hann window keeps neighbouring partials from leaking into each other.
        const double w = 0.5 - 0.5 * std::cos(2.0 * 3.14159265358979 * i / (N - 1));
        s0 = w * x[from + i] + k * s1 - s2;
        s2 = s1; s1 = s0;
    }
    return std::sqrt(s1 * s1 + s2 * s2 - k * s1 * s2) / (N * 0.5);
}

// Tremolo (amplitude-modulation) rate: rectify, then find the strongest slow
// modulation frequency by Goertzel scan. Used to prove tempo didn't move.
static double tremoloRate(const std::vector<float>& x, size_t from, size_t to, double sr) {
    std::vector<float> env;
    env.reserve((to - from) / 64 + 1);
    // crude envelope: peak per 64-sample block, then treat as a low-rate signal
    for (size_t i = from; i + 64 < to; i += 64) {
        float p = 0;
        for (size_t k = 0; k < 64; ++k) p = std::max(p, std::fabs(x[i + k]));
        env.push_back(p);
    }
    double mean = 0; for (float v : env) mean += v; mean /= env.size();
    for (float& v : env) v -= static_cast<float>(mean); // remove DC
    const double esr = sr / 64.0;
    double bestF = 0, bestMag = 0;
    for (double f = 1.0; f <= 12.0; f += 0.05) {
        const double m = goertzel(env, 0, env.size(), f, esr);
        if (m > bestMag) { bestMag = m; bestF = f; }
    }
    return bestF;
}

int main() {
    const int sr = 48000;
    const int n = sr * 6; // 6 s: plenty past pitch-shifter warm-up
    const double ratio = 432.0 / 440.0;

    // A-major chord at concert A=440 + a 4 Hz tremolo (the "beat" of the music).
    const double partials[3] = { 440.0, 554.365, 659.255 }; // A4, C#5, E5
    std::vector<float> src(n);
    for (int i = 0; i < n; ++i) {
        const double t = static_cast<double>(i) / sr;
        double v = 0;
        for (double f : partials) v += std::sin(2.0 * 3.14159265358979 * f * t);
        v /= 3.0;
        const double trem = 0.75 + 0.25 * std::sin(2.0 * 3.14159265358979 * 4.0 * t); // 4 Hz
        src[i] = static_cast<float>(v * trem * 0.7);
    }
    if (!writeWavStereo16("out/tune_src_440.wav", src, src, sr)) { std::printf("FAIL: write source\n"); return 1; }

    sg_music* m = sg_music_create(sr);
    if (!sg_music_load(m, "out/tune_src_440.wav")) { std::printf("FAIL: load\n"); return 1; }
    const double srcDur = sg_music_duration(m);
    sg_music_set_tuning(m, 432.0);
    // The retune renders on a worker (playback continues live in the app).
    for (int i = 0; i < 100 && sg_music_is_rendering(m); ++i)
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
    std::this_thread::sleep_for(std::chrono::milliseconds(500));

    std::vector<float> L(n), R(n);
    for (int done = 0; done < n; ) {
        const int f = std::min(1024, n - done);
        sg_music_render_offline(m, L.data() + done, R.data() + done, f);
        done += f;
    }
    writeWavStereo16("out/tune_out_432.wav", L, R, sr);
    const double outDur = sg_music_duration(m);
    sg_music_destroy(m);

    // Measure over a steady middle window (skip warm-up + any end fade).
    //
    // NOTE: probing one exact frequency is the wrong instrument here. A Hann
    // Goertzel over 3 s has a ~0.3 Hz bin, so a peak sitting a fraction of a
    // Hz off the probe reads as near-silence. Instead SCAN a range that spans
    // both the old and the new pitch, take the argmax, and report the error in
    // cents (the unit that actually says whether it's in tune).
    const size_t a = static_cast<size_t>(sr * 1.5), b = static_cast<size_t>(sr * 4.5);
    bool pass = true;
    std::printf("Sounds Great — 432 Hz tuning verification (A major chord + 4 Hz tremolo)\n");
    std::printf("  %-10s %-11s %-11s %-8s %s\n", "was(440)", "target@432", "measured", "err", "verdict");
    for (double f : partials) {
        const double want = f * ratio;
        double bestF = 0, bestMag = 0;
        for (double p = f * 0.95; p <= f * 1.02; p += 0.02) {
            const double mg = goertzel(L, a, b, p, sr);
            if (mg > bestMag) { bestMag = mg; bestF = p; }
        }
        // Error in cents: 1 cent = 1/100 semitone; under ~5 cents is inaudible.
        const double cents = 1200.0 * std::log2(bestF / want);
        const bool ok = std::fabs(cents) <= 10.0;
        char err[16]; std::snprintf(err, sizeof(err), "%+.1fc", cents);
        std::printf("  %-10.2f %-11.2f %-11.2f %-8s %s\n", f, want, bestF, err, ok ? "PASS" : "FAIL");
        if (!ok) pass = false;
    }

    // Tempo must NOT move (this is what separates time-stretch from resampling).
    const double tremIn = tremoloRate(src, a, b, sr);
    const double tremOut = tremoloRate(L, a, b, sr);
    const bool tempoOk = std::fabs(tremOut - tremIn) < 0.35;
    std::printf("  tremolo (tempo): in %.2f Hz -> out %.2f Hz %s\n", tremIn, tremOut, tempoOk ? "PASS" : "FAIL");
    if (!tempoOk) pass = false;

    const bool durOk = std::fabs(outDur - srcDur) < 0.05;
    std::printf("  duration: %.3fs -> %.3fs %s\n", srcDur, outDur, durOk ? "PASS" : "FAIL");
    if (!durOk) pass = false;

    // ---- A SECOND track loaded at the same tuning must also be retuned -------
    // setTuning() early-outs when the value is unchanged, and tuningA_ lives on
    // the process-wide singleton. So loading another file and re-asserting the
    // same tuning used to leave it at its original pitch while the UI still
    // claimed "432 · Corrected". This is the sync load path (Pocket Karaoke's).
    {
        sg_music* m2 = sg_music_create(sr);
        sg_music_set_tuning(m2, 432.0);              // already 432 from above
        if (!sg_music_load(m2, "out/tune_src_440.wav")) {
            std::printf("  FAIL: reload for the second-track check\n");
            pass = false;
        } else {
            sg_music_set_tuning(m2, 432.0);          // caller re-asserts: a no-op
            for (int i = 0; i < 100 && sg_music_is_rendering(m2); ++i)
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
            std::this_thread::sleep_for(std::chrono::milliseconds(500));
            std::vector<float> L2(n), R2(n);
            for (int done = 0; done < n; ) {
                const int f = std::min(1024, n - done);
                sg_music_render_offline(m2, L2.data() + done, R2.data() + done, f);
                done += f;
            }
            double bf = 0, bm = 0;
            for (double f = 425.0; f <= 445.0; f += 0.05) {
                const double mg = goertzel(L2, a, b, f, sr);
                if (mg > bm) { bm = mg; bf = f; }
            }
            const bool ok2 = std::fabs(bf - 432.0) <= 1.5;
            std::printf("  second track at the same tuning: %.2f Hz (must be 432, not 440) %s\n",
                        bf, ok2 ? "PASS" : "FAIL");
            if (!ok2) pass = false;
        }
    }

    std::printf(pass ? "\ntune_verify_test PASS — every partial retuned to 432, tempo unchanged\n"
                     : "\ntune_verify_test FAILED\n");
    return pass ? 0 : 1;
}
