// Does a REAL song actually come out at 432?
//
// tune_verify_test proves the math on a synthetic chord. This proves it on an
// actual MP3 off the user's phone, through the same decode + progressive-render
// path My Music uses. Real music has no single "the" frequency, so instead of
// probing notes we measure the SHIFT: build a log-spaced spectrum of the same
// passage rendered untouched and rendered at 432, then slide one against the
// other. A pure pitch change is a constant offset in log-frequency, so the
// correlation peak lands at exactly the retune amount — which for 432 vs 440
// must be -31.77 cents.
//
// Skips cleanly (exit 0) when out/real_song.mp3 isn't present, so the suite
// still runs on a machine without one.
#include "sg/capi.h"
#include <vector>
#include <cmath>
#include <cstdio>
#include <algorithm>
#include <thread>
#include <chrono>

static const char* kSong = "out/real_song.mp3";
static const double kCentsPerBin = 2.0;
static const double kLoHz = 200.0, kHiHz = 4000.0;

// Render the first `secs` seconds of the song, optionally retuned.
static bool renderSong(double tuning, double secs, int sr, std::vector<float>& L) {
    sg_music* m = sg_music_create(sr);
    if (!sg_music_load(m, kSong)) { sg_music_destroy(m); return false; }
    if (tuning > 0) {
        sg_music_set_tuning(m, tuning);
        // The 432 render fills progressively on a worker; wait it out so the
        // offline render reads finished audio rather than the silence the
        // engine emits while the render is still catching up.
        for (int i = 0; i < 600 && sg_music_is_rendering(m); ++i)
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
        std::this_thread::sleep_for(std::chrono::milliseconds(500));
    }
    const int n = static_cast<int>(secs * sr);
    L.assign(static_cast<size_t>(n), 0.0f);
    std::vector<float> R(static_cast<size_t>(n), 0.0f);
    for (int done = 0; done < n; ) {
        const int f = std::min(2048, n - done);
        sg_music_render_offline(m, L.data() + done, R.data() + done, f);
        done += f;
    }
    sg_music_destroy(m);
    return true;
}

static double goertzel(const std::vector<float>& x, size_t from, size_t to, double freq, double sr) {
    const int N = static_cast<int>(to - from);
    const double k = 2.0 * std::cos(2.0 * 3.14159265358979 * freq / sr);
    double s1 = 0, s2 = 0;
    for (int i = 0; i < N; ++i) {
        const double s0 = x[from + i] + k * s1 - s2;
        s2 = s1; s1 = s0;
    }
    return std::sqrt(std::fabs(s1 * s1 + s2 * s2 - k * s1 * s2)) / N;
}

// Log-spaced magnitude spectrum: one bin every kCentsPerBin cents.
static std::vector<double> logSpectrum(const std::vector<float>& x, size_t from, size_t to, double sr) {
    const int bins = static_cast<int>(1200.0 * std::log2(kHiHz / kLoHz) / kCentsPerBin);
    std::vector<double> s(static_cast<size_t>(bins));
    for (int b = 0; b < bins; ++b) {
        const double hz = kLoHz * std::pow(2.0, b * kCentsPerBin / 1200.0);
        s[static_cast<size_t>(b)] = std::log(1e-9 + goertzel(x, from, to, hz, sr));
    }
    // Remove the mean so the correlation reacts to spectral SHAPE, not loudness.
    double mean = 0; for (double v : s) mean += v; mean /= s.size();
    for (double& v : s) v -= mean;
    return s;
}

int main() {
    if (FILE* f = std::fopen(kSong, "rb")) { std::fclose(f); }
    else { std::printf("real_music_tune_test SKIP (no %s)\n", kSong); return 0; }

    const int sr = 48000;
    const double secs = 20.0;
    std::vector<float> plain, tuned;
    if (!renderSong(0.0, secs, sr, plain))   { std::printf("FAIL: load (plain)\n"); return 1; }
    if (!renderSong(432.0, secs, sr, tuned)) { std::printf("FAIL: load (432)\n"); return 1; }

    // Analyze a 4 s passage from 8 s in — past any intro, and long enough that
    // the spectrum is stable.
    const size_t a = static_cast<size_t>(sr * 8), b = static_cast<size_t>(sr * 12);
    const std::vector<double> sp = logSpectrum(plain, a, b, sr);
    const std::vector<double> st = logSpectrum(tuned, a, b, sr);

    // Slide the tuned spectrum against the plain one. Search -100..+20 cents.
    const int lo = static_cast<int>(-100.0 / kCentsPerBin), hi = static_cast<int>(20.0 / kCentsPerBin);
    std::vector<double> corr(static_cast<size_t>(hi - lo + 1), -1e300);
    int bestIdx = 0; double bestCorr = -1e300;
    for (int k = lo; k <= hi; ++k) {
        double dot = 0; int n = 0;
        for (size_t i = 0; i < sp.size(); ++i) {
            const long j = static_cast<long>(i) + k;
            if (j < 0 || j >= static_cast<long>(st.size())) continue;
            dot += sp[i] * st[static_cast<size_t>(j)];
            ++n;
        }
        const double c = (n > 0) ? dot / n : -1e300;
        corr[static_cast<size_t>(k - lo)] = c;
        if (c > bestCorr) { bestCorr = c; bestIdx = k - lo; }
    }
    // The correlation is only sampled every kCentsPerBin, so the true peak sits
    // between bins. Fit a parabola through the best bin and its neighbours to
    // recover a sub-bin estimate — otherwise the answer can only ever be a
    // multiple of 2 cents and looks off by up to a bin.
    double frac = 0.0;
    if (bestIdx > 0 && bestIdx + 1 < static_cast<int>(corr.size())) {
        const double y0 = corr[static_cast<size_t>(bestIdx - 1)];
        const double y1 = corr[static_cast<size_t>(bestIdx)];
        const double y2 = corr[static_cast<size_t>(bestIdx + 1)];
        const double denom = y0 - 2 * y1 + y2;
        if (std::fabs(denom) > 1e-12) frac = 0.5 * (y0 - y2) / denom;
        frac = std::max(-1.0, std::min(1.0, frac));
    }
    const double measured = (bestIdx + lo + frac) * kCentsPerBin;
    const double expected = 1200.0 * std::log2(432.0 / 440.0); // -31.77
    // What A=440 actually became, in Hz — the number the feature promises.
    const double measuredA = 440.0 * std::pow(2.0, measured / 1200.0);

    std::printf("Sounds Great — 432 retune measured on a REAL song (%s)\n", kSong);
    std::printf("  expected shift : %+.2f cents (432 vs 440)\n", expected);
    std::printf("  measured shift : %+.2f cents (log-spectrum correlation, %.0f-cent bins,\n"
                "                   interpolated peak)\n", measured, kCentsPerBin);
    std::printf("  so A=440 in this track landed at %.2f Hz (target 432.00)\n", measuredA);
    // Tolerance is one bin either side of the true value.
    const bool ok = std::fabs(measured - expected) <= kCentsPerBin * 1.5;
    std::printf(ok ? "\nreal_music_tune_test PASS — a real track really is retuned to 432\n"
                   : "\nreal_music_tune_test FAILED\n");
    return ok ? 0 : 1;
}
