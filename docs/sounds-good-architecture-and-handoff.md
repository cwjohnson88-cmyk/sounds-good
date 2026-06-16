# Sounds Good — Architecture & Build Handoff Spec (v1)

> **Working title:** Sounds Good — *Enhanced frequency tuning experience*
> **Purpose of this document:** the bridge between the validated prototypes and the production build. Drop it into a Claude Project alongside the Brief, Research Findings, and Compliance Guide. Hand individual sections to Claude Code as discrete implementation tasks.
>
> **What's been proven:** six interactive web prototypes (listed below) validate every core experience. They are *experience references*, not the codebase — the real app is Flutter + a shared native C++ DSP core. Where a prototype approximates something (e.g. pitch-shift via resampling), this spec says what the native build must do instead.

---

## 1. Product summary

Sounds Good is a cross-platform (iOS + Android) sound and frequency app: a "frequency playground and sound-experience tool" for generating, tuning, layering, and spatially composing tones, soundscapes, music, and meditations.

**Positioning discipline (governs all copy, names, labels, store metadata):** framed strictly as **entertainment and personal experimentation** — never health, medical, or treatment. Name things by what they *are* (e.g. "Theta range, 4–8 Hz"), never by a claimed effect. This rule is non-negotiable and applies to everything a user or reviewer can read. Full detail in the Compliance Guide; §9 of this doc summarizes enforcement points.

**Offline-first:** all core function (tone generation, tuning, EQ, soundscapes, spatial rendering, playback, recording, the meditation composer) runs entirely on-device with no network dependency. Network is optional and only for non-essential conveniences.

---

## 2. Prototype index (experience references)

| Prototype file | Module(s) it validates |
|---|---|
| `frequency-playground.html` | 2.1 Frequency Playground; 2.2 brainwave presets |
| `tune-your-music.html` | 2.4 Tune Your Own Music (tuning, parametric EQ, tone bed) |
| `sounds-good-drift.html` | 2.9 Sleep / drift-off (soundscapes, delta bed, timed taper, screen dim) |
| `sounds-good-voice.html` | 2.10 Voice recorder (library, clean-up, non-destructive voice EQ, layering) |
| `sounds-good-music.html` | Music library + playlists, player effects bus (vinyl, spatial, tuning, EQ), volume-to-11 + hearing safety |
| `sounds-good-meditation.html` | 2.8 Spatial multi-source placement + meditation/audiobook composer with scrubbable timeline, custom audio/MIDI import |

Each prototype's audio graph and UX map directly onto the native architecture below.

---

## 3. Tech stack (decided)

- **Framework:** **Flutter** (Dart) for one UI codebase across iOS + Android.
- **Audio/DSP:** a **shared C++ core** called from Dart via **FFI**. The heavy real-time work (oscillators, binaural/isochronic generation, pitch-shift, EQ, mixing, spatialization, the effects bus, scheduling) lives here so it is written once and behaves identically on both platforms.
- **Rationale:** the DSP must be native on both platforms regardless of framework, so a single C++ core is the efficient path; Flutter gives a consistent custom-instrument UI. If the team is strongly React-Native-fluent, RN is defensible, but Flutter + C++ FFI is the recommendation.

### Suggested project structure
```
sounds_good/
  lib/                      # Flutter/Dart app
    modules/                # one folder per module (playground, tune, drift, voice, music, meditation)
    audio/                  # Dart FFI bindings + audio service layer
    data/                   # models, on-device persistence (drift/Isar/sqlite)
    ui/                     # shared widgets, design tokens (dark instrument aesthetic)
  native/
    audio_core/             # shared C++ DSP engine (the heart of the app)
      oscillator, binaural, pitchshift (SoundTouch), eq, mixer,
      spatializer (HRTF), effects_bus (vinyl), sequencer, limiter, gate
    ios/                    # AVAudioEngine / PHASE / AVAudioSession glue
    android/                # Oboe / AAudio glue
  assets/                   # licensed soundscapes, HRTF data, IRs, instrument samples
```

