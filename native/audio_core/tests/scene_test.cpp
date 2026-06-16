// Scene/composer engine test via the C ABI: layer add/remove + offline mix.
#include "sg/capi.h"
#include "sg/WavWriter.h"
#include <vector>
#include <cmath>
#include <cstdio>
#include <algorithm>

using namespace sg;

static int failures = 0;
static void check(bool ok, const char* what, double detail = 0.0) {
    if (detail != 0.0) std::printf("  [%s] %s  (%.3f)\n", ok ? "PASS" : "FAIL", what, detail);
    else               std::printf("  [%s] %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) ++failures;
}

static void render(sg_scene* s, std::vector<float>& L, std::vector<float>& R, int n) {
    L.assign(n, 0); R.assign(n, 0);
    int done = 0;
    while (done < n) { int f = std::min(1024, n - done); sg_scene_render_offline(s, L.data()+done, R.data()+done, f); done += f; }
}
static double peak(const std::vector<float>& v) { double p = 0; for (int i = (int)v.size()/2; i < (int)v.size(); ++i) p = std::max(p, (double)std::fabs(v[i])); return p; }

int main() {
    const int sr = 48000, n = sr * 2;
    std::printf("Sounds Good Scene/composer test\n");

    sg_scene* s = sg_scene_create(sr);

    // Layer 1: a 440 Hz tone.
    int t = sg_scene_add_tone(s, 440.0, 0.6f);
    check(t > 0 && sg_scene_layer_count(s) == 1, "added tone layer (count 1)");
    std::vector<float> L, R; render(s, L, R, n);
    check(peak(L) > 0.1, "tone layer renders audio", peak(L));
    writeWavStereo16("out/scene_tone.wav", L, R, sr); // numpy checks ~440

    // Layer 2: an ocean soundscape mixed in.
    int sc = sg_scene_add_soundscape(s, 1, 0.4f);
    check(sc > 0 && sg_scene_layer_count(s) == 2, "added soundscape layer (count 2)");
    render(s, L, R, n);
    check(peak(L) > 0.1, "tone + soundscape mix renders audio", peak(L));
    writeWavStereo16("out/scene_mix.wav", L, R, sr);

    // Remove the soundscape -> back to 1 layer.
    sg_scene_remove_layer(s, sc);
    check(sg_scene_layer_count(s) == 1, "removed a layer (count 1)");

    // Layer from a file (decode a generated WAV).
    {
        std::vector<float> tone(n);
        for (int i = 0; i < n; ++i) tone[i] = 0.4f * std::sin(6.283185307179586 * 300.0 * i / sr);
        writeWavStereo16("out/scene_src_300.wav", tone, tone, sr);
        int f = sg_scene_add_file(s, "out/scene_src_300.wav", 1, 0.6f);
        check(f > 0 && sg_scene_layer_count(s) == 2, "added file layer (count 2)");
        render(s, L, R, n);
        check(peak(L) > 0.1, "tone + file mix renders audio", peak(L));
    }

    sg_scene_clear(s);
    check(sg_scene_layer_count(s) == 0, "clear removes all layers");

    // Binaural beat layer: stereo, L != R (true two-ear separation).
    {
        int b = sg_scene_add_binaural(s, 200.0, 8.0, 0.5f);
        check(b > 0 && sg_scene_layer_count(s) == 1, "added binaural layer (count 1)");
        render(s, L, R, n);
        check(peak(L) > 0.1 && peak(R) > 0.1, "binaural layer renders audio", peak(L));
        double diff = 0; for (int i = n/2; i < n; ++i) diff += std::fabs(L[i] - R[i]);
        check(diff / (n/2) > 0.01, "binaural L != R (channel separation)", diff / (n/2));
        sg_scene_clear(s);
    }

    // Export to MP3: render 0.5 s of a tone mix and confirm a valid MP3 was written.
    {
        sg_scene_add_tone(s, 220.0, 0.5f);
        int ok = sg_scene_export_mp3(s, "out/scene_export.mp3", 0.5, 192);
        check(ok == 1, "export_mp3 returned success");
        FILE* f = std::fopen("out/scene_export.mp3", "rb");
        long sz = 0; unsigned char hdr[2] = {0, 0};
        if (f) { std::fread(hdr, 1, 2, f); std::fseek(f, 0, SEEK_END); sz = std::ftell(f); std::fclose(f); }
        check(sz > 500, "mp3 file has real content", (double)sz);
        check(hdr[0] == 0xFF && (hdr[1] & 0xE0) == 0xE0, "mp3 starts with a frame sync");
        sg_scene_clear(s);
    }

    sg_scene_destroy(s);
    std::printf(failures ? "\n%d CHECK(S) FAILED\n" : "\nALL CHECKS PASSED\n", failures);
    return failures ? 1 : 0;
}
