# Sounds Good — Chakra Tones: Module Spec & Build Package

> Hand this to Claude Code alongside `CLAUDE.md`, `sounds-good-architecture-and-handoff.md`, and `sounds-good-solfeggio-module.md`. It defines a chakra-frequency section: a tap-and-play set of tones, one per chakra. It reuses the existing tone engine (spec §4) — no new DSP.
>
> **Cardinal rule (same as the whole app):** **no claims.** We don't say a tone balances, unblocks, heals, or affects any chakra, organ, or condition. We present the chakra names and their traditional themes as **the yogic tradition's own associations**, clearly attributed, and offer the tones as an experience. Same archival framing as the Solfeggio and Rife sections.

---

## 1. What it is / how it fits

A section with seven chakra cards (root → crown). Tap a chakra and its tone plays as a clean, sustained sine. Each card shows the chakra name, its tone in Hz, its traditional color, and a short theme word. Optional soundscape bed, timer, and (Full unlock) a sequence/"journey" and binaural overlay.

- **Engine:** reuse the tone generator (spec §4). Each chakra tone is a fixed-frequency sine with smooth fade-in/out.
- **Tier:** the tap-and-play set is **Standard**; deeper controls (sequence builder, binaural overlay, custom tuning) are **Full unlock** (spec §8).
- **Shared with Solfeggio:** these seven frequencies are seven of the nine Solfeggio tones, so this module and the Solfeggio module share the same playback component and even the same tone data for 396/417/528/639/741/852/963. Build one tone-player component and feed it either dataset. The only differences here are the chakra framing (names, colors, body order) and copy.

---

## 2. The chakra → tone mapping (build the set from this table)

The mapping is the Solfeggio-based convention the product owner specified. **Card label** = the app's own voice (claim-free theme word). **Tradition note** = attributed context on an info tap. **Color** is the traditional chakra color (decorative accent only — not a claimed mapping).

| Chakra (Sanskrit) | Hz  | Color  | Card label (app voice) | Tradition note (attributed, info-tap) |
|-------------------|-----|--------|------------------------|----------------------------------------|
| Root (Muladhara)        | 396 | Red    | Grounding   | In the yogic tradition, the root chakra is associated with stability and a sense of security; located at the base of the spine; traditional color red. |
| Sacral (Svadhisthana)   | 417 | Orange | Creativity  | Traditionally associated with creativity and emotional flow; located below the navel; color orange. |
| Solar Plexus (Manipura) | 528 | Yellow | Confidence  | Traditionally associated with personal power and confidence; located in the upper abdomen; color yellow. |
| Heart (Anahata)         | 639 | Green  | Compassion  | Traditionally associated with love, compassion, and connection; located at the center of the chest; color green. |
| Throat (Vishuddha)      | 741 | Blue   | Expression  | Traditionally associated with communication and self-expression; located at the throat; color blue. |
| Third Eye (Ajna)        | 852 | Indigo | Insight     | Traditionally associated with intuition and insight; located between the brows; color indigo. |
| Crown (Sahasrara)       | 963 | Violet | Awareness   | Traditionally associated with awareness and spiritual connection; located at the top of the head; color violet/white. |

**Wording that must NOT appear anywhere user- or reviewer-facing:** "balances/unblocks/aligns/heals/activates your chakra(s)," "opens blocked chakras," any claim that a tone affects an organ, gland, the nervous/digestive/endocrine system, or any physical/mental condition; "treats," "cures," "relieves," disease/condition names, "clinically proven," "evidence-based." Keep the card to the theme word; keep tradition notes to symbolic/emotional/spiritual descriptions, attributed.

---

## 3. Brief, accurate framing (for in-app "About" text)

The chakra system comes from ancient Indian yogic and tantric traditions — seven primary energy centers from the base of the spine to the crown, each with a Sanskrit name, color, and symbolic theme. **Assigning these specific Hz values to the chakras is a modern convention** (here, built on the Solfeggio set); it is not part of the ancient tradition, and other frequency systems exist. Present it honestly. Suggested line: *"The chakra system is an ancient tradition; pairing it with these specific frequencies is a modern practice. We offer the tones to explore — nothing more is claimed."*