### Native audio API mapping
| Concern | iOS | Android |
|---|---|---|
| Real-time output / low latency | AVAudioEngine, AVAudioSession | Oboe / AAudio |
| Pitch-shift (no tempo change) | AVAudioUnitTimePitch (or shared SoundTouch via C++) | SoundTouch via C++ |
| Spatial / HRTF | Apple PHASE / AVAudioEnvironmentNode (+ head-tracking) | Resonance Audio or Steam Audio, or custom HRTF in C++ |
| Background audio + lock-screen controls | Background Audio entitlement, MPNowPlayingInfo / remote commands | Foreground service + MediaSession |

---

## 4. The shared audio engine (C++ core)

This is the single most important asset. Every module is a UI over this engine. Build it first.

**Primitives**
- **Oscillators:** sine/triangle/square/sawtooth, per-channel frequency, sample-accurate.
- **Binaural generator:** independent left/right tones via true channel separation; `beat = |L − R|`; carrier + beat parameterization with derived L/R, and direct L/R entry. (Ref: `frequency-playground.html`.)
- **Isochronic/monaural generator:** single tone gated/pulsed at the beat rate (smooth gate to avoid clicks); works on speakers.
- **Pitch-shift / tuning:** **true time-stretch pitch shift** (wrap SoundTouch in the C++ core). Tuning standards 440 / 432 / 444 plus solfeggio reference tones; exact cents math (`cents = 1200·log2(target/440)`; 432 = −31.77¢, 444 = +15.67¢). A/B-against-440 in real time. **Precision is a selling point** — most "432 Hz" content online is sloppily retuned. *Prototype caveat: the web prototypes use resampling (tempo moves slightly on large shifts); the native core must use real time-stretch so tempo never changes.*
- **Parametric/graphic EQ:** multi-band biquad chain with live frequency-response readout; saved presets. Voice-tuned variant (warmth / body / presence / harsh / air bands) used non-destructively on recordings. (Ref: `tune-your-music.html`, `sounds-good-voice.html`.)
- **Mixer:** per-source gain + pan/position, master bus.
- **Gapless looping & sample-accurate scheduling** for long sessions and the timeline sequencer.

**Cross-cutting processing**
- **Spatializer (HRTF):** position any source in 3D around the listener; distance attenuation; smooth movement/orbit; optional head-tracking on supported hardware. Marketed as "spatial" / optionally "8K Spatial" (a market buzzword — keep technical/help text accurate: HRTF binaural). Architect meditation/audiobook audio so **voice and music are separate positioned objects**, not a pre-baked stereo mix. (Ref: `sounds-good-meditation.html`, `sounds-good-music.html`.)
- **Effects bus — "Vinyl" mode:** warmth EQ tilt + gentle high rolloff + surface crackle/hiss (intensity control) + light room reverb (use a real turntable-sampled impulse response natively) + subtle wow/flutter pitch modulation. Bypassable, neutral when off. (Ref: `sounds-good-music.html`.)
- **Output limiter:** soft limiter on the master so the volume control's "11" (see §7) pushes past unity without harsh clipping.
- **Noise gate + low-cut:** voice clean-up stage (rumble high-pass ~85 Hz + light gate). (Ref: `sounds-good-voice.html`.)

**Timeline sequencer (engine-level):** a session clock with per-source `startAt`, `fadeDur`, `loop` flag, and optional end; sources start/stop and fade according to a scrubbable playhead; seek re-evaluates which sources are active and at what loop offset. Supports one-shots (effects) and loops (beds). (Ref: `sounds-good-meditation.html`.) *Native build should add **keyframed volume automation lanes** (draw level curves over time) — beyond the prototype's live fades.*

---

## 5. Module-by-module spec

Each module reuses the engine above. Compliance notes per module are condensed from the Compliance Guide.

### 5.1 Frequency Playground (flagship)
- Live binaural + isochronic generator; carrier, beat rate, per-channel volume, waveform; live readout of **L / center-beat / R** and the **band** it falls in; save/name presets.
- Copy frames bands as *associated with* states, never *produces*. Headphones-required (binaural) + epilepsy/seizure/pregnancy/pacemaker + comfortable-volume notices.

