# Prototype index

These are **experience references** — open one to feel how a module should behave, then build
the real version (Flutter UI + shared C++ audio core). They are NOT code to copy (spec §12:
"make it feel like this," not "port this code"). Each is a self-contained HTML file using the
Web Audio API; the shipping app re-implements the audio in the C++ DSP core (spec §4).

Filenames match the architecture spec's §2 prototype index exactly.

| File | Module(s) | What it demonstrates |
|------|-----------|----------------------|
| `frequency-playground.html` | 2.1 Playground; 2.2 Brainwave presets | Binaural + isochronic generator: carrier, beat rate, L/R/center-beat readout, brainwave-band map, waveform select, session presets |
| `tune-your-music.html` | 2.4 Tune Your Own Music | Import a local file → live retune (432/440/444 + fine cents), parametric EQ, layered binaural tone bed, A/B compare |
| `sounds-good-drift.html` | 2.9 Sleep / Drift-off | Soundscapes (rain/ocean/drone) + delta tone bed, sleep-timer with gentle taper-to-silence, dim screen |
| `sounds-good-voice.html` | 2.10 Voice recorder | Record/import a take → named library, clean-up (rumble cut, noise gate), non-destructive voice EQ, mix under a background bed, sleep-timer fade |
| `sounds-good-music.html` | 5.9 Music library + player | On-device library + playlists, tag editing, player effects bus (vinyl, tuning, EQ, tone bed, spatial), volume-to-11 hearing-safety warning |
| `sounds-good-meditation.html` | 2.8 Spatial; 5.12 Composer | HRTF spatial stage — drag sounds around the head, add voice/music/MIDI, scrubbable timeline with per-source fades |

## Shared conventions (carried into the native build)
- **Binaural needs headphones** (one tone per ear); **isochronic / monaural works on speakers** — offer both where relevant.
- **Tone bed** = a quiet binaural bed layered under other audio; carrier ± beat/2 per channel.
- **Tuning** is described by character + history ("warmer, slightly lower"), never by effect. Native build uses **true time-stretch** (prototypes use resampling — spec §11).
- Every screen carries the **"entertainment and personal experimentation only"** disclaimer and the epilepsy/pacemaker/pregnancy safety notice (compliance guide §4).
- Cultural elements in the composer are **synthesized placeholders** — ship with licensed, credited recordings (spec §5.11, §11).
- See spec **§11** for the full prototype-approximation → native-requirement table.
