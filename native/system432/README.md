# SG 432 System Tuner (Windows system-wide 432 Hz)

Retunes **all** Windows audio (Spotify, YouTube, browsers, games — anything that
plays through the default output device) from 440 Hz reference down to 432 Hz
(-31.77 cents), in real time, at the driver level.

## How it works

`sg432_vst.dll` is a minimal VST2-compatible effect plugin (clean-room ABI, no
Steinberg SDK) wrapping the same vendored **Signalsmith Stretch** engine the app
uses for its own 432 tuning. It is hosted by **Equalizer APO** — the established
open-source Audio Processing Object host that sits in Windows' audio driver
chain — so every app's audio passes through it before the speakers/headphones.

**Verified** (build_and_test.ps1 → test_host.cpp loads the DLL exactly like a
VST host and measures the output):

| | 48 kHz | 44.1 kHz |
|---|---|---|
| 440 Hz in → out | 431.92 Hz | 432.12 Hz |
| Added latency | ~87 ms | ~87 ms |

Config choice is empirical (see comment in `sg432_vst.cpp`): 0.09 s block is
both MORE accurate than the library's default preset (0.12 s) and lower-latency;
0.06 s is audibly off-pitch (+1.3..2 Hz) — do not "optimize" it down.

## Setup (one-time)

1. Install **Equalizer APO**: https://sourceforge.net/projects/equalizerapo/
   - In its Configurator, tick your playback device(s) → reboot when asked.
2. Copy `build\sg432_vst.dll` somewhere stable, e.g.
   `C:\Program Files\EqualizerAPO\config\sg432\sg432_vst.dll`.
3. Edit `C:\Program Files\EqualizerAPO\config\config.txt` and add the line:

   ```
   VSTPlugin: Library "C:\Program Files\EqualizerAPO\config\sg432\sg432_vst.dll"
   ```

   Equalizer APO hot-reloads `config.txt` on save — 432 mode is ON immediately.
4. To turn it OFF, comment the line out (prefix `#`) and save.

Notes:
- EVERYTHING is shifted, including system sounds and video audio. The ~87 ms
  also delays audio slightly relative to video (minor lip-sync offset).
- The app's own playback should NOT be double-shifted: turn the app's own
  432 tuning to 440/Standard while system 432 is on (or vice versa).

## Build

```
powershell -ExecutionPolicy Bypass -File build_and_test.ps1
```

Outputs `build\sg432_vst.dll` + runs the frequency/latency verification
(exit 0 = pass).