### 5.2 Brainwave-range presets
- Curated band × use-case starting points (Delta/Theta/Alpha/Beta/Gamma; focus/creativity/movement/wind-down/sleep), built on the Playground engine. Neutral naming.

### 5.3 Guided meditation / Gateway-style journeys
- Narrated sessions over binaural/isochronic beds; graded progressions (relax → deeper) in the Hemi-Sync lineage. Describe states ("mind awake, body asleep") and *how* binaural beats are used to explore them; never promise outcomes. "Explore states people describe as…" is the safe construction.

### 5.4 Tune Your Own Music
- Import local file → retune (432/440/444 + fine cents, A/B), shape with parametric EQ (+ response curve), and lay a low-volume binaural **tone bed** under the track with independent level. **Local/imported, non-DRM files only** — cannot process Apple Music/Spotify/DRM. Set that expectation in UI.

### 5.5 Practitioner modes (massage, yoga; room to grow)
- Long, gapless, "set-and-leave-it" sessions; session timer / auto-fade-out; stripped-down client-facing screen. Each profession gets its own curated bank. Designed for easy addition of new segments (spa, reiki, sound bath).

### 5.6 Sleep / drift-off (Drift)
- Low/slow soundscapes (synthesized or licensed) + optional delta tone bed; **sleep timer with gradual volume taper to silence** (not an abrupt cut); gapless loop; screen dim/lock. "Designed to help you wind down and drift off" is fine; never "cures insomnia." (Ref: `sounds-good-drift.html`.)

### 5.7 Voice affirmation recorder
- Record own voice → **library of named takes** (e.g. "Prosperity," "Calm") the user builds and picks from. **Clean-up stage:** rumble cut + light noise gate. **Non-destructive voice EQ** (warmth/body/presence/harsh/air + "De-tinny" preset) applied at playback so the raw take stays clean. Layer under a soundscape/tone bed; loop; sleep-timer integration. **Privacy: on-device only by default, nothing uploaded;** any sync must be explicit opt-in and the store privacy label must match. Plain framing ("record and play back your own voice"); keep "subliminal/reprogram" language out. (Ref: `sounds-good-voice.html`.)

### 5.8 Spatial / immersive audio (cross-cutting layer)
- HRTF baseline on any headphones; layer Atmos/PHASE/head-tracking where supported. Multi-source placement: separate positioned objects that can move (e.g. music anchored, guiding voice orbiting). Some listeners dislike strong movement — keep it optional/tunable. (Ref: `sounds-good-meditation.html`.)

