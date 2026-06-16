// Minimal 16-bit PCM stereo WAV writer — test/inspection utility only (not shipped).
// Lets the native test render audible proof files you can open and listen to.
#pragma once
#include <cstdint>
#include <cstdio>
#include <vector>
#include <string>
#include <algorithm>
#include <cmath>

namespace sg {

inline bool writeWavStereo16(const std::string& path,
                             const std::vector<float>& left,
                             const std::vector<float>& right,
                             int sampleRate) {
    const uint32_t frames = static_cast<uint32_t>(std::min(left.size(), right.size()));
    const uint16_t channels = 2, bits = 16;
    const uint32_t byteRate = static_cast<uint32_t>(sampleRate) * channels * (bits / 8);
    const uint16_t blockAlign = channels * (bits / 8);
    const uint32_t dataBytes = frames * blockAlign;

    FILE* f = std::fopen(path.c_str(), "wb");
    if (!f) return false;

    auto u32 = [&](uint32_t v){ std::fwrite(&v, 4, 1, f); };
    auto u16 = [&](uint16_t v){ std::fwrite(&v, 2, 1, f); };

    std::fwrite("RIFF", 1, 4, f); u32(36 + dataBytes); std::fwrite("WAVE", 1, 4, f);
    std::fwrite("fmt ", 1, 4, f); u32(16); u16(1); u16(channels);
    u32(static_cast<uint32_t>(sampleRate)); u32(byteRate); u16(blockAlign); u16(bits);
    std::fwrite("data", 1, 4, f); u32(dataBytes);

    for (uint32_t i = 0; i < frames; ++i) {
        float l = std::max(-1.0f, std::min(1.0f, left[i]));
        float r = std::max(-1.0f, std::min(1.0f, right[i]));
        int16_t li = static_cast<int16_t>(std::lround(l * 32767.0f));
        int16_t ri = static_cast<int16_t>(std::lround(r * 32767.0f));
        std::fwrite(&li, 2, 1, f); std::fwrite(&ri, 2, 1, f);
    }
    std::fclose(f);
    return true;
}

} // namespace sg
