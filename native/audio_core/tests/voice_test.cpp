// Voice playback-chain test via the C ABI (no mic needed): load a synthetic
// "take" from a WAV and verify the rumble cut and the voice EQ. (Mic capture is
// smoke-tested separately on a real device; recording silence headlessly proves
// nothing.)
#include "sg/capi.h"
#include "sg/WavWriter.h"
#include <vector>
#include <cmath>
#include <cstdio>
#include <algorithm>

using namespace sg;

static const double kPi2 = 6.283185307179586;
static int failures = 0;
static void check(bool ok, const char* what, double detail) {
    std::printf("  [%s] %s  (%.3f)\n", ok ? "PASS" : "FAIL", what, detail);
    if (!ok) ++failures;
}

static void renderTo(sg_voice* v, std::vector<float>& L, std::vector<float>& R, int n) {
    L.assign(n, 0); R.assign(n, 0);
    int done = 0;
    while (done < n) { int f = std::min(1024, n - done); sg_voice_render_offline(v, L.data()+done, R.data()+done, f); done += f; }
}
static double rmsTail(const std::vector<float>& v) {
    double s = 0; int n = (int)v.size();
    for (int i = n/2; i < n; ++i) s += v[i]*v[i];
    return std::sqrt(s / (n - n/2));
}

int main() {
    const int sr = 48000, n = sr * 2;
    std::printf("Sounds Good Voice chain test\n");

    // Source A: 200 Hz voice-ish tone + strong 30 Hz rumble.
    std::vector<float> srcA(n);
    for (int i = 0; i < n; ++i) {
        double t = (double)i / sr;
        srcA[i] = 0.5f * std::sin(kPi2 * 200.0 * t) + 0.5f * std::sin(kPi2 * 30.0 * t);
    }
    writeWavStereo16("out/voice_src_rumble.wav", srcA, srcA, sr);

    // Rumble cut ON vs OFF (EQ flat, gate off, no bg).
    auto setup = [&](sg_voice* v, int rumble) {
        sg_voice_load_file(v, "out/voice_src_rumble.wav");
        sg_voice_set_rumble(v, rumble);
        sg_voice_set_gate(v, 0);
        sg_voice_set_loop(v, 1);
        sg_voice_set_voice_volume(v, 1.0f);
        sg_voice_set_background(v, -1, 0.0f);
        for (int b = 0; b < 5; ++b) sg_voice_set_eq(v, b, 0.0f);
    };
    std::vector<float> onL, onR, offL, offR;
    { sg_voice* v = sg_voice_create(sr); setup(v, 1); renderTo(v, onL, onR, n);  sg_voice_destroy(v); }
    { sg_voice* v = sg_voice_create(sr); setup(v, 0); renderTo(v, offL, offR, n); sg_voice_destroy(v); }
    writeWavStereo16("out/voice_rumble_on.wav",  onL,  onR,  sr);
    writeWavStereo16("out/voice_rumble_off.wav", offL, offR, sr);
    std::printf("  wrote rumble on/off WAVs (numpy checks 30 Hz)\n");

    // Voice EQ presence: boost the 3 kHz band on a 3 kHz tone.
    std::vector<float> src3k(n);
    for (int i = 0; i < n; ++i) src3k[i] = 0.5f * std::sin(kPi2 * 3000.0 * (double)i / sr);
    writeWavStereo16("out/voice_src_3k.wav", src3k, src3k, sr);
    std::vector<float> flatL, flatR, boostL, boostR;
    { sg_voice* v = sg_voice_create(sr); sg_voice_load_file(v, "out/voice_src_3k.wav");
      sg_voice_set_rumble(v, 0); for (int b=0;b<5;++b) sg_voice_set_eq(v,b,0.0f);
      renderTo(v, flatL, flatR, n); sg_voice_destroy(v); }
    { sg_voice* v = sg_voice_create(sr); sg_voice_load_file(v, "out/voice_src_3k.wav");
      sg_voice_set_rumble(v, 0); sg_voice_set_eq(v, 2, 12.0f); // band 2 == 3 kHz
      renderTo(v, boostL, boostR, n); sg_voice_destroy(v); }
    double ratio = rmsTail(boostL) / rmsTail(flatL);
    check(std::fabs(ratio - 3.98) < 1.0, "voice EQ +12 dB @3k boosts a 3k take ~4x", ratio);

    std::printf(failures ? "\n%d CHECK(S) FAILED\n" : "\nALL CHECKS PASSED\n", failures);
    return failures ? 1 : 0;
}
