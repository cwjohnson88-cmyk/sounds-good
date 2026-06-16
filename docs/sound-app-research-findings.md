# Sound / Frequency App — Research Findings (v1)

> Companion to the Project Brief. Covers the seven research areas requested. For each topic: **the history/claims**, **what the evidence actually shows**, and **how to apply it in the app** (which selections to feature + how to frame them so we stay in the entertainment lane).
>
> **Reading principle:** "claimed" ≠ "evidenced." A lot of this space is rich in folklore and thin on proof. That's fine for an experimentation app — folklore and curiosity are part of the appeal — but it's exactly why our copy describes sounds by *what they are* (pitch, character, history) rather than *what they do*.

---

## 1. Royal Rife Frequencies

**History / claims.** Royal Raymond Rife (b. 1888) was an inventor who built optical microscopes and frequency-generating devices, building on Albert Abrams' earlier "radionics" idea that every disease has its own electromagnetic frequency. Rife and supporters claimed that broadcasting a microbe's "resonant frequency" back at it would destroy it ("mortal oscillatory rate"), and that this could treat cancer and other diseases. Later devices (the AZ-58 "beam ray," and the Crane/Marsh contact-electrode generators) produced low-energy radio-wave-range signals. Published "Rife frequency" lists circulate widely today (e.g. in the Spooky2 community).

**What the evidence shows.** There is **no reliable scientific evidence** that Rife machines treat or cure any disease. Cancer Research UK, the American Cancer Society, Healthline, and PolitiFact all reach the same conclusion, and the devices are **not approved by the FDA or any health regulator**. The American Cancer Society's 1994 assessment noted that radio waves lack the energy to destroy bacteria the way sound can shatter glass. Several promoters marketing Rife devices as cures have been **convicted of health fraud**. Reliable biographical detail on Rife himself is sparse, and many of the heroic claims (suppressed genius, miracle cures) trace to a single 1950s account by his business partner.

**App application.**
- Include the documented Rife frequencies **with the original purposes/conditions he associated with each**, presented as **his historical record / archive** — generated as plain tones via the Playground engine for users to explore on their own.
- **No efficacy claims of any kind** — whether they do anything is left to the user.
- **Shippability note:** the part app review scrutinizes is a frequency placed *next to a disease name as a "use X for Y" menu* (reads as an implied treatment claim even with a disclaimer). Frame it as **Rife's own historical labels / an archive**, with a "historical reference, not medical advice" note — not a what-to-use-for-what directory. Same content, safer presentation.

---

## 2. The Monroe Institute — Gateway & Hemi-Sync

**History / mechanism.** Robert Monroe, a radio executive, popularized the term "out-of-body experience" with his 1971 book *Journeys Out of the Body*. He patented (from 1975) audio techniques he called **Hemi-Sync** (hemispheric synchronization), built on binaural beats — a phenomenon first described by Heinrich Wilhelm Dove in **1839**: play two slightly different tones, one per ear, and the brain perceives a third "beat" equal to the difference. Monroe's classic example: **170 Hz in one ear + 174 Hz in the other → a 4 Hz (theta) beat.** Hemi-Sync also uses monaural beats and layered background sound, not binaural alone.

**The Gateway Process.** A structured, graded program of audio exercises organized into "Focus Levels":
- **Focus 10 — "Mind Awake, Body Asleep"**: alpha-range beats + soothing background; body relaxes while the mind stays alert.
- **Focus 12 — "Expanded Awareness"**: introduces theta-range beats for deeper introspection.
- **Higher levels (e.g. Focus 21, "The Bridge")**: framed as edges of ordinary perception.

A 1983 **CIA document, "Analysis and Assessment of Gateway Process,"** examined the technique — often cited as validation, but it's an internal assessment, not peer-reviewed proof of OBEs.

**On the experiences themselves.** Out-of-body and astral-travel experiences are **widely and consistently reported** across cultures and individuals — many people describe them in strikingly similar terms, and practitioners report reaching them reliably. What's scientifically *unsettled* is the **interpretation** (literal travel vs. a vividly real brain-generated state), not whether people have the experiences. For the app, that distinction is freeing: we **describe** the experiences and the technique and let users explore, without the app having to adjudicate the metaphysics or promise a result. The Monroe organization's own materials likewise note an OBE can't be guaranteed for any given person.

