#include "sg/Mp3Export.h"
extern "C" {
#include "layer3.h"   // shine MP3 encoder (vendored, LGPL)
}
#include <cstdio>
#include <cmath>
#include <vector>
#include <algorithm>

namespace sg {

static inline int16_t toS16(float x) {
    if (x < -1.0f) x = -1.0f; else if (x > 1.0f) x = 1.0f;
    return static_cast<int16_t>(std::lrintf(x * 32767.0f));
}

bool writeMp3(const char* path, int sampleRate, int bitrateKbps, long long totalFrames,
              const std::function<void(float*, float*, int)>& render) {
    if (!path || totalFrames <= 0) return false;
    if (shine_check_config(sampleRate, bitrateKbps) < 0) return false;

    shine_config_t cfg;
    shine_set_config_mpeg_defaults(&cfg.mpeg);
    cfg.wave.channels   = PCM_STEREO;
    cfg.wave.samplerate = sampleRate;
    cfg.mpeg.mode       = JOINT_STEREO;
    cfg.mpeg.bitr       = bitrateKbps;

    shine_t s = shine_initialise(&cfg);
    if (!s) return false;

    FILE* f = std::fopen(path, "wb");
    if (!f) { shine_close(s); return false; }

    const int spp = shine_samples_per_pass(s); // frames/channel per encode pass
    std::vector<float>   L(spp), R(spp);
    std::vector<int16_t> inter(static_cast<size_t>(spp) * 2);

    long long done = 0;
    while (done < totalFrames) {
        const int n = static_cast<int>(std::min<long long>(spp, totalFrames - done));
        render(L.data(), R.data(), n);                 // engine fills n frames
        for (int i = 0; i < spp; ++i) {                // pad the final pass with silence
            const bool live = i < n;
            inter[2 * i]     = live ? toS16(L[i]) : 0;
            inter[2 * i + 1] = live ? toS16(R[i]) : 0;
        }
        int written = 0;
        unsigned char* data = shine_encode_buffer_interleaved(s, inter.data(), &written);
        if (written > 0) std::fwrite(data, 1, static_cast<size_t>(written), f);
        done += n;
    }

    int written = 0;
    unsigned char* data = shine_flush(s, &written);
    if (written > 0) std::fwrite(data, 1, static_cast<size_t>(written), f);

    std::fclose(f);
    shine_close(s);
    return true;
}

} // namespace sg
