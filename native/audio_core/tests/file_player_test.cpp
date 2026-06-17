// End-to-end file-player test via the C ABI: write a known 440 Hz WAV, load it
// through the player, retune to 432, render offline, and write the result.
// verify/verify_wav.py then confirms the carrier landed at ~432 Hz.
#include "sg/capi.h"
#include "sg/WavWriter.h"
#include <vector>
#include <cmath>
#include <cstdio>
#include <algorithm>
#include <thread>
#include <chrono>

using namespace sg;

int main() {
    const int sr = 48000;
    const int n  = sr * 3; // 3s gives headroom past pitch-shifter warmup

    // 1) Write a 440 Hz source WAV.
    std::vector<float> tone(n);
    for (int i = 0; i < n; ++i) tone[i] = static_cast<float>(std::sin(6.283185307179586 * 440.0 * i / sr)) * 0.6f;
    if (!writeWavStereo16("out/player_input_440.wav", tone, tone, sr)) { std::printf("FAIL: write input\n"); return 1; }

    // 2) Load + retune to 432, render offline.
    sg_music* m = sg_music_create(sr);
    int ok = sg_music_load(m, "out/player_input_440.wav");
    std::printf("  load=%d  duration=%.2fs\n", ok, sg_music_duration(m));
    sg_music_set_tuning(m, 432.0);
    // The retune runs on a background thread (in the app, playback continues live
    // while it renders). For this OFFLINE check, wait for it to finish before we
    // render so we measure the retuned buffer, not the not-yet-rendered one.
    std::this_thread::sleep_for(std::chrono::milliseconds(1500));

    std::vector<float> L(n), R(n);
    int done = 0;
    while (done < n) {
        int f = std::min(1024, n - done);
        sg_music_render_offline(m, L.data() + done, R.data() + done, f);
        done += f;
    }
    bool wrote = writeWavStereo16("out/player_tuned_432.wav", L, R, sr);

    double peak = 0.0;
    for (int i = sr; i < 2 * sr; ++i) peak = std::max(peak, static_cast<double>(std::fabs(L[i])));
    std::printf("  rendered, mid-peak=%.3f\n", peak);

    // Seek sanity: jump to 2.0s and confirm playback resumes with real audio
    // there (not silence) — guards the seek path / ready-window logic.
    sg_music_seek(m, 2.0);
    std::vector<float> sL(sr / 2), sR(sr / 2);
    sg_music_render_offline(m, sL.data(), sR.data(), sr / 2);
    double seekPeak = 0.0;
    for (int i = sr / 8; i < sr / 2; ++i) seekPeak = std::max(seekPeak, static_cast<double>(std::fabs(sL[i])));
    std::printf("  after seek to 2.0s, peak=%.3f\n", seekPeak);

    sg_music_destroy(m);

    bool pass = ok && wrote && peak > 0.05 && seekPeak > 0.05;
    std::printf(pass ? "PASS: file player decoded + retuned + rendered\n" : "FAIL\n");
    return pass ? 0 : 1;
}
