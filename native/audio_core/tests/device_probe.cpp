// What sample rates can this machine's audio hardware actually open?
//
// The app builds its engine at 48 kHz everywhere, which caps tone generation at
// 24 kHz (Nyquist). Whether a desktop could go higher is not a code question but
// a hardware one, so this asks the device directly rather than assuming.
// miniaudio is compiled into this exe rather than linked: the shared library
// builds it as an internal translation unit and does not export its symbols.
#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#include "miniaudio.h"

#include <cstdio>
#include <vector>
#include <algorithm>

int main() {
    ma_context ctx;
    if (ma_context_init(nullptr, 0, nullptr, &ctx) != MA_SUCCESS) {
        std::printf("could not init audio context\n");
        return 1;
    }
    ma_device_info* playback = nullptr; ma_uint32 nPlayback = 0;
    ma_device_info* capture = nullptr;  ma_uint32 nCapture = 0;
    if (ma_context_get_devices(&ctx, &playback, &nPlayback, &capture, &nCapture) != MA_SUCCESS) {
        std::printf("could not enumerate devices\n");
        ma_context_uninit(&ctx);
        return 1;
    }
    std::printf("Playback devices on this machine (%u)\n\n", nPlayback);
    for (ma_uint32 i = 0; i < nPlayback; ++i) {
        ma_device_info info;
        if (ma_context_get_device_info(&ctx, ma_device_type_playback,
                                       &playback[i].id, &info) != MA_SUCCESS)
            continue;
        std::vector<ma_uint32> rates;
        for (ma_uint32 k = 0; k < info.nativeDataFormatCount; ++k) {
            const ma_uint32 sr = info.nativeDataFormats[k].sampleRate;
            if (sr && std::find(rates.begin(), rates.end(), sr) == rates.end())
                rates.push_back(sr);
        }
        std::sort(rates.begin(), rates.end());
        std::printf("  %s%s\n", info.name, playback[i].isDefault ? "   [DEFAULT]" : "");
        if (rates.empty()) {
            std::printf("      (no native formats reported)\n");
        } else {
            std::printf("      rates: ");
            for (size_t k = 0; k < rates.size(); ++k)
                std::printf("%s%u", k ? ", " : "", rates[k]);
            std::printf("\n      highest tone this device could carry: %.0f Hz (Nyquist)\n",
                        rates.back() * 0.5);
        }
    }
    // Can we actually OPEN a device above 48 kHz? Enumeration can lie; try it.
    std::printf("\nActually opening the default device at each rate:\n");
    for (ma_uint32 sr : {48000u, 96000u, 192000u}) {
        ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
        cfg.playback.format   = ma_format_f32;
        cfg.playback.channels = 2;
        cfg.sampleRate        = sr;
        cfg.dataCallback      = [](ma_device*, void* out, const void*, ma_uint32 frames) {
            std::fill_n(static_cast<float*>(out), frames * 2, 0.0f); // silence
        };
        ma_device dev;
        if (ma_device_init(nullptr, &cfg, &dev) == MA_SUCCESS) {
            std::printf("  %6u Hz -> OPENED (device reports %u Hz) => ceiling %.0f Hz\n",
                        sr, dev.sampleRate, dev.sampleRate * 0.5);
            ma_device_uninit(&dev);
        } else {
            std::printf("  %6u Hz -> refused\n", sr);
        }
    }
    ma_context_uninit(&ctx);
    return 0;
}