### 5.9 Music library + playlists (player)
- **Unlimited local library** (only device storage limits it); drag-and-drop / multi-import; **auto-read tags** (artist/album/genre/title) with **inline editing**; **browse by Genre / Artist / Album / Song**; **custom playlists** (create, add, reorder, remove). Player applies the effects bus: **tuning, EQ, tone bed, Vinyl mode, Spatial mode.** Hold files by reference; decode on demand (don't pre-decode the whole library). (Ref: `sounds-good-music.html`.)
- **No DRM/streaming integration** (platform limitation) — local/imported, non-DRM files only.

### 5.10 Archival "Rife" frequency bank — ❌ SCRAPPED / OUT OF SCOPE (user decision 2026-06-08; do not build)
- Present documented Rife frequencies **with his own historical labels as an archive** ("the frequencies Royal Rife documented, with his own labels"), tagged "**historical reference, not medical advice.**" **No disease names in store metadata.** Inside the app, frame any condition labels as *his documentation* (quotation/attribution), **never** an actionable "use X for Y" directory. Avoid action verbs and ASO keyword-stuffing of conditions. No efficacy claims of any kind.

### 5.11 Soundscape & world-music library
- Curated content other modules draw on: sacred/bell/organ-drone, Asiatic, Native American style, shamanic/rhythmic, sacred chant & recitation. **Sourcing rule:** original, commissioned, or properly licensed/royalty-free recordings, authentic and **accurately credited to their traditions**; confirm provenance/permissions for sacred/monastic material. Respect + product quality + rights protection.

### 5.12 Meditation / audiobook composer (capstone — combines 5.7, 5.8, 5.9, timeline)
- Top-down spatial stage with the listener's head at center; **drag sources to position them** (drum circle around you, chant in front, stream behind); distance sets near/far. Source palette: built-in synth elements (drums, chant, stream, bowl, wind) **+ record your voice (with tone EQ) + import your music + drop your own audio/MIDI files**. MIDI is rendered through a built-in synth (native: proper instrument samples/soundfonts). **Scrubbable timeline:** draggable playhead, each layer a clip you slide to reposition, **add = insert at playhead**, per-layer fade + loop/one-shot, live volume/fade riding during playback. Supports meditation authoring *and* audiobook/podcast sound design. (Ref: `sounds-good-meditation.html`.)

---

## 6. Data models (on-device persistence)

Use an on-device store (Isar / Drift / SQLite). Everything personal stays local by default.

- **Preset** (Playground/EQ/tuning): `{id, name, module, mode, carrier, beat, waveform, channelVols, eqBands[], tuningCents, createdAt}`
- **VoiceTake:** `{id, name, fileRef(on-device), duration, voiceEqPreset, createdAt}` — never uploaded by default.
- **Track (library):** `{id, fileRef, title, artist, album, genre, duration}` — tags auto-read, user-editable.
- **Playlist:** `{id, name, trackIds[], createdAt}`
- **Scene/Session (composer):** `{id, name, sources:[{type, fileRef|synthKind, x, z, vol, loop, startAt, fadeDur, eqPreset}], sessionDur, automation?[]}`
- **Settings:** `{volumeLevel(1–11), highVolumeSeconds, lastWarnAt, entitlements, theme}`

---

## 7. Volume + hearing safety

- **Volume scale 1–11** ("these go to eleven" — a Spinal Tap nod). **10 = normal full level; 11 = a genuine boost past unity** for those who want a bit more, made safe by the master **soft limiter** so it sounds fuller, not clipped.
- **Hearing-safety prompt:** accumulate playback time at high volume (≈ level 9+). After ~30 minutes cumulative, show a prompt the user must address (Lower volume / Continue), then reset the counter. Counts only while actually playing loud. (Ref: `sounds-good-music.html`.)

---

## 8. Editions & pricing (decided)

- **One app, two tiers, one store listing.** Single codebase; in-place upgrade (no reinstall, no re-buy).
- **Standard tier:** curated, finished experiences — presets, guided sessions, sleep, lullaby, practitioner banks — *without* deep editing controls.
- **Full unlock tier (paid IAP):** opens the entire controllable surface — Frequency Playground, music mixer + EQ, custom binaural/isochronic tuning, the experimental tone bank, the meditation composer, custom file/MIDI import, and saving custom presets.
- **Base tier: paid-upfront** (decided), with the full unlock as a further paid IAP. Both purchases use the platforms' **own in-app purchase systems**.

---

## 9. Compliance & copy enforcement (condensed)

Pull exact wording from the Compliance Guide. Enforcement points:
- **No effect/treatment/cure language** anywhere user- or reviewer-facing (feature names, labels, presets, screenshots, store text, ASO). Avoid: cure/treat/heal/therapy(as promise)/diagnose/"DNA repair"/"boosts immunity"/"clinically proven"/"evidence-based formula"/any *disease name + "use this for it."* Safe: relax/focus/calm/sleep/meditation/"explore"/"experiment with"/"associated with"/"general wellness."
- **Disclaimer** (original text, not copied from another app) at first launch, in Settings, and on the listing support page: entertainment/experimental; not a medical device; doesn't diagnose/treat/cure/prevent; consult a professional if epilepsy/seizure/pregnant/pacemaker/implant; comfortable volume; headphones; "historical frequency info is reference, not medical advice."
- **Rife** = historical archive, no disease names in store metadata, no "use X for Y." (See 5.10.)
- **Frequency features** carry headphone (binaural) + epilepsy/seizure/pregnancy/pacemaker + comfortable-volume notices.
- **Tune-your-own-music**: local/non-DRM files only — set expectation in UI.
- **Voice recordings** on-device by default; privacy label must match real behavior.
- **No health *measurement* implications** — the app measures nothing physiological; never imply it does.
- **Metadata = reality** (screenshots/description/keywords match the app, no claims). **Privacy label = behavior.** IAP via platform systems. Ads (if ever) never targeted with health-type data.
- **Lullaby/baby mode positioned for parents** (an adult's tool), not as a kids' app, to avoid Kids Category / Families regimes.
- **Cultural/world audio** licensed and accurately credited.
- Expect 1–2 review iterations; re-read both stores' current policies right before submitting. Worth a short attorney review of the Rife framing and disclaimer before a commercial launch.

---

## 10. Build order / milestones

1. **Shared C++ audio core** + Flutter FFI bindings + audio service layer (oscillators, binaural/isochronic, gapless scheduling, master + limiter). *Everything depends on this.*
2. **Frequency Playground** + brainwave presets + preset persistence + soundscape layering. (MVP core.)
3. **Tune Your Own Music:** local-file import, **true time-stretch** tuning, parametric EQ, tone bed mixer. (MVP.)
4. **Guided meditation + lullaby + practitioner modes** + the soundscape/world-music content library (5.11).
5. **Drift (sleep)** + **Voice recorder** (library, clean-up, voice EQ) — both reuse the mixer/timer/taper.
6. **Music library + playlists** + effects bus (**Vinyl**, **Spatial**), volume-to-11 + hearing safety.
7. **Spatial/immersive pass** (HRTF baseline → PHASE/Atmos/head-tracking) and the **Meditation/audiobook composer** (multi-source placement + timeline). Add **keyframed automation** here.
8. ~~**Archival "Rife" bank**~~ — SCRAPPED / out of scope (user decision 2026-06-08); skip.
9. Store prep: copy pass against §9, screenshots, privacy labels, IAP, attorney review.

---

## 11. Honest gaps — what the prototypes approximate vs. what to build natively

| Area | Prototype does | Native build must do |
|---|---|---|
| Pitch-shift tuning | resampling (tempo drifts on big shifts) | **true time-stretch** (SoundTouch / AVAudioUnitTimePitch) — tempo never moves |
| MIDI playback | simple built-in triangle synth | proper **instrument samples / soundfonts** |
| Spatial audio | Web Audio HRTF panner | **PHASE / Atmos + optional head-tracking** (anchors field as head turns) |
| Volume automation | live fade riding | **keyframed automation lanes** drawn over the timeline |
| Cultural soundscapes | synthesized placeholders | **authentic, licensed, credited recordings** |
| Metadata tags | CDN tag-reader (needs network) | **native, bundled tag reading** (fully offline) |
| Persistence | in-memory (per session) | **on-device database** (presets, takes, playlists, scenes) |
| Vinyl reverb | synthesized impulse | **real turntable-sampled IR** |

---

## 12. How to hand this to Claude Code

- Start with **§4 (audio core)** as its own task set — it's the foundation and the riskiest. Validate binaural separation, gapless loop, pitch-shift, and the limiter before building UI.
- Then take modules in **§10 order**, each as a task: give Claude Code the relevant **§5 module spec + the matching prototype file** as the experience reference, plus **§6 data model** and **§9 compliance** notes for that module.
- Keep the **no-claims discipline (§1, §9)** in every prompt that generates user-facing text.
- Treat the prototypes as "make it feel like this," not "port this code" — the web Web Audio graphs map conceptually to the native engine, but the implementations differ.

---

## 13. Open items

- Price points for Standard and Full unlock.
- Build vs. commission vs. generate the meditation/soundscape content library.
- Final brand/visual identity beyond the working "Sounds Good" wordmark and dark-instrument aesthetic.
- MVP cut line: ship Playground + presets first, or a fuller first release?
- Whether/when to add practitioner sub-modes (spa, reiki, sound bath) and additional world-music banks.
