# Sound / Frequency App — Project Brief

> Working seed document for the project. Drop this into a Claude Project as context, refine the open questions, then hand the relevant sections to Claude Code for implementation.

---

## 1. Vision

A cross-platform (iOS + Android) sound and frequency app that lets people **experiment with and listen to** binaural beats, brainwave-targeted tones, guided meditations, immersive soundscapes, and frequency-shifted playback of their own audio.

**One-liner:** *A frequency playground and sound-experience app — generate, tune, and explore tones and soundscapes, your way.*

### Positioning (important — this shapes all copy)
- Framed as **entertainment and personal experimentation**, not health or medical treatment.
- **No claims** that any frequency, beat, or tone produces a specific physiological, psychological, or medical effect.
- The "no claims" discipline applies to **everything users and reviewers can read**: feature names, button labels, preset titles, screenshots, store description, and marketing — not just a single disclaimer screen.
- Safe pattern: name things by what they *are*, not what they supposedly *do*. e.g. "Theta range (4–8 Hz) session" ✅ rather than "Theta healing for deep sleep" ❌.

---

## 2. Core Modules

### 2.1 Frequency Playground (flagship / differentiator)
A live tone generator the user controls in real time:
- Left-ear frequency + right-ear frequency (independent) → **binaural** mode (requires stereo headphones; the brain perceives the difference, e.g. 200 Hz left + 210 Hz right = 10 Hz beat).
- Single tone with on/off pulsing → **isochronic / monotone** mode (works on speakers, no headphones needed).
- Adjustable: beat/pulse rate, base carrier frequency, volume per channel, optional waveform (sine to start; saw/square/triangle later).
- Optional layering: tone over a background soundscape (rain, drone, etc.).
- Save / name custom presets.
- **Suggestive range guides:** lightweight, in-context hints showing common ranges people explore (e.g. "many people experiment around 4–8 Hz here"), framed as exploration prompts — never as claims of effect. Helps newcomers dial in without us asserting outcomes.
- This same engine powers every other module below.

### 2.2 Brainwave-range presets
Curated starting points built on the Playground engine, organized by frequency band and *use case* (named neutrally):
- Delta (~0.5–4 Hz), Theta (~4–8 Hz), Alpha (~8–13 Hz), Beta (~13–30 Hz), Gamma (~30 Hz+).
- Use-case bundles: focus, creativity, "movement/energy" (workout), wind-down, sleep.

### 2.3 Guided meditation
- Narrated sessions layered over binaural/isochronic backing tracks.
- Library by length and theme; let users pick the backing band.
- **Exploratory / Gateway-style journeys:** graded sessions (relaxation → progressively deeper states) in the lineage of Robert Monroe's Hemi-Sync. Copy *describes* states like "mind awake, body asleep" and out-of-body experiences, and explains how the binaural beats Monroe developed are used to support exploring them — without promising any particular outcome. The experience is the draw; results are the user's own.

### 2.4 "Tune your own music" player
- User imports/plays their **own** audio files and the app shifts the pitch/tuning (e.g. standard 440 Hz → 432 Hz is a downward shift of ~31.77 cents).
- **Critical constraint (read before designing this):** on iOS you generally **cannot** intercept or process audio from Spotify, Apple Music, or other apps, and DRM-protected streaming audio can't be processed. This feature realistically works on **local files the user imports** or non-DRM tracks in their device library — not on streaming services. Set that expectation in the UI.
- Pitch-shift without changing tempo is a solved problem (see tech notes).
- **State-of-the-art equalizer:** pair the player with a high-quality graphic/parametric EQ — multi-band control, saved presets, and the ability to combine EQ shaping with the tuning/frequency shift on the user's own tracks.
- **Layered listening (key experience):** the player isn't just a tuner — it's a mixer. On top of the user's own track the app can lay a **low-volume binaural/tone bed** plus the tuning shift plus EQ, all at once. Use-case starting points (named neutrally): *Workout/Movement*, *Creative flow*, *Relaxed listening / art*, etc. The user controls the bed's volume independently so it sits quietly under the music or comes forward as they like.

### 2.5 Practitioner modes (massage, yoga — room to grow)
- Dedicated experiences for professionals, each with its **own curated sound bank** of quality tracks at the relevant frequencies/tunings.
  - **Massage therapists:** long-duration, gapless relaxation sessions.
  - **Yoga practitioners:** session-paced soundscapes following a flow arc (warm-up → flow → savasana), with a sensible energy curve.
