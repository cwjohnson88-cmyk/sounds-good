# Sounds Good — Solfeggio Tones: Module Spec & Build Package

> Hand this to Claude Code alongside `CLAUDE.md` and `sounds-good-architecture-and-handoff.md`. It defines a new module: a tap-and-play grid of Solfeggio frequencies. It reuses the existing tone engine (spec §4) — no new DSP required.
>
> **Cardinal rule (same as the whole app):** we make **no claims** that any tone does anything. We offer the *experience* and present the traditional names/themes as **the Solfeggio tradition's own labels**, clearly attributed, never as effects the app promises. This is the same "historical archive" framing used for the Rife set (spec §5.10).

---

## 1. What it is / how it fits

A section where the user taps a Solfeggio frequency and it plays as a clean, sustained tone. Each tone shows its number, its classical solfège name, and a short **theme word** drawn from the tradition. Optional: layer a soundscape bed under it, set a timer, or play a short **sequence** of tones.

- **Engine:** reuse the oscillator/tone generator from the Frequency Playground (spec §4). A Solfeggio tone is just a fixed-frequency sine with smooth fade-in/out (no clicks).
- **Tier:** the tap-and-play grid belongs in the **Standard** tier (a curated, finished experience). Deeper controls (custom carrier, binaural overlay, building/saving sequences) sit behind the **Full unlock** (spec §8).
- **Relationship to tuning:** Solfeggio tones are absolute pitches, distinct from the 432/440/444 *tuning* feature in Tune Your Own Music (§5.4). Note for the team: 528 Hz lines up with a C in an A=444 tuning, which is why the two topics often appear together.

---

## 2. The tones (build the grid from this table)

