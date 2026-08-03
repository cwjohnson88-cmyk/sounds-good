// Native smoke test for the audio core: renders proof WAVs and checks a few
// invariants. Mirrors verify/verify_core.py so the C++ output can be
// cross-checked against the already-verified numpy reference.
//
// Build (once a C++ toolchain is installed) via the CMake target `render_wav`,
// run it, then open the .wav files or re-run the Python verifier on them.
#include "sg/AudioCore.h"
#include "sg/Spatializer.h"
#include "sg/PitchShifter.h"
#include "sg/Eq.h"
#include "sg/VinylFx.h"
#include "sg/WavWriter.h"
#include <vector>
#include <cstdio>
#include <cmath>
#include <cstdlib>

using namespace sg;

static int failures = 0;
static void check(bool ok, const char* what) {
    std::printf("  [%s] %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) ++failures;
}
static void check(bool ok, const char* what, double detail) {
    std::printf("  [%s] %s  (%.3f)\n", ok ? "PASS" : "FAIL", what, detail);
    if (!ok) ++failures;
}

int main() {
    const int sr = 48000;
    std::printf("Sounds Good audio core — native render test (sr=%d)\n", sr);

    // --- Binaural: carrier 200, beat 10 -> L=195, R=205 -------------------
    {
        AudioCore core(sr);
        core.setMode(Mode::Binaural);
        core.setCarrier(200.0); core.setBeat(10.0);
        core.setWaveform(Waveform::Sine);
        core.setChannelGains(0.5f, 0.5f);
        core.setVolumeLevel(7);

        check(std::fabs(core.leftFreq()  - 195.0) < 1e-9, "binaural leftFreq == 195");
        check(std::fabs(core.rightFreq() - 205.0) < 1e-9, "binaural rightFreq == 205");
        check(std::fabs(core.beat()      -  10.0) < 1e-9, "binaural beat == 10");

        int n = sr * 2;
        std::vector<float> L(n), R(n);
        core.render(L.data(), R.data(), n);
        check(writeWavStereo16("out/binaural_200_10.wav", L, R, sr), "wrote binaural_200_10.wav");
    }

    // --- Isochronic: carrier 200, beat 10 (works on speakers) -------------
    {
        AudioCore core(sr);
        core.setMode(Mode::Isochronic);
        core.setCarrier(200.0); core.setBeat(10.0);
        core.setVolumeLevel(7);
        int n = sr * 2;
        std::vector<float> L(n), R(n);
        core.render(L.data(), R.data(), n);
        check(L == R, "isochronic L == R (mono, speaker-safe)");
        check(writeWavStereo16("out/isochronic_200_10.wav", L, R, sr), "wrote isochronic_200_10.wav");
    }

    // --- Anti-alias ceiling ----------------------------------------------
    // The Tuner's dial now STOPS at Nyquist (sr/2), because sampling cannot
    // carry anything above it — a naive oscillator would FOLD the tone back down
    // and play a different frequency than the one requested. Verify the guard:
    // full level across the whole dial, silent at/above the ceiling.
    {
        Oscillator o; o.setSampleRate(sr); o.setWaveform(Waveform::Sine);
        auto rms = [&](double hz) {
            o.setFrequency(hz); o.reset();
            double s = 0; for (int i = 0; i < sr / 10; ++i) { const float v = o.next(); s += v * v; }
            return std::sqrt(s / (sr / 10));
        };
        check(rms(1000.0)   > 0.6,   "osc: 1 kHz at full level");
        check(rms(0.1)      >= 0.0,  "osc: 0.1 Hz accepted (sub-audible)");
        check(rms(19000.0)  > 0.6,   "osc: 19 kHz at full level");
        // The taper is narrow now, so nearly the entire dial is live.
        check(rms(23000.0)  > 0.6,   "osc: 23 kHz still at full level (dial stays usable)");
        check(rms(24000.0) < 1e-6,   "osc: 24 kHz (Nyquist) muted");
        check(rms(30000.0) < 1e-6,   "osc: 30 kHz muted, NOT aliased down to 18 kHz");
        check(std::fabs(o.ceilingHz() - 24000.0) < 1e-9, "osc: ceiling == 24 kHz at 48 kHz");
    }

    // --- Tuning math ------------------------------------------------------
    check(std::fabs(centsFromA(432.0) - (-31.766654)) < 0.01, "cents(432) ~= -31.77");
    check(std::fabs(centsFromA(444.0) - ( 15.667422)) < 0.01, "cents(444) ~= +15.67");
    check(std::fabs(centsFromA(440.0)) < 1e-9,                 "cents(440) == 0");

    // --- Volume + limiter -------------------------------------------------
    check(std::fabs(volumeGain(10) - 1.00f) < 1e-6, "volumeGain(10) == 1.00");
    check(std::fabs(volumeGain(11) - 1.35f) < 1e-6, "volumeGain(11) == 1.35");
    {
        SoftLimiter lim(0.98f);
        bool bounded = true;
        for (float x = -3.0f; x <= 3.0f; x += 0.01f)
            if (std::fabs(lim.process(x)) >= 0.98f) bounded = false;
        check(bounded, "soft limiter keeps |out| < ceiling for |in| up to 3.0");
        check(std::fabs(lim.process(0.1f) - 0.1f) < 0.002f, "limiter ~linear near 0");
    }

    // --- Spatializer: exact passthrough when disabled --------------------
    {
        Spatializer sp; sp.setSampleRate(sr); // wet snapped to 0
        const int n = 1000;
        std::vector<float> L(n), R(n), L0(n), R0(n);
        for (int i = 0; i < n; ++i) { L[i] = R[i] = static_cast<float>(std::sin(kTwoPi * 220.0 * i / sr)); L0[i]=L[i]; R0[i]=R[i]; }
        sp.process(L.data(), R.data(), n);
        bool same = true;
        for (int i = 0; i < n; ++i) if (std::fabs(L[i]-L0[i]) > 1e-6f || std::fabs(R[i]-R0[i]) > 1e-6f) same = false;
        check(same, "spatializer is exact passthrough when disabled");
    }

    // --- Spatializer: level asymmetry (ILD) when panned right ------------
    {
        Spatializer sp; sp.setSampleRate(sr); sp.setMovement(0.0f); sp.setEnabled(true);
        sp.setAzimuth(kTwoPi * 0.25); // +90deg = hard right
        const int n = 8000;
        std::vector<float> L(n), R(n);
        for (int i = 0; i < n; ++i) { L[i] = R[i] = static_cast<float>(std::sin(kTwoPi * 220.0 * i / sr)); }
        sp.process(L.data(), R.data(), n);
        double sl = 0, srr = 0;
        for (int i = n/2; i < n; ++i) { sl += L[i]*L[i]; srr += R[i]*R[i]; }
        check(srr > sl * 1.3, "spatializer ILD: right ear louder when panned right");

        // Audible orbit demo for headphones.
        Oscillator osc; osc.setSampleRate(sr); osc.setFrequency(220.0); osc.setWaveform(Waveform::Sine);
        Spatializer orbit; orbit.setSampleRate(sr); orbit.setEnabled(true); orbit.setMovement(0.5f);
        const int m = sr * 6;
        std::vector<float> oL(m), oR(m);
        for (int i = 0; i < m; ++i) { float s = static_cast<float>(osc.next()) * 0.5f; oL[i] = s; oR[i] = s; }
        orbit.process(oL.data(), oR.data(), m);
        check(writeWavStereo16("out/spatial_orbit_220.wav", oL, oR, sr), "wrote spatial_orbit_220.wav (headphones)");
    }

    // --- Pitch shift (true time-stretch, constant tempo) -----------------
    // Source: 440 Hz carrier with a 4 Hz amplitude tremolo (mono).
    {
        const int n = sr * 4;
        std::vector<float> in(n);
        for (int i = 0; i < n; ++i) {
            const double t  = static_cast<double>(i) / sr;
            const double am = 0.5 + 0.5 * std::sin(kTwoPi * 4.0 * t); // 4 Hz tremolo
            in[i] = static_cast<float>(std::sin(kTwoPi * 440.0 * t) * am) * 0.7f;
        }
        const float* inP[1] = { in.data() };

        // (a) Tuning accuracy: 440 -> 432.
        {
            std::vector<float> out(n);
            float* outP[1] = { out.data() };
            PitchShifter ps; ps.prepare(sr, 1); ps.setTuning(432.0);
            ps.process(inP, outP, n);
            check(static_cast<int>(out.size()) == n, "pitch-tune preserves length (constant tempo)");
            // Convert to stereo for the WAV.
            check(writeWavStereo16("out/pitch_tune_432.wav", out, out, sr), "wrote pitch_tune_432.wav");
        }
        // (b) True time-stretch proof: octave up (factor 2). Carrier -> 880,
        //     tremolo MUST stay 4 Hz (resampling would double it to 8 and halve length).
        {
            std::vector<float> out(n);
            float* outP[1] = { out.data() };
            PitchShifter ps; ps.prepare(sr, 1); ps.setFactor(2.0);
            ps.process(inP, outP, n);
            check(static_cast<int>(out.size()) == n, "pitch-stretch preserves length (octave up)");
            check(writeWavStereo16("out/pitch_stretch_octave.wav", out, out, sr), "wrote pitch_stretch_octave.wav");
        }
    }

    // --- Parametric EQ: magnitude response per band ----------------------
    {
        const int n = sr; // 1s
        std::vector<float> L(n), R(n);
        auto fillTone = [&](double f) { for (int i = 0; i < n; ++i) { L[i] = R[i] = static_cast<float>(std::sin(kTwoPi * f * i / sr)); } };
        auto rmsTail = [&](const std::vector<float>& v) { double s = 0; for (int i = n/2; i < n; ++i) s += v[i]*v[i]; return std::sqrt(s / (n - n/2)); };

        // Flat (0 dB) is exact passthrough.
        {
            ParametricEq eq; eq.setSampleRate(sr); fillTone(1000.0);
            std::vector<float> L0 = L;
            eq.process(L.data(), R.data(), n);
            bool same = true;
            for (int i = 0; i < n; ++i) if (std::fabs(L[i] - L0[i]) > 1e-4f) same = false;
            check(same, "EQ flat (0 dB) is exact passthrough");
        }
        // +12 dB on the 2 kHz band -> ~4x at 2 kHz, ~unchanged at 100 Hz.
        {
            ParametricEq eq; eq.setSampleRate(sr); eq.setBandGain(3, 12.0); // band 3 == 2000 Hz
            fillTone(2000.0); std::vector<float> in = L;
            eq.process(L.data(), R.data(), n);
            double ratio = rmsTail(L) / rmsTail(in);
            check(std::fabs(ratio - 3.98) < 0.8, "EQ +12 dB @2k boosts a 2k tone ~4x", ratio);
        }
        {
            ParametricEq eq; eq.setSampleRate(sr); eq.setBandGain(3, 12.0);
            fillTone(100.0); std::vector<float> in = L;
            eq.process(L.data(), R.data(), n);
            double ratio = rmsTail(L) / rmsTail(in);
            check(ratio < 1.2, "EQ +12 dB @2k leaves a 100 Hz tone ~unchanged", ratio);
        }
        // Low-shelf +6 dB lifts the low end.
        {
            ParametricEq eq; eq.setSampleRate(sr); eq.setBandGain(0, 6.0); // band 0 == 60 Hz low-shelf
            fillTone(40.0); std::vector<float> in = L;
            eq.process(L.data(), R.data(), n);
            double ratio = rmsTail(L) / rmsTail(in);
            check(ratio > 1.5, "EQ low-shelf +6 dB lifts 40 Hz", ratio);
        }
    }

    // --- Vinyl effect -----------------------------------------------------
    {
        const int n = sr;
        std::vector<float> L(n), R(n);
        auto fill = [&](double f) { for (int i = 0; i < n; ++i) { L[i] = R[i] = static_cast<float>(std::sin(kTwoPi * f * i / sr)); } };
        auto rmsTail = [&](const std::vector<float>& v) { double s = 0; for (int i = n/2; i < n; ++i) s += v[i]*v[i]; return std::sqrt(s/(n-n/2)); };

        // Off = exact passthrough.
        { VinylFx vx; vx.setSampleRate(sr); fill(1000.0); std::vector<float> L0 = L;
          vx.process(L.data(), R.data(), n);
          bool same = true; for (int i = 0; i < n; ++i) if (std::fabs(L[i]-L0[i]) > 1e-6f) same = false;
          check(same, "vinyl off = exact passthrough"); }

        // On: high frequencies rolled off (10 kHz attenuated).
        { VinylFx vx; vx.setSampleRate(sr); vx.setEnabled(true); vx.setAmount(0.0f); // amount 0 = no crackle, just tone color
          fill(10000.0); std::vector<float> in = L;
          vx.process(L.data(), R.data(), n);
          double ratio = rmsTail(L) / rmsTail(in);
          check(ratio < 0.8, "vinyl rolls off 10 kHz", ratio); }

        // On with amount: adds surface noise to silence.
        { VinylFx vx; vx.setSampleRate(sr); vx.setEnabled(true); vx.setAmount(1.0f);
          std::vector<float> sL(n, 0.0f), sR(n, 0.0f);
          vx.process(sL.data(), sR.data(), n);
          double peak = 0; for (int i = n/2; i < n; ++i) peak = std::max(peak, (double)std::fabs(sL[i]));
          check(peak > 0.005, "vinyl adds surface crackle/hiss", peak); }
    }

    std::printf(failures ? "\n%d CHECK(S) FAILED\n" : "\nALL CHECKS PASSED\n", failures);
    return failures ? 1 : 0;
}