- Shared traits: long sessions, simple "set it and leave it" controls, session timer / auto-fade-out, and a stripped-down client-facing screen (big controls, no clutter).
- Designed so new segments drop in easily later (spa, reiki, sound bath, waiting rooms, etc.).

### 2.6 Baby / lullaby mode
- Lullabies and soft soundscapes; sleep timer; screen-dim / lock during playback so a phone left in a crib room stays dark and quiet.

### 2.7 Archival frequency bank ("Rife" sets)
- Include the documented frequencies Rife used **and the original purposes/conditions he associated with each**, presented as **his historical record / archive** — "these are the frequencies he used and what he used them for" — for users to explore on their own via the Playground engine.
- **No efficacy claims of any kind.** Whether they do anything is left entirely to the user.
- **Shippability flag (build/store, not science):** the part app reviewers scrutinize isn't the frequencies — it's a frequency placed *next to a disease name as a "use this for that" menu*, which can read as an implied treatment claim even with a disclaimer. So present it explicitly as **Rife's own historical labels / an archive**, with a "historical reference, not medical advice" note — not as a what-to-use-for-what directory. Same content, safer presentation.

### 2.8 Immersive / spatial audio (cross-cutting layer)
- Note on terminology: **"8K" is a video resolution, not an audio spec.** The right concepts here are **spatial audio** — Dolby Atmos, binaural HRTF rendering, ambisonics, and optional head-tracking — to create the "inside the sound" feeling.
- **Multi-source placement (great for meditation):** position separate audio layers at different points in the space and move them — e.g. music anchored in one location while the guiding voice / body-relaxation sequence drifts around the listener. This separation of layers in 3D space is exactly what spatial audio does well.
- Treat this as an enhancement layer applied to meditations/soundscapes rather than a separate module.

### 2.9 Sleep / drift-off mode
- A dedicated experience for falling into deep sleep: low, slow soundscapes with an optional delta-range bed.
- Sleep timer with a **gradual volume taper** to silence (rather than an abrupt stop), gapless looping, and screen-dim/lock so the phone goes dark.

### 2.10 Voice affirmation recorder
- Users record their **own voice** (affirmations, mantras, notes) and play it back layered under a soundscape or low tone bed — e.g. to listen to as they fall asleep.
- Adjustable voice level (quiet/background up to foreground), loop, and sleep-timer integration; reuses the mixer from 2.4.
- **Privacy by default:** recordings are personal data — store them **on-device only** unless the user explicitly opts into any sync. No uploading by default.
- Framing note: describe it plainly as "record and play back your own voice" — keep "subliminal/reprogram your mind" type language out of store-facing copy, consistent with the no-claims approach.

### 2.11 Soundscape & world-music library
Curated content the other modules draw from — properly licensed or original recordings:
- **Sacred / bell & tonal:** bell tones, singing-bowl timbres, organ-style drones in the chosen tunings — the cathedral aesthetic for people who love that sound. (The fully immersive spatial version lives in 2.8.)
- **Asiatic meditation & relaxation:** East / South / Southeast Asian instrumentation, modes, and ambiences.
- **Native American style:** drumming and wood-flute soundscapes.
- **Shamanic / deep cultural rhythmic:** frame-drum journeys, chant, trance rhythms and other deep cultural sound traditions.
- **Sacred chant & vocal recitation:** Tibetan throat/overtone chanting, Thai (Theravada) Buddhist monk recitations and Pali chanting, and similar devotional vocal traditions — layered under the overlays, binaural beds, and meditation music for a deep, resonant base.
- Room to grow: Himalayan/Tibetan bowls, didgeridoo, gongs, etc.
- **Sourcing note:** use original, commissioned, or properly licensed/royalty-free recordings — ideally authentic performances, accurately credited to the tradition. Sacred/monastic recitations especially: confirm provenance and recording permissions (some are tied to specific monasteries or performers). That's both respectful and better product (authenticity is the appeal), and it heads off appropriation or rights issues.

---

## 3. Research Backlog (for the deep-research phase)

Questions to investigate and document before/while building. (These are research prompts — not assumptions of fact.)

**Frequencies & tuning**
- History and current state of the 432 Hz vs 440 Hz tuning debate; what's actually claimed vs. what's established; why people prefer one over the other.
- Standard recording/broadcast tuning conventions and how pitch-shifting maps mathematically (cents, ratios).

**Binaural beats & entrainment**
- The actual research base for binaural beats and isochronic tones: what studies exist, effect sizes, where evidence is strong vs. thin vs. absent. (Useful for honest design + neutral copy, *not* for making claims.)
- Which frequency ranges people commonly associate with focus/relaxation/sleep and the rationale.