**App application.**
- Model our **guided-journey progression** on the Focus-level idea: a graded series (relax → deeper meditative → exploratory) rather than one-off tracks.
- Build "Mind Awake, Body Asleep"-style sessions (alpha bed + soft ambience) as a flagship guided experience.
- The cultural lineage (Monroe, Gateway, the CIA-document story) is a genuine **marketing hook** — we can reference the history and let users "explore the kinds of states people describe" without us asserting they'll have an OBE.

---

## 3. Church Bells, Organs & "Healing Frequencies"

**The acoustic reality (solid).**
- **Tuning:** the modern A=440 Hz standard was proposed 1939, adopted as ISO 16 (1955, reaffirmed 1975). Many historic organs are *not* at 440 and use varied temperaments — pitch was far from universal historically.
- **Low frequencies:** big organ pipes (16-foot and 32-foot ranks) produce tones around **16 Hz and below** — into the **infrasound** range. These are felt more than heard. Organists also fake very low notes with a "resultant"/beat-bass trick (two higher pipes producing a perceived lower tone).
- **Bells:** a bell isn't one pitch — it's a complex stack of partials (hum, strike note, tierce, quint, nominal). The perceived "strike note" can be a *residue pitch* the ear infers from the partials. This rich, slightly inharmonic spectrum is what makes bells emotionally resonant.

**The genuine kernel — infrasound & emotion.** There is legitimate research that **infrasound (~17–19 Hz), even when inaudible, can produce unease, awe, chills, or a sense of presence.** This is the real reason large stone spaces with big organs *feel* powerful — and it's a defensible, interesting design lever.

**The folklore (flag as folklore).** Claims that cathedrals were secret "healing centers," that "organs heal organs," that stained-glass patterns encode healing frequencies, or that healing bells were destroyed to suppress the technology — these are **not historically supported**. They cluster with the 432-Hz tuning conspiracy. Treat as cultural color, never as fact.

**App application.**
- Build an **"immersive sacred space" soundscape**: low-frequency drones/sub-bass beds + bell-like tones with rich partials + long reverb, rendered with spatial audio (§4) for the cathedral feeling.
- **Reproduction limit:** true sub-20 Hz infrasound won't reproduce on phone speakers or most earbuds — design within the headphone-reproducible range and treat "infrasound feel" as an aesthetic, not a literal sub-bass requirement. Note that some listeners find infrasound-like content uncomfortable; keep it optional.
- Market as **atmosphere and immersion**, not healing.

---

## 4. Spatial / Immersive Audio (the "feel like you're inside it" goal)

**The toolbox.**
- **Object-based audio** (Dolby Atmos): each sound is an "object" with a 3D position; the renderer places it. Great authoring model.
- **Binaural / HRTF**: Head-Related Transfer Functions model how your head/ears color sound from each direction (interaural time + level differences + spectral cues). This is what creates 3D over **ordinary headphones** — our baseline.
- **Ambisonics**: encodes a full spherical sound field; decodes to binaural and rotates correctly with head movement.
- **Head tracking** (e.g. AirPods): keeps the sound field anchored as the user turns — center stays center. Optional but powerful for immersion.
- **Speakers**: spatialization is possible via cross-talk cancellation, but headphones are the reliable path.

