// HearEngine (Sound Amplifier) offline verification:
//   1. boost applies the expected gain (level 6 = +18 dB = 7.94x)
//   2. balance -1 mutes the right... (left-only)
//   3. the limiter caps output below its ceiling even at max boost on loud input
//   4. EQ band gain shapes the signal (+12 dB @ 2k ~= 3.98x)
#include "sg/capi.h"
#include <cmath>
#include <cstdio>
#include <vector>

static double rms(const std::vector<float>& x, size_t from) {
    double s = 0; size_t c = 0;
    for (size_t i = from; i < x.size(); ++i) { s += x[i] * x[i]; ++c; }
    return std::sqrt(s / c);
}

int main() {
    const double sr = 48000.0;
    const int n = static_cast<int>(sr * 2);
    const size_t skip = static_cast<size_t>(sr / 2); // skip smoothing ramp-in
    std::vector<float> in(n), L(n), R(n);

    auto sine = [&](double freq, float amp) {
        for (int i = 0; i < n; ++i) in[i] = amp * static_cast<float>(std::sin(2.0 * 3.14159265358979 * freq * i / sr));
    };

    bool ok = true;

    // 1. Boost: quiet 440 tone, level 6 -> +18 dB (7.94x).
    sg_hear* h = sg_hear_create(sr);
    sg_hear_set_boost(h, 6);
    sine(440.0, 0.01f);
    sg_hear_process_offline(h, in.data(), L.data(), R.data(), n);
    double base = 0.01 / std::sqrt(2.0);
    double got = rms(L, skip);
    double ratio = got / base;
    printf("boost 6: rms ratio %.2fx (theory 7.94x)\n", ratio);
    if (ratio < 6.5 || ratio > 9.5) { printf("FAIL: boost gain\n"); ok = false; }
    sg_hear_destroy(h);

    // 2. Balance -1: right ear silent, left present.
    h = sg_hear_create(sr);
    sg_hear_set_boost(h, 4);
    sg_hear_set_balance(h, -1.0f);
    sine(440.0, 0.05f);
    sg_hear_process_offline(h, in.data(), L.data(), R.data(), n);
    double lVal = rms(L, skip), rVal = rms(R, skip);
    printf("balance -1: L %.4f R %.4f\n", lVal, rVal);
    if (!(lVal > 0.01 && rVal < lVal * 0.02)) { printf("FAIL: balance\n"); ok = false; }
    sg_hear_destroy(h);

    // 3. Limiter: loud input + max boost must stay under the 0.9 ceiling.
    h = sg_hear_create(sr);
    sg_hear_set_boost(h, 11);
    sine(440.0, 0.8f);
    sg_hear_process_offline(h, in.data(), L.data(), R.data(), n);
    float peak = 0;
    for (int i = 0; i < n; ++i) peak = std::max(peak, std::fabs(L[i]));
    printf("limiter: peak %.3f (ceiling 0.9)\n", peak);
    if (peak > 0.901f) { printf("FAIL: limiter ceiling\n"); ok = false; }
    sg_hear_destroy(h);

    // 4. EQ: +12 dB @ 2k on a 2 kHz tone vs flat.
    h = sg_hear_create(sr);
    sg_hear_set_boost(h, 0);
    sine(2000.0, 0.05f);
    sg_hear_process_offline(h, in.data(), L.data(), R.data(), n);
    double flat = rms(L, skip);
    sg_hear_destroy(h);
    h = sg_hear_create(sr);
    sg_hear_set_boost(h, 0);
    sg_hear_set_eq(h, 3, 12.0f); // band 3 = 2k
    sg_hear_process_offline(h, in.data(), L.data(), R.data(), n);
    double eqd = rms(L, skip);
    sg_hear_destroy(h);
    double eqRatio = eqd / flat;
    printf("eq +12dB@2k: ratio %.2fx (theory 3.98x)\n", eqRatio);
    if (eqRatio < 3.0 || eqRatio > 5.0) { printf("FAIL: eq band\n"); ok = false; }

    printf(ok ? "hear_test PASS\n" : "hear_test FAILED\n");
    return ok ? 0 : 1;
}