**Immersive audio**
- Survey of spatial-audio approaches usable in a mobile app: Apple PHASE, Dolby Atmos, Google Resonance/Steam Audio, HRTF binaural rendering, head-tracking support per platform.

**Experimental frequencies**
- Historical background on Rife-style frequency sets — purely as documented history, with clear separation between historical claims and scientific consensus, to inform neutral framing.

**Market & compliance** — ✅ *researched; see the App-Store Compliance & Wording Guide.*
- How comparable apps word their disclaimers and store listings to stay in the "entertainment" lane.
- Apple App Store + Google Play policies on health/wellness wording and medical claims.

---

## 4. Technical Considerations

**Cross-platform approach**
- One codebase across iOS + Android: **Flutter** (Dart) or **React Native** (TS/JS). Audio-heavy real-time work may need a thin native layer.

**Audio engine / DSP**
- Real-time tone generation (sine/iso/binaural): trivial on both platforms — native oscillators or a small DSP loop.
- Pitch-shift without tempo change: iOS `AVAudioEngine` + `AVAudioUnitTimePitch`; Android via Oboe/AAudio + a library like SoundTouch; or a cross-platform engine (e.g. Superpowered).
- Gapless/looping playback and precise scheduling for meditations and long sessions.
- Background audio + lock-screen controls on both platforms (entitlements/permissions needed).

**Spatial audio**
- Start with HRTF binaural panning for "immersive" feel; layer Atmos/PHASE later where supported.

**The streaming constraint (repeat, because it drives architecture)**
- Plan the "tune your own music" feature around **imported local files**, not third-party streaming output.

---

## 5. Content & Licensing
- Guided meditation narration, lullabies, and soundscapes must be **original, commissioned, or properly licensed/royalty-free** — you can't ship copyrighted tracks.
- The "tune your own music" feature neatly sidesteps licensing because it's the *user's* files on *their* device.
- Generated tones are yours by definition — no licensing issues.

---

## 6. Compliance & Wording Checklist
*Full detail in the separate App-Store Compliance & Wording Guide; quick checklist below.*
- [ ] No effect/treatment/cure language anywhere user- or reviewer-facing.
- [ ] Disclaimer present (entertainment/experimental; use own judgment; not medical advice).
- [ ] Rife sets shown as **historical/archival labels**, not a "use X for Y" treatment menu; "historical reference, not medical advice" note present.
- [ ] Headphone requirement clearly stated for binaural mode.
- [ ] Realistic expectation set for the "tune your own music" feature (local files only).
- [ ] Voice recordings stored on-device by default; any cloud sync clearly disclosed + opt-in.
- [ ] "Subliminal / reprogram your mind" type wording kept out of store-facing copy.
- [ ] World/cultural content authentically sourced, licensed, and accurately credited.
- [ ] Store listing + screenshots reviewed against the same standard as in-app copy.

---

## 7. Suggested Build Order
1. **Frequency Playground engine** (binaural + isochronic + presets save). This is the core everything reuses.
2. Brainwave-range presets + soundscape layering.
3. Local-file pitch-shift player.
4. Guided meditation + lullaby/practitioner modes, plus the soundscape & world-music content library (§2.11) the sessions draw on.
5. Sleep/drift-off mode + voice affirmation recorder (both reuse the mixer).
6. Archival "Rife" frequency bank (reuses engine; curated list + Rife's historical labels, framed as archive).
7. Spatial/immersive audio enhancement pass (incl. multi-source placement for meditation + the sacred-space soundscape).

---

## 8. Editions & Pricing (decided)

**One app, two tiers** — single codebase, one store listing (not two separate apps).
- **Standard tier:** the curated experience — presets, guided sessions, sleep, lullaby, practitioner banks — *without* the deep editing controls. For people who just want the finished tracks.
- **Full unlock tier:** an in-app upgrade that opens the entire controllable surface — the Frequency Playground, the music mixer + EQ, custom binaural/isochronic tuning, the experimental tone bank, and saving custom presets.
- A Standard user can upgrade **in place** to unlock everything: no reinstall, no re-buying the base.

---

## 9. Open Decisions
- Flutter vs. React Native?
- Price points for the two tiers, and whether **Standard is paid-upfront or free** (with the full unlock as the paywall). Free base widens the top of the funnel; paid base earns on every download but gets far fewer downloads — worth weighing once the value is sized.
- Build the meditation/lullaby content library yourself, commission it, or generate it?
- App name + brand direction?
- MVP scope: ship Playground + presets first, or wait for a fuller feature set?