---

## 4. Compliance framing (read before writing any copy)

Same discipline as Solfeggio/Rife, with chakra-specific care:
- **App voice = claim-free.** Describe each card by chakra name, Hz, color, and a neutral theme word. Never state an effect on a chakra, body part, or condition.
- **Associations = attributed to the tradition** ("in the yogic tradition, associated with…"), never "this tone balances/opens your … chakra."
- **No body/medical mapping.** Do not connect tones to organs, glands, or ailments, even via the tradition — that's the line that turns spiritual framing into a health claim.
- **No "unblock/balance/activate" action language** and no "use X for Y" directory.
- **Disclaimer** in the section and on first use:
  > *These tones, chakra names, and associations are offered for entertainment and personal exploration. They come from traditional practice and are **not** claims that any tone produces a physical, psychological, or medical effect, or affects any "energy center," organ, or condition. This is not medical advice. Keep the volume comfortable; if you have epilepsy or a seizure disorder, are pregnant, or have a pacemaker or implanted device, consult a professional before use.*
- **Store metadata:** the §2 "must not appear" words also stay out of the listing, screenshots, and ASO. The chakra names, colors, and theme words are fine.
- **No measurement implications** — the app measures nothing.

(See `sound-app-store-compliance-guide.md` and architecture spec §9.)

---

## 5. UX / UI spec

**Layout**
- A **vertical column of seven cards mirroring the body**: Root at the bottom, Crown at the top (this spatial order is meaningful in the tradition and reads naturally). Each card: chakra name, Sanskrit name (smaller), **Hz**, theme word, and a colored accent in its traditional color. An optional "ⓘ" reveals the attributed tradition note.
- Decorative only: the color accents and vertical order are aesthetic/traditional, not a claimed effect.

**Playback**
- Tap a card → its tone plays as a sustained sine with ~0.3 s fade-in; tapping another crossfades smoothly; tap again to stop. Never hard-cut.
- Controls: **volume**, **play/stop**, optional **auto-stop timer** (reuse Drift timer + taper), optional **soundscape bed** toggle (low volume under the tone).
- Single tones don't require headphones; include the comfortable-volume note.

**Full-unlock extras**
- **Binaural overlay** (two oscillators a few Hz apart centered on the chakra's frequency; reuse Playground binaural engine; headphones note applies).
- **Ascending journey / sequence:** play root → crown in order with set seconds-per-tone and crossfade, or build/save a custom order. Reuses the timeline/scheduler (spec §4). Frame neutrally as "a journey through the seven tones," not as doing anything to the user.

---

## 6. Data model

    ChakraTone (static, shipped):
      { chakra, sanskrit, hz, color, themeLabel, traditionNote, bodyOrder }   // from §2

    ChakraSequence (user-created, Full unlock; on-device):
      { id, name, toneHz[], secondsPerTone, crossfadeSec, bedRef?, createdAt }

    ChakraSettings:
      { lastChakra, volume, timerMinutes, bedEnabled }

All user-created data stays on-device.

---

## 7. Build notes for Claude Code

- **Reuse, don't rebuild:** this shares the tone-player component and seven of the frequencies with the Solfeggio module. Build the player once; this module is the chakra dataset + chakra-themed UI + copy on top.
- No new DSP — a tone is `sine @ hz` with fade envelopes (spec §4).
- Build the §2 table as a static data constant; render the vertical body-ordered column from it.
- Generate all strings from §2/§4 only. If a string names an effect, a body part being affected, or "balancing/unblocking," it's wrong — use the neutral theme word and attributed tradition note instead.
- Put the disclaimer (§4) in the section header/first-use; reference the app-wide disclaimer.
- Build-order placement: alongside the Solfeggio module and the Frequency Playground (spec §10, steps 2–3) — same engine, low implementation risk; the real work is correct, compliant copy and a clean color-coded column.
