// Drift soundscape test via the C ABI: render each soundscape offline, confirm
// it produces non-silent audio, and write demo WAVs for listening.
#include "sg/capi.h"
#include "sg/WavWriter.h"
#include <vector>
#include <cmath>
#include <cstdio>
#include <algorithm>

using namespace sg;

static int failures = 0;
static void check(bool ok, const char* what, double detail) {
    std::printf("  [%s] %s  (%.3f)\n", ok ? "PASS" : "FAIL", what, detail);
    if (!ok) ++failures;
}

static double renderAndPeak(int scape, const char* file, bool bed) {
    const int sr = 48000, n = sr * 3;
    sg_drift* d = sg_drift_create(sr);
    sg_drift_set_scape(d, scape);
    sg_drift_set_bed(d, bed ? 1 : 0, 2.0, 0.16f);
    sg_drift_set_volume(d, 8);
    std::vector<float> L(n), R(n);
    int done = 0;
    while (done < n) { int f = std::min(1024, n - done); sg_drift_render_offline(d, L.data()+done, R.data()+done, f); done += f; }
    writeWavStereo16(file, L, R, sr);
    sg_drift_destroy(d);
    double peak = 0;
    for (int i = sr / 2; i < n; ++i) peak = std::max(peak, (double)std::fabs(L[i]));
    return peak;
}

int main() {
    std::printf("Sounds Good Drift soundscape test\n");
    double rain  = renderAndPeak(0, "out/drift_rain.wav",  false);
    double ocean = renderAndPeak(1, "out/drift_ocean.wav", false);
    double drone = renderAndPeak(2, "out/drift_drone.wav", false);
    double bed   = renderAndPeak(1, "out/drift_ocean_bed.wav", true);
    check(rain  > 0.02, "rain non-silent",  rain);
    check(ocean > 0.02, "ocean non-silent", ocean);
    check(drone > 0.02, "drone non-silent", drone);
    check(bed   > 0.02, "ocean + delta bed non-silent", bed);
    std::printf(failures ? "\n%d CHECK(S) FAILED\n" : "\nALL CHECKS PASSED\n", failures);
    return failures ? 1 : 0;
}