Nine tones. The **Card label** is what shows on the button (the app's own voice — safe, claim-free). The **Tradition note** is attributed context shown on an info tap/expand, phrased as the tradition's view, never the app's promise. The **classical name** applies to the original six; 174/285/963 were added later.

| Hz  | Solfège | Card label (app voice) | Tradition note (attributed, info-tap) | Tradition's energy-center label |
|-----|---------|------------------------|----------------------------------------|----------------------------------|
| 174 | —       | Foundation             | The lowest tone; in the Solfeggio tradition associated with grounding and a sense of security. | — |
| 285 | —       | Renewal                | In the tradition, associated with restoration and renewal. | — |
| 396 | Ut      | Release                | In the tradition, associated with releasing fear and guilt. | Root |
| 417 | Re      | Change                 | In the tradition, associated with change and new beginnings. | Sacral |
| 528 | Mi      | Transformation         | The best-known tone; traditionally nicknamed the "Miracle" or "Love" tone, associated with transformation and harmony. | Solar plexus |
| 639 | Fa      | Connection             | In the tradition, associated with relationships and connection. | Heart |
| 741 | Sol     | Expression             | In the tradition, associated with self-expression and finding solutions. | Throat |
| 852 | La      | Intuition              | In the tradition, associated with intuition and inner clarity. | Third eye |
| 963 | —       | Awareness              | The highest tone; in the tradition associated with awareness and spiritual connection. | Crown |

**Wording that must NOT appear anywhere user- or reviewer-facing** (these are the popular labels for these exact tones, and they are claims): "repairs/heals DNA," "miracle/love frequency that heals," "natural anesthetic," "relieves pain," "heals wounds/tissue," "removes toxins," "clears infections," "boosts immunity," "cures," "treats," any disease/condition name, "clinically proven," "evidence-based." Keep card labels to the single theme word; keep tradition notes attributed and emotional/spiritual, not medical.

---

## 3. Brief, accurate history (for in-app "About" text — keep it honest)

The solfège syllables (Ut, Re, Mi, Fa, Sol, La) come from an 11th-century teaching method by the monk Guido of Arezzo, based on a Latin hymn whose lines each began on a rising scale step. The specific *Solfeggio frequency numbers* used today, however, are modern: they were proposed in the 1970s by Joseph Puleo via a numerological reading of the biblical Book of Numbers, popularized in the 1999 book *Healing Codes for the Biological Apocalypse*, and later extended from six tones to nine. Present this as interesting heritage, not as proof of any property. Suggested in-app line: *"The solfège names are centuries old; the specific frequencies are a modern set popularized in the late 20th century. We offer them as tones to explore."*

---

## 4. Compliance framing (read before writing any copy)

This module touches the same line as the Rife set, so handle it the same way:
- **App voice = claim-free.** The app describes tones by number, classical name, and a neutral theme word. It never states an effect.
- **Associations = attributed to the tradition.** Always frame as "in the Solfeggio tradition, associated with…" or "traditionally called…," never "this tone does…" or "use this to…."
- **No action verbs / no directory.** Don't build a "use X for Y" menu; it's an explorable set of tones with traditional names.
- **Disclaimer** present in the section and on first use:
  > *These tones and their traditional names are offered for entertainment and personal exploration. The names and associations come from the Solfeggio tradition and are **not** claims that any tone produces a physical, psychological, or medical effect. This is not medical advice. Keep the volume comfortable; if you have epilepsy or a seizure disorder, are pregnant, or have a pacemaker or implanted device, consult a professional before use.*
- **Store metadata:** the words in §2's "must not appear" list also must not appear in the listing, screenshots, or ASO keywords. The neutral theme words are fine.
- **No measurement implications** — the app does not measure anything physiological; never imply it does.

(See `sound-app-store-compliance-guide.md` §3 word lists and §5 "Tuning / Solfeggio," and the architecture spec §9.)

---

## 5. UX / UI spec

**Grid screen**
- A grid of nine tappable cards, ordered low→high (174 → 963). Each card shows: **Hz** (large), **solfège name** if any, and the **theme word**. Optional small "ⓘ" reveals the attributed tradition note.
- Visual language matches the app's dark instrument aesthetic; consider a subtle color per card (a calm gradient from low/warm to high/cool) — decorative only, not a claimed mapping.

**Playback**
- Tap a card → that tone plays as a sustained sine with a smooth ~0.3 s fade-in; tap again (or tap another) → smooth fade-out/crossfade. Never hard-cut (avoids clicks).
- Controls: **volume**, **play/stop**, optional **sleep/auto-stop timer** (reuse the Drift timer + taper), and an optional **soundscape bed** toggle (reuse the soundscape library, low volume under the tone).
- Headphones not required for a single tone, but include the standard comfortable-volume note.

**Full-unlock extras (gate behind the paid unlock)**
- Adjust the tone's character (pure sine vs. soft/warm), add a gentle **binaural overlay** (two oscillators a few Hz apart centered on the chosen frequency — reuse the Playground binaural engine; headphones note applies).
- **Sequence builder:** pick several tones into an ordered list (e.g., 396 → 528 → 741), set seconds-per-tone and crossfade, save/name it. Reuses the timeline/scheduler concepts (spec §4).

---

## 6. Data model

    SolfeggioTone (static, shipped with the app):
      { hz, solfege, themeLabel, traditionNote, centerLabel }   // from the §2 table

    SolfeggioSequence (user-created, Full unlock; on-device):
      { id, name, toneHz[], secondsPerTone, crossfadeSec, bedRef?, createdAt }

    SolfeggioSettings:
      { lastTone, volume, timerMinutes, bedEnabled }

All user-created data stays on-device (consistent with the app's privacy stance).

---

## 7. Build notes for Claude Code

- This is a thin UI module over the existing tone engine — **do not** write new DSP. Use the oscillator + gain + fade primitives from spec §4. A tone is `sine @ hz` with fade envelopes.
- Build the static tone table in §2 as a data constant; render the grid from it.
- Generate all user-facing strings from §2/§4 — never autocomplete the labels into their popular "healing" forms. If a string would name an effect or a body part being fixed, it's wrong; use the neutral theme word instead.
- Put the disclaimer (§4) in the section header/first-use and reference the app-wide disclaimer.
- Suggested placement in the build order: alongside or just after the Frequency Playground (spec §10, steps 2–3), since it reuses the same engine and is low-risk to implement (the only real work is correct, compliant copy + a clean grid).
