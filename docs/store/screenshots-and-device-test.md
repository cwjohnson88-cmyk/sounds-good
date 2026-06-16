# Screenshots + Physical Device Test (Sounds Good)

Screenshots must come from the actual Android app (Play wants phone captures), so this
doc is both the **shot list** and the **on-device test checklist** to run on your phone.

## A. Capture setup
- Build & install the release/profile APK on your phone:
  `flutter build apk --release` → `flutter install` (or `flutter run --release`).
- Put the app in the language you're shooting (capture one full EN set + one ES set).
- Use a real device with headphones plugged in for the 3D/spatial shots.
- Capture at the phone's native resolution (Play accepts 1080×1920+ portrait).
- Optional polish: drop the raw shots into a device frame + add a one-line caption per
  shot (the captions below double as marketing text). Tools: any mockup/framing site.

## B. Shot list (8 — order = store carousel)
1. **My Music** with a couple of tracks + the transport showing — caption: "Your music, your way."
2. **Mix · tune & effects** expanded (tuning 432/EQ/space/tone bed) — "A full mix studio in your pocket."
3. **Meditation Composer** 3D stage with a few placed dots — "Place sound in 3D around you."
4. **Frequency Playground** with the readouts + a preset selected — "Tones, bands & binaural beats."
5. **Chakra (or Solfeggio)** list with one playing — "Solfeggio & chakra tones."
6. **Sleep** with a soundscape + timer chip — "Drift off with a gentle timer."
7. **Voice** mid-record or with a saved take — "Record in your own voice."
8. **How to use / Why Sounds Good** card — "No subscription. Offline. Yours."

Feature graphic (1024×500, required): lotus wordmark on the dark brand background
(reuse branding/wordmark_stacked_dark or the horizontal dark wordmark) + tagline
"Customize your vibe."

## C. On-device functional test checklist (#3)
Icon & identity
- [ ] Launcher icon shows the purple lotus (adaptive: circle + squircle look right)
- [ ] App name reads "Sounds Good" under the icon
- [ ] Splash screen shows the dark wordmark, then the app

Audio (use headphones)
- [ ] Playground: play/stop; binaural beat audible L/R; presets load
- [ ] My Music: import a track, play, seek, next/prev, playlist play
- [ ] Solfeggio/Chakra: tap plays; (unlocked) layering several works; single source across pages
- [ ] Switching pages or starting new audio stops the previous (no cross-page layering)
- [ ] Sleep: soundscape + bed + timer fade-out
- [ ] Voice: mic permission prompt; record (free caps at 2:00); play mix
- [ ] Composer: add layers, 3D drag, play; export
- [ ] No pops/clicks on Bluetooth + wired

Entitlement
- [ ] Free tier shows locks where expected; upgrade sheet opens
- [ ] (Dev) About → toggle unlock → locks open live
- [ ] REMOVE the dev unlock toggle before public submission

Localization
- [ ] Switch EN/ES — everything translates, instantly; chips highlight correctly

Export / files
- [ ] MP3 export saves to a real location; Share works; file plays elsewhere

Stability
- [ ] No crash on cold start, backgrounding, or rotation
- [ ] Check the crash log if anything dies: app support dir / sounds_good_crash.log
