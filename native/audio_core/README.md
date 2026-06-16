# Sounds Good — shared C++ audio core

The single most important asset (architecture spec §4). Every module is a UI over this
engine, so it is built and validated first. No platform dependencies; float math; a flat
C ABI (`include/sg/capi.h`) for the Dart FFI boundary (spec §3).

## What's here (increment 1 — spec §10 step 1)
| Unit | File | Role |
|------|------|------|
| Oscillator, tuning, volume, soft limiter | `include/sg/Dsp.h` | primitives every module reuses |
| Binaural + isochronic generators | `include/sg/Generators.h`, `src/Generators.cpp` | Frequency Playground engine |
| Top-level engine (mode + master volume 1..11 + limiter) | `include/sg/AudioCore.h`, `src/AudioCore.cpp` | the object Dart drives |
| C ABI for FFI | `include/sg/capi.h`, `src/capi.cpp` | `sg_create / sg_render / …` |
| WAV writer (test util) | `include/sg/WavWriter.h` | renders audible proof files |
| Native smoke test | `tests/render_wav.cpp` | renders WAVs + asserts invariants |
| **numpy reference verifier** | `verify/verify_core.py` | **ground truth — runs with no compiler** |

Not yet built (later increments): true time-stretch pitch shift (SoundTouch), parametric EQ,
HRTF spatializer, Vinyl effects bus, timeline sequencer. See spec §4 / §10.

## Verify the DSP today (no C++ toolchain needed)
```
python verify/verify_core.py
```
Asserts binaural channel separation, isochronic gating, tuning cents math, the 1..11 volume
scale, and the soft limiter; writes proof WAVs to `verify/out/`. This is the ground truth the
compiled C++ test is checked against.

## Build the native core (once a C++ toolchain is installed)
Requires CMake + a C++17 compiler (e.g. MSVC C++ workload, or MinGW-w64).
```
cmake -S . -B build
cmake --build build --config Release
```
Targets:
- `sg_audio_core` — static library (links into the app's native glue and the test)
- `sg_audio_core_ffi` — shared library (`libsg_audio_core_ffi.{dll,so,dylib}`) for Dart FFI
- `render_wav` — smoke test; run it from its build dir, then re-check with the Python verifier

The C++ in `Dsp.h` / `Generators.cpp` mirrors `verify_core.py` formula-for-formula; keep the
two in lockstep so cross-validation stays meaningful.

## Status
✅ numpy reference verifier: **15/15 checks pass.**
⏳ native compile: pending a C++ toolchain on this machine (see root CLAUDE.md "Toolchain").
