// Verifies the full-sphere 3D binaural placer: left/right (ILD+ITD), up/down
// (elevation brightness), distance attenuation, and click-free movement.
#include "sg/Spatializer3D.h"
#include "sg/Dsp.h"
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

static const int sr = 48000;
static const int blk = 480;

// Render a steady mono sine at `freq` placed at (az,el,dist) for `secs`; return
// tail RMS of each ear (settled, after the glide). Also tracks worst L jump.
static void place(double az, double el, double dist, double freq, double secs,
                  double& rmsL, double& rmsR, double* worstJump = nullptr) {
    Spatializer3D sp; sp.setSampleRate(sr); sp.setGlideMs(40.0);
    sp.setPosition(az, el, dist);
    const int total = static_cast<int>(secs * sr);
    std::vector<float> in(blk), L(blk), R(blk);
    double sumL = 0, sumR = 0; long cnt = 0; double phase = 0.0; double worst = 0; float lastL = 0;
    const int tailStart = total / 2;
    int done = 0;
    while (done < total) {
        const int n = std::min(blk, total - done);
        for (int i = 0; i < n; ++i) { in[i] = static_cast<float>(std::sin(kTwoPi * freq * (done + i) / sr)); }
        sp.process(in.data(), L.data(), R.data(), n, false);
        for (int i = 0; i < n; ++i) {
            if (worstJump && done + i > 0) worst = std::max(worst, (double)std::fabs(L[i] - lastL));
            lastL = L[i];
            if (done + i >= tailStart) { sumL += L[i] * L[i]; sumR += R[i] * R[i]; ++cnt; }
        }
        done += n;
    }
    rmsL = std::sqrt(sumL / std::max(1L, cnt));
    rmsR = std::sqrt(sumR / std::max(1L, cnt));
    if (worstJump) *worstJump = worst;
}

int main() {
    std::printf("Sounds Good — 3D spatializer test (sr=%d)\n", sr);
    const double piH = kTwoPi * 0.25;
    double l, r;

    // Front center: ears ~equal.
    place(0.0, 0.0, 1.0, 220.0, 1.0, l, r);
    check(std::fabs(l - r) < 0.15 * std::max(l, r) + 1e-6, "front-center: L ~ R", l > 0 ? r / l : 0);

    // Hard right: right ear louder.
    place(piH, 0.0, 1.0, 220.0, 1.0, l, r);
    check(r > l * 1.2, "hard right: R louder than L", l > 0 ? r / l : 0);

    // Hard left: left ear louder.
    place(-piH, 0.0, 1.0, 220.0, 1.0, l, r);
    check(l > r * 1.2, "hard left: L louder than R", r > 0 ? l / r : 0);

    // Elevation brightness: an 8 kHz source is brighter from above than below.
    double la, ra, lb, rb;
    place(0.0,  piH, 1.0, 8000.0, 1.0, la, ra);
    place(0.0, -piH, 1.0, 8000.0, 1.0, lb, rb);
    const double above = std::max(la, ra), below = std::max(lb, rb);
    check(above > below * 1.5, "above brighter than below (8 kHz)", below > 0 ? above / below : 0);

    // Front/back: a front source is brighter than the same source behind you
    // (the cue that makes front distinguishable from back).
    double lfr, rfr, lbk, rbk;
    place(0.0,            0.0, 1.0, 8000.0, 1.0, lfr, rfr); // front
    place(kTwoPi * 0.5,   0.0, 1.0, 8000.0, 1.0, lbk, rbk); // behind (az = pi)
    {
        const double front = std::max(lfr, rfr), back = std::max(lbk, rbk);
        check(front > back * 1.5, "front brighter than behind (8 kHz)", back > 0 ? front / back : 0);
    }

    // Distance keeps LOUDNESS constant (low tone ~ unaffected by air absorption):
    // a source stays equally loud near vs far.
    double ln, rn, lf, rf;
    place(0.0, 0.0, 0.3, 220.0, 1.0, ln, rn);
    place(0.0, 0.0, 3.0, 220.0, 1.0, lf, rf);
    {
        const double near = std::max(ln, rn), far = std::max(lf, rf);
        const double ratio = far > 0 ? near / far : 0;
        check(ratio > 0.8 && ratio < 1.25, "distance keeps loudness (low tone near==far)", ratio);
    }
    // ...but far still SOUNDS far: a high tone loses brightness with distance.
    double lhn, rhn, lhf, rhf;
    place(0.0, 0.0, 0.3, 9000.0, 1.0, lhn, rhn);
    place(0.0, 0.0, 3.0, 9000.0, 1.0, lhf, rhf);
    check(std::max(lhn, rhn) > std::max(lhf, rhf) * 1.3, "far is duller than near (9 kHz)",
          std::max(lhf,rhf) > 0 ? std::max(lhn,rhn)/std::max(lhf,rhf) : 0);

    // Click-free movement: orbit the source while playing; no big sample jumps.
    {
        Spatializer3D sp; sp.setSampleRate(sr); sp.setGlideMs(60.0);
        const int total = sr * 2;
        std::vector<float> in(blk), L(blk), R(blk);
        double worst = 0; float lastL = 0; int done = 0;
        while (done < total) {
            const int n = std::min(blk, total - done);
            const double frac = (double)done / total;
            sp.setPosition(-kTwoPi * 0.5 + kTwoPi * frac, 0.0, 1.0); // sweep azimuth
            for (int i = 0; i < n; ++i) in[i] = 0.5f * static_cast<float>(std::sin(kTwoPi * 220.0 * (done + i) / sr));
            sp.process(in.data(), L.data(), R.data(), n, false);
            for (int i = 0; i < n; ++i) { if (done + i > 0) worst = std::max(worst, (double)std::fabs(L[i] - lastL)); lastL = L[i]; }
            done += n;
        }
        // 220 Hz at 0.5 peak has a per-sample slew ~0.014; a click would be >>0.1.
        check(worst < 0.08, "orbiting source stays click-free", worst);
    }

    std::printf(failures ? "\n%d CHECK(S) FAILED\n" : "\nALL CHECKS PASSED\n", failures);
    return failures ? 1 : 0;
}