**Designing for the two target states.**
- **Relaxing / meditative:** slow-moving or gently *orbiting* sources, enveloping ambience, sounds drifting around and behind; place the guide voice slightly **above/in front**; keep movement smooth. (This is exactly the brief's §2.8 idea: music anchored, voice moving.)
- **Focused / creative / drive:** more **stable, frontally-anchored**, rhythmic placement; minimal disorienting movement. Keep low frequencies **coherent and centered** — swirling sub-bass is disorienting and tiring.

**Implementation pointers (for the Claude Code phase).**
- iOS: **Apple PHASE** / `AVAudioEnvironmentNode` for HRTF spatialization + head tracking.
- Android: **Oboe/AAudio** + a spatializer; Google **Resonance Audio** (legacy but usable) or **Steam Audio**.
- Or a cross-platform engine. Start with **HRTF binaural rendering** (works on any headphones); layer Atmos/PHASE/head-tracking where supported.
- Architect the meditation engine so **voice and music are separate positioned objects**, not a pre-baked stereo mix.

---

## 5. Tuning Frequencies — 432, 440, 444 & Solfeggio

**History.** A=440 Hz is the modern standard (ISO 16). The **432 Hz** movement claims it's more "natural"/"ancient" (Verdi, Egyptian/Greek instruments). Historically shaky: **Hz wasn't measurable until the 19th century**, so "ancient instruments tuned to 432" is anachronistic. The **Solfeggio set** (396, 417, 528, 639, 741, 852 Hz) is often called ancient Gregorian — but the modern version was **popularized in the 1970s** (Joseph Puleo), not handed down from chant. The "Imagine is in 528 Hz" claim confuses *key* with *tuning* and is false.

**What the evidence shows.**
- **432 vs 440:** a small Italian **double-blind crossover pilot** found 432 lowered heart rate vs 440; a 2020 **University of Florence** study (n=60) found lower anxiety (STAI) at 432. These are **pilot-level** — suggestive, not conclusive. Audibly, 432 is just **~31.77 cents lower** than 440, which many describe as "warmer/softer."
- **Solfeggio / 528 ("love frequency," "DNA repair"):** a 2018 Japan study suggested reduced stress markers; broader "DNA repair" claims are **unsupported**. The 3-6-9 numerology is appealing but not science.
- **Consensus:** sound genuinely affects mood and physiology, but the *specific* magic-number claims are mostly **subjective/placebo + symbolic meaning**, not established mechanism.

**App application — this is the engine behind "tune your own music."**
- Offer user-selectable reference tunings: **440 (standard), 432, 444 (puts C≈528), and Solfeggio reference tones.**
- Describe by **sound character and history** ("warmer, slightly lower") — never by health effect.
- Provide exact **pitch-shift math** (e.g. 440→432 = down 31.77 cents) and let users **A/B compare** in real time.
- **Precision is a selling point:** most "432 Hz" tracks online are inaccurately retuned or compressed — exact, controllable tuning is a real differentiator.

---

## 6. Guided Meditation Modalities

**The landscape**, grouped by mode:
- **Passive / observant:** Mindfulness (breath awareness), **Body Scan**, **Yoga Nidra** ("yogic sleep," guided, deeply restful).
- **Focused / contemplative:** **Loving-Kindness / Metta**, **Visualization / Guided Imagery**, **Mantra / Transcendental**, **Positive Affirmations**, **Breathwork / Pranayama**.
- **Spiritual / transcendent & other:** Sound Bath, Walking/Movement, Qigong, Vipassana.

**Where the evidence is strongest (feature these):**
- **Mindfulness** — well-studied for stress and attention.
- **Yoga Nidra** — research support for **insomnia, sleep quality, stress, and anxiety**; pairs naturally with a body-scan opening.
- **Loving-Kindness** — supported for compassion and positive affect.
These are the safe-to-headline modalities (described as practices, still not as cures).

**App application.**
- Map modalities to backing **frequency bands**: Yoga Nidra / sleep → **theta/delta**; mindfulness / calm → **alpha**; energizing focus → **beta**.
- Standard session arc: **intro → induction (body scan) → core practice → return.** Offer length tiers (5 / 15 / 30+ min).
- **Yoga Nidra is the natural anchor for the Sleep module** (brief §2.9), and **Affirmations** is the natural pairing for the Voice Recorder (brief §2.10).

---

## 7. Binaural Beat Pairings — Left, Right & the "Center" Beat

**Mechanics (the core of the Playground).**
- **Beat frequency = | Left − Right |.** That difference is the "center" beat the brain perceives, and the target of entrainment (the Frequency Following Response).
- **Carrier** = the base pitch both tones sit near (e.g. ~200–500 Hz). Research suggests the carrier has **limited effect** on entrainment strength; the *beat* is what matters most.
- Examples: **200 L / 210 R = 10 Hz (alpha)**; **170 / 174 = 4 Hz (theta)** (the Monroe example).

**Band → state map (industry-standard, evidence-mixed):**

| Band | Range | Commonly associated state |
|------|-------|---------------------------|
| Delta | 0.5–4 Hz | Deep sleep |
| Theta | 4–8 Hz | Deep meditation, creativity |
| Alpha | 8–13/14 Hz | Relaxation, calm focus |
| Beta | 13/14–30 Hz | Focus, alertness |
| Gamma | 30–40+ Hz | Peak attention/performance |

**What the evidence shows.** Some studies show **real, measurable EEG changes** and benefits (e.g. delta beats for sleep, theta for pre-procedure anxiety, beta/gamma for sustained attention), but **effect sizes are modest and results are mixed / not consistently replicated.** "Personalized" binaural beats (matching the beat to the individual) is an active research direction. Honest framing: *associated with*, not *guaranteed to produce*.

**Practical rules.**
- **Binaural requires stereo headphones** (each ear needs its own tone). **Isochronic / monaural** tones pulse audibly and **work on speakers** — offer both modes.
- **Safety notices:** caution for people with **epilepsy/seizure history**; for sleep use, moderate volume + a **sleep timer**.

**App application — Playground UX.**
- Two ways in: **(a)** set Left + Right directly and *display the resulting beat + its band*; **(b)** set the beat + carrier and let the app compute L/R.
- Always show the **"center" beat** and which band it falls in — this is the educational payoff the user wanted.
- Curate presets by **band × use-case** (sleep/delta, meditation/theta, relax/alpha, focus/beta, peak/gamma).
- Include an **isochronic toggle** for speaker users, plus the headphone + epilepsy notices.

---

## Evidence at a Glance

| Topic | Evidence status | Use it as… |
|-------|-----------------|------------|
| Binaural beats / brain bands | Real but **mixed/modest** effects | Core feature, framed as "associated with" |
| Mindfulness / Yoga Nidra / Loving-Kindness | **Reasonable support** | Headline guided content |
| 432 vs 440 tuning | **Pilot-level**, suggestive | Sound-character + tuning option |
| Solfeggio / 528 | **Largely unsupported** + numerology | Optional tones, framed by history/character |
| Infrasound & emotion | **Some legitimate research** | Immersive soundscape design lever |
| Rife frequencies | **No reliable evidence**; fraud history | Neutral "experimental" tone bank only |
| Monroe / Gateway / Hemi-Sync | **Subjective/anecdotal** | Product-structure model + marketing lineage |
| Spatial / HRTF audio | **Established tech** (not a health claim) | The immersion layer |

---

## How This Maps to the Brief's Modules
- **2.1 Playground** ← §7 (L/R/center beat, carrier, isochronic) + §5 (tuning tones)
- **2.2 Brainwave presets** ← §7 band map
- **2.3 Guided meditation** ← §6 modalities + §2 Focus-level structure
- **2.4 Tune-your-own-music** ← §5 (432/440/444/solfeggio, cents math, A/B)
- **2.7 Experimental tone bank** ← §1 (Rife sets, neutral framing)
- **2.8 Spatial audio** ← §4 (HRTF baseline; relax = orbiting, focus = anchored) + §3 (sacred-space soundscape)
- **2.9 Sleep** ← §6 Yoga Nidra + §7 delta + timer/volume safety
- **2.10 Voice affirmations** ← §6 affirmation/visualization modality

---

## Caveats on the Sources
Much of the online material in this space is from vendors and advocates and **overstates the evidence** (e.g. presenting pilot studies as proof, or folklore as history). The strongest sources here are the medical bodies (Cancer Research UK, ACS), fact-checkers (PolitiFact), peer-reviewed entrainment studies, and standards/acoustics references. Where claims came only from commercial or advocacy pages, they're flagged above as claims, not findings.

## Still Open (separate task)
- **App-store wording & health-claim policy review** (Apple + Google) — carried over from the brief's research backlog; worth doing before the store listing is written.
