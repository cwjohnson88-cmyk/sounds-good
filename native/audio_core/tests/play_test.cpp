// Audible device test: opens the real audio device through the C ABI and plays a
// short binaural tone. Proves the real-time output path (miniaudio) works on the
// host. Returns 0 if the device opened, non-zero otherwise.
#include "sg/capi.h"
#include <cstdio>
#if defined(_WIN32)
  #include <windows.h>
  static void sleep_ms(int ms) { Sleep(ms); }
#else
  #include <unistd.h>
  static void sleep_ms(int ms) { usleep(ms * 1000); }
#endif

int main() {
    sg_engine* e = sg_create(48000.0);
    sg_set_mode(e, 0);                 // binaural
    sg_set_carrier(e, 220.0);
    sg_set_beat(e, 10.0);
    sg_set_channel_gains(e, 0.5f, 0.5f);
    sg_set_volume_level(e, 6);

    std::printf("Opening audio device and playing a ~220 Hz tone for 1.5s...\n");
    int ok = sg_start(e);
    std::printf("  sg_start -> %d, sg_is_playing -> %d\n", ok, sg_is_playing(e));
    if (ok) sleep_ms(1500);
    sg_stop(e);
    std::printf("  stopped; sg_is_playing -> %d\n", sg_is_playing(e));
    sg_destroy(e);

    std::printf(ok ? "PASS: real-time audio output works\n"
                   : "FAIL: audio device did not open\n");
    return ok ? 0 : 1;
}
