"""
Sounds Good — 60-day social media campaign builder.

Mirrors the Practical Path "social_ready" workflow: writes self-contained
per-day folders so you just open the lowest day-NN you haven't done and post.

  social_ready/day-NN/
     _TODAY.txt          what to post where, today
     video/  *.txt       vertical-video SCRIPT + ready-to-paste CAPTION (9:16 → TikTok/IG Reels/YT Shorts/FB Reels)
     x/      *.txt        ready-to-paste X (Twitter) posts
     pinterest/ *.png+*.txt  a branded pin image + its title/description

  social_ready/POSTING_PLAN.csv   master schedule
  social_ready/README.txt         how to use

Cadence (matches Practical Path): 2 videos, 3 X posts, 4 pins per day.
Content pools below ROTATE across the 60 days so each piece is reused a few
times, spaced well apart. Edit the pools and re-run to refresh.

Run:  python marketing/generate_social_calendar.py
"""
from __future__ import annotations
import csv, sys, shutil, textwrap
from datetime import date, timedelta
from pathlib import Path

try:
    from PIL import Image, ImageDraw, ImageFont
    HAVE_PIL = True
except Exception:
    HAVE_PIL = False

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "social_ready"
LOTUS = ROOT / "app" / "assets" / "branding" / "app_glyph.png"
VIDEO_ASSETS = ROOT / "marketing" / "video_assets"  # narrated MP4s (generate_videos.py)
VIDEO_ASSETS_MOTION = ROOT / "marketing" / "video_assets_motion"  # animated MP4s (generate_videos_motion.py)

# --- campaign config -------------------------------------------------------
DAYS = 60
START_DATE = date.today() + timedelta(days=1)  # tomorrow
VIDEOS_PER_DAY = 2
X_PER_DAY = 3
PINS_PER_DAY = 4
IG_PER_DAY = 1  # square 1:1 image for the Instagram feed
URL = "https://practicalpathpdfs.com/apps/sounds-good/"
URL_CLEAN = "practicalpathpdfs.com/apps/sounds-good"  # inline-in-caption form (matches Practical Path)
VIDEO_PLATFORMS = "TikTok, Instagram Reels, YouTube Shorts, Facebook Reels"

# Brand
BG_TOP = (11, 13, 24)      # #0B0D18
BG_BOT = (40, 26, 78)      # deep purple
PURPLE = (157, 123, 255)   # #9D7BFF
WHITE = (240, 240, 245)
MUTE = (180, 175, 200)

# Hashtag sets rotated through posts to keep them fresh.
HASHTAGS = [
    "#meditationapp #binauralbeats #soundscapes #focusmusic #customizeyourvibe",
    "#sleepsounds #whitenoise #ambient #relax #meditation",
    "#432hz #binauralbeats #studymusic #focus #soundscape",
    "#meditation #mindfulness #spatialaudio #8daudio #ambientmusic",
    "#sleep #rainsounds #asmr #calm #soundscapes",
    "#meditationmusic #soundbath #chakra #solfeggio #vibes",
    "#indieapp #androidapp #meditationapp #nosubscription #customizeyourvibe",
    "#focusmusic #deepwork #studywithme #binauralbeats #productivity",
]

# ---------------------------------------------------------------------------
# VIDEO POOL — each is a vertical (9:16) clip. We can't generate the .mp4 yet,
# so each file gives a tight SHOT SCRIPT to film/screen-record + the CAPTION to
# paste. Most are screen-recordings of the app with on-screen text + the sound.
# ---------------------------------------------------------------------------
VIDEOS = [
    dict(slug="contrarian-stop-renting-calm",
         hook="Stop paying $70 a year to relax.",
         shots="Screen-record opening the app (lotus splash) → Frequency Playground → tap a preset → show it playing. Cut fast.",
         ostext="'Calm = $70/yr. Headspace = $70/yr. Sounds Good = pay once.'",
         caption="Every meditation app wants a subscription. We don't. Pay once, it's yours forever. Customize your vibe."),
    dict(slug="demo-playground-binaural",
         hook="Make your own binaural beat in 5 seconds.",
         shots="Screen-record the Frequency Playground: drag carrier + beat sliders, show L / center-beat / R readout updating, hit Play (headphones).",
         ostext="'Carrier 200Hz · Beat 10Hz · Alpha range'",
         caption="A full binaural-beat lab in your pocket — carrier, beat rate and per-channel volume, all yours to tune. Headphones on."),
    dict(slug="demo-composer-3d",
         hook="Drag sounds around your head.",
         shots="Screen-record the Meditation Composer 3D stage: drag a sound from front to behind, show the head in center. Headphones note.",
         ostext="'Real 3D spatial audio — put a sound anywhere'",
         caption="Build a meditation where the chant is in front of you and the rain is behind you. True 3D spatial audio. Headphones recommended."),
    dict(slug="usecase-bedtime-story",
         hook="Turn bedtime stories into an experience.",
         shots="Composer: add a soft drone + record your voice + drop a rain ambience; show layers on the timeline.",
         ostext="'Record your voice. Layer a soundscape. Press play.'",
         caption="Read your kids a story over a soundscape you built yourself — record your voice, layer rain or a warm drone, and play it back. Your sounds, your rules."),
    dict(slug="compare-subscription-math",
         hook="$70 a year forever… or $20 once.",
         shots="Simple text animation: stack of yearly charges vs one purchase. End on the lotus.",
         ostext="'5 years of Calm = $350. Sounds Good = $20, once.'",
         caption="Subscriptions add up. This doesn't. One-time unlock, no account, works offline."),
    dict(slug="demo-432-retune",
         hook="Retune any song to 432 Hz — without wrecking the tempo.",
         shots="My Music: load a track, tap 432 · warmer, A/B it. Note 'true time-stretch, tempo never changes'.",
         ostext="'432 · 440 · 444 — your call'",
         caption="Most '432 Hz' versions online are sloppily slowed down. This retunes properly — the tempo never moves. Tune your own music the right way."),
    dict(slug="demo-sleep-timer",
         hook="A sleep timer that fades out instead of cutting off.",
         shots="Sleep · Drift: pick a soundscape, set 30m timer, show 'fades out gently' note + countdown.",
         ostext="'Drifts to silence — never a hard stop'",
         caption="Set it, drift off, and it tapers down to silence on its own. Rain, ocean, waterfall, warm drone — your pick."),
    dict(slug="feature-tone-sets",
         hook="Every Solfeggio and Chakra tone, in one place.",
         shots="Show Solfeggio grid + Chakra colored cards; tap to layer a couple (headphones).",
         ostext="'396 → 963 Hz · tap to layer'",
         caption="The full Solfeggio and Chakra tone sets, exactly as the traditions list them — tap to play, tap to layer. Explore freely."),
    dict(slug="feature-voice-affirmations",
         hook="Record affirmations in your own voice.",
         shots="Voice page: tap record, show clean-up toggles + voice-tone presets, play back over a soundscape.",
         ostext="'Your voice. Cleaned up. On a soundscape. On-device.'",
         caption="Record your own affirmations, clean them up, and lay them over a soundscape — and nothing ever leaves your phone."),
    dict(slug="angle-offline-privacy",
         hook="No account. No internet. No data leaving your phone.",
         shots="Airplane mode on → open app → everything still works. Show the on-device privacy note in Voice.",
         ostext="'100% offline. Recordings stay yours.'",
         caption="Works fully offline, no sign-up, and your recordings and music never leave your device. That's the whole point."),
    dict(slug="montage-customize-vibe",
         hook="What's your vibe today?",
         shots="Fast montage: Playground → Sleep → Composer → Music player with album art → Chakra colors. Beat-cut to music.",
         ostext="'Focus. Sleep. Create. Drift.'",
         caption="Focus, sleep, create, or just drift. One app, infinite vibes. Customize your vibe."),
    dict(slug="demo-spatial-headphones",
         hook="Put on headphones for this one.",
         shots="Composer: orbit a sound clockwise around the head; show the top-down stage moving.",
         ostext="'Hear it move all the way around you'",
         caption="Real head-tracked-style spatial audio that orbits around you. Best with headphones. Try it and tell me where the sound is."),
    dict(slug="feature-music-player",
         hook="It's also a gorgeous music player.",
         shots="My Music: scan device, show Albums grid with art, open a song with the big now-playing cover.",
         ostext="'Your library — albums, artists, genres, art'",
         caption="Auto-reads your music with album art, sorts by album/artist/genre, builds playlists — then lets you retune and EQ it. Bring your own songs."),
    dict(slug="asmr-sleep-soundscapes",
         hook="Pick your rain.",
         shots="Sleep · Drift: tap through Rain, Ocean, Raging river, Waterfall — let each play 2-3s.",
         ostext="'Rain · Ocean · River · Waterfall · Drone'",
         caption="Five hand-built soundscapes, no loops you can hear, runs forever. Which one's your sleep?"),
    dict(slug="usecase-focus-session",
         hook="Build a focus session in 20 seconds.",
         shots="Playground: pick Beta · alert focus, add a soundscape bed, hit play; cut to a study desk.",
         ostext="'Beta beat + rain = deep work'",
         caption="Stack a focus beat under a rain bed and get to work. No playlist hunting, no ads, no subscription."),
    dict(slug="feature-mp3-export",
         hook="Made something you love? Save it.",
         shots="Show the 'Save mix to phone (MP3)' button exporting a sleep mix.",
         ostext="'Export anything to MP3'",
         caption="Build a mix you love and export it to MP3 — keep it, share it, fall asleep to it on any device."),
    dict(slug="pov-built-my-meditation",
         hook="POV: you stopped buying meditations and started making them.",
         shots="Composer build time-lapse: add tone, ambience, voice, position in 3D, press play, lean back.",
         ostext="'You're the producer now'",
         caption="Guided meditations, but yours. Pick the tones, place the sounds, add your voice. Then press play and relax into something you made."),
    dict(slug="feature-timeline-layers",
         hook="Layer 10+ tracks on one timeline.",
         shots="Composer timeline: add several layers, set fade in/out + per-track volume.",
         ostext="'Fade in. Fade out. Per-track volume.'",
         caption="A real multi-track timeline for sound — drums, chant, stream, your voice — with fades and volume per layer. Meditation or storybook, you decide."),
    dict(slug="nod-volume-to-11",
         hook="The volume goes to 11.",
         shots="Show the 1–11 volume slider; nudge it to 11 with a wink.",
         ostext="'These go to eleven 🎚️'",
         caption="Yes, the volume goes to 11 — with a safe limiter so it gets fuller, not harsher. You're welcome."),
    dict(slug="angle-no-signup",
         hook="Open the app. Make a sound. That's it.",
         shots="Cold open → straight into Playground making a tone. No login wall.",
         ostext="'No account. No email. No paywall to peek.'",
         caption="No sign-up, no email harvest, no 7-day-trial trap. Open it and play. Customize your vibe."),
    dict(slug="feature-tone-bed",
         hook="Slide a tone bed under your favorite song.",
         shots="My Music: enable tone bed, pick a band, show it layering under a playing track.",
         ostext="'Your music + a low binaural bed'",
         caption="Lay a low binaural tone bed under any song in your library and tune the whole thing to 432. Your music, your way."),
    dict(slug="bts-indie-dev",
         hook="An indie made this. No subscription overlord.",
         shots="Talking-head or text-over-app: 'one person, no VC, no ads, no data selling.'",
         ostext="'Made by Practical Path — pay once, own it'",
         caption="Built by one indie studio, not a subscription giant. Pay once, own it, use it offline forever."),
    dict(slug="list-things-subs-wont",
         hook="3 things your meditation subscription won't let you do.",
         shots="Text list over app clips: 1) tune your own music 2) build your own 3D meditation 3) export to MP3.",
         ostext="'1. Retune your music  2. Build in 3D  3. Export'",
         caption="Your subscription gives you their content. This gives you the studio. Tune your music, build in 3D, export to MP3."),
    dict(slug="feature-schumann",
         hook="The Earth hums at 7.83 Hz. Want to hear it?",
         shots="Playground: tap Schumann · 7.83 Hz preset, show readout.",
         ostext="'Schumann · 7.83 Hz'",
         caption="One tap for the Schumann resonance — 7.83 Hz — plus the whole binaural range to explore. Headphones for the full effect."),
    dict(slug="asmr-waterfall-vs-rain",
         hook="Waterfall or rain — which knocks you out faster?",
         shots="Split feel: waterfall 3s, rain 3s, ask viewers to comment.",
         ostext="'Team Waterfall 🆚 Team Rain'",
         caption="Two very different ways to fall asleep. Comment your pick. (Both built from scratch, both loop forever.)"),
    dict(slug="usecase-podcast-sound-design",
         hook="Sound-design your podcast or audiobook.",
         shots="Composer: place ambience + SFX on the timeline behind a voice take.",
         ostext="'Not just meditation — audio storytelling'",
         caption="The composer isn't only for meditation — place ambience and effects behind your narration for podcasts, audiobooks, and bedtime stories."),
    dict(slug="ritual-morning-focus",
         hook="My 60-second morning focus ritual.",
         shots="Open app → focus preset → coffee → desk. Calm, aspirational cuts.",
         ostext="'Tone on. Phone down. Go.'",
         caption="Coffee, a focus beat, and ten quiet minutes before the day starts. Build the ritual once, repeat it forever."),
    dict(slug="angle-your-sounds-your-rules",
         hook="Most sound apps give you a menu. This gives you a kitchen.",
         shots="Quick cuts of every control: sliders, EQ, 3D stage, layers.",
         ostext="'Your sounds. Your rules.'",
         caption="Presets are the floor, not the ceiling. Every tone, beat, EQ band and position is yours to move. Customize your vibe."),
    dict(slug="free-tier-walkthrough",
         hook="What you get for free (it's a lot).",
         shots="Tour free tier: Playground presets, full Solfeggio + Chakra, sleep soundscapes, play your own music.",
         ostext="'Free: tones, sleep, your music. No trial timer.'",
         caption="The free tier is genuinely useful — full tone sets, sleep soundscapes, your own music. Unlock the studio when you're ready."),
    dict(slug="hype-coming-soon",
         hook="Coming soon to Google Play.",
         shots="Logo reveal: splash animation → wordmark → 'Coming soon'. Punchy music.",
         ostext="'Sounds Good — Customize your vibe'",
         caption="Something different is almost here. No subscriptions, fully offline, your own sound studio. Get on the list 👇"),
    dict(slug="relatable-unused-subscriptions",
         hook="Check how many apps are quietly charging you right now.",
         shots="Talking-head or text-over-app: scroll a 'subscriptions' list, then land on the one-time price.",
         ostext="'One you'll never see on that list 👇'",
         caption="Go look at your subscriptions. We'll wait. Sounds Good is the one you buy once and never see on that bill again."),
    dict(slug="tutorial-10min-sleep-mix",
         hook="Build a 10-minute sleep mix in under a minute.",
         shots="Sleep · Drift: pick Waterfall → add a delta bed → set 30m timer → Begin. Then export to MP3.",
         ostext="'Soundscape + bed + fade-out timer'",
         caption="Pick a soundscape, drop a low bed under it, set the fade-out timer, done. Export it and fall asleep to it anywhere."),
    dict(slug="feature-voice-cleanup",
         hook="Watch a phone recording go from rough to warm.",
         shots="Voice: play a raw take, toggle Cut rumble + a tone preset, play again. Before/after feel.",
         ostext="'Rumble cut · warmth added · non-destructive'",
         caption="Clean up a voice recording with one tap — cut the rumble, warm up the tone — without touching the original take. All on-device."),
    dict(slug="usecase-pomodoro-study",
         hook="The 25-minute focus setup that actually works.",
         shots="Playground: Beta focus preset + rain bed → start a 25m study block. Cut to desk/notes.",
         ostext="'25 on. 5 off. Repeat.'",
         caption="A focus beat under rain, a 25-minute block, no ads or playlist hunting. Build your study ritual once and just press play."),
    dict(slug="feature-album-folder-art",
         hook="Drop a whole album in — instant art and playlists.",
         shots="My Music: scan device / import folder → Albums grid fills with cover art → open one.",
         ostext="'Auto album art · artists · genres'",
         caption="Point it at your music and it pulls in album art, artists, genres and playlists automatically — then lets you retune the whole thing to 432."),
    dict(slug="montage-sounds-you-can-make",
         hook="Sounds you can make in here:",
         shots="Rapid montage: binaural beat, rain, waterfall, chant in 3D, a tone bed under a song, your voice. 1s each.",
         ostext="'…and it's all yours to keep'",
         caption="Binaural beats, soundscapes, 3D meditations, your retuned music, your own voice — one app, endless combinations. Customize your vibe."),
    dict(slug="compare-mynoise-brainfm",
         hook="Brain.fm, Calm, myNoise… meet the one-time-purchase version.",
         shots="Text comparison cards → land on Sounds Good with 'pay once + you build it'.",
         ostext="'Their content vs your studio'",
         caption="The big sound apps rent you their library by the month. This sells you the studio once — and lets you build your own."),
    dict(slug="ritual-sunday-reset",
         hook="My Sunday reset, in 5 minutes.",
         shots="Calm aspirational cuts: tea, open app, warm drone + soft tone, phone face-down, breathe.",
         ostext="'Reset the week before it starts'",
         caption="Five quiet minutes, a warm drone, and a clear head before Monday. Build the ritual once, keep it forever."),
    dict(slug="feature-space-reverb",
         hook="Add real room and space to your sound.",
         shots="Composer/My Music: turn on Space, widen the room, hear it open up (headphones).",
         ostext="'Room · width · space'",
         caption="Open any sound up with a real sense of room and width — subtle or cathedral, your call. Headphones make it sing."),
    dict(slug="engage-rate-my-mix",
         hook="I made a sleep mix. Rate it 1-10.",
         shots="Screen-record a built mix playing (waterfall + bed + tone), show the layers.",
         ostext="'Waterfall + delta bed + 528 tone'",
         caption="Three layers, two minutes to build, plays all night. What would you add? Drop your dream sleep mix in the comments."),
    dict(slug="asmr-waterfall-closeup",
         hook="Turn your volume up for this waterfall.",
         shots="Static calming visual + the Waterfall soundscape playing; on-screen 'made from scratch, no loop'.",
         ostext="'Synthesized · seamless · endless'",
         caption="No recording, no audible loop — a waterfall built from pure sound that runs as long as you need. 🎧"),
    dict(slug="gift-idea",
         hook="A gift for the person who has every app.",
         shots="Gift-wrap motion → reveal the lotus → quick montage of features.",
         ostext="'Pay once. No subscription to cancel.'",
         caption="For the friend who's tired of subscriptions: a sound studio they own outright. One price, theirs forever."),
]

# ---------------------------------------------------------------------------
# X (Twitter) POOL — ready to paste. Some carry the link, some are pure hooks.
# ---------------------------------------------------------------------------
XPOSTS = [
    "Meditation apps: $70/year, forever.\nSounds Good: $20, once.\n\nNo subscription. No account. Works offline.\n" + URL,
    "Hot take: you shouldn't have to rent the ability to relax.\n\nSounds Good is a one-time purchase. That's it.",
    "Build your own binaural beat — set the carrier, the beat rate and each channel's level.\n\nThe Frequency Playground. Headphones on.\n" + URL,
    "Most '432 Hz' songs online are just slowed down (tempo's wrong).\n\nSounds Good retunes properly — true time-stretch, tempo never moves.",
    "A sleep timer that fades to silence instead of cutting off mid-rain. Small thing. Huge difference.",
    "Rain. Ocean. Raging river. Waterfall. Warm drone.\n\nFive soundscapes, no audible loop, runs all night.\nWhich one's your sleep?",
    "Your recordings never leave your phone. No cloud, no account, no 'we value your privacy' email.\n\nIt just… stays yours.",
    "Drag a sound behind your head. Put the chant in front. Build a meditation in real 3D.\n\nHeadphones required. Mind = moved.",
    "The volume goes to 11. With a limiter so it's fuller, not harsher. 🎚️",
    "You don't need another playlist. You need the studio.\n\nTune your music, build in 3D, export to MP3. One app.\n" + URL,
    "Free tier, no trial timer:\n• Full Solfeggio + Chakra tones\n• Sleep soundscapes + timer\n• Play your own music\n\nUnlock the studio when you want.",
    "Record affirmations in your own voice → clean them up → lay them under rain.\n\nAll on-device. Nothing uploaded.",
    "Things your meditation subscription won't let you do:\n1. Retune your own music\n2. Build your own 3D meditation\n3. Export it to MP3\n\nThis does all three.",
    "The Earth hums at 7.83 Hz (Schumann resonance).\n\nOne tap to hear it, plus the whole binaural range.",
    "No sign-up. No email. No paywall to even look around.\n\nOpen it, make a sound, done.",
    "Lay a low binaural tone bed under any song in your library and retune the whole thing to 432.\n\nYour music, your way.",
    "Made by one indie studio. No VC, no ads, no selling your data. Pay once, own it.\n" + URL,
    "POV: you stopped buying guided meditations and started making your own.",
    "10+ tracks. One timeline. Fades and per-track volume.\n\nMeditation or bedtime story — you're the producer.",
    "Coming soon to Google Play: a sound app with no subscription, full offline, and your own 3D studio.\n\nGet on the list 👇\n" + URL,
    "Calm is $70/yr. Headspace is $70/yr. Brain.fm is ~$70/yr.\n\nSounds Good is $20. Once. Forever.",
    "Customize your vibe. Literally — every tone, beat, EQ band and 3D position is yours to move.",
    "Albums, artists, genres, album art, playlists — and then you can retune and EQ the whole library.\n\nIt's a music player AND a studio.",
    "Headphones-on challenge: open the composer, orbit a sound around your head, try to point at where it is. 🎧",
    "Your kids' bedtime story, over a soundscape you built yourself. Record your voice, add rain, press play.",
    "We measured nothing about you. We collected nothing. There's no account. Wild concept, we know.",
    "A focus beat under a rain bed = deep work mode. Build it once, hit play forever.",
    "Solfeggio + Chakra tone sets, exactly as the traditions list them. Tap to play, tap to layer.",
    "One-time $20. Works offline. No account. Your data stays yours.\n\nEverything subscription apps aren't.\n" + URL,
    "Export your sleep mix to MP3 and fall asleep to it on anything. It's yours to keep.",
    "Sound-design a podcast or audiobook: drop ambience + SFX behind your narration on a real timeline.",
    "What's your vibe today — focus, sleep, create, or drift? Same app, four moods.",
    "Pay-once software is back. Tell your friends. 🪷",
    "The app opens to a lotus, blooms, and you're in. No login wall, no upsell screen. Just sound.",
    "Two months of a meditation subscription costs more than owning Sounds Good outright. Do the math.",
    "Tune to 432. Or 440. Or 444. Your ears, your call — and the tempo never changes.",
    "Binaural beats, isochronic-free, full control. The Frequency Playground is the flagship for a reason.\n" + URL,
    "Quiet your recordings' gaps with a noise gate, warm up your voice with a tone preset — all non-destructive.",
    "Spatial audio that actually moves around you, not just 'wide stereo'. Headphones and see.",
    "No ads. Not now, not later. Pay once and the app just works.",
    "Your phone, full of your music, retuned to 432 with a tone bed underneath. That's a Tuesday in Sounds Good.",
    "Building anticipation: a meditation/sound studio you OWN is coming to Android. 🪷\n" + URL,
    "Free forever tier + a one-time unlock for the creator tools. No subscription anywhere in sight.",
    "Place a stream behind you, a bowl in front, a drum to your left. Press play. Breathe.",
    "We made the brook sound like an actual brook, then a user said it sounded like aliens, so we fixed it. Indie life. 😅",
    "Sleep soundscapes that never repeat a loop you can hear. Your brain won't catch the seam.",
    "The whole point: presets are a starting line, not a cage. Move everything.",
    "Offline meditation + sound studio. Airplane mode? Still 100% working.",
    "If you've ever thought 'I wish I could just make my own version of this' — that's the entire app.",
    "Customize your vibe. New on Android soon. One-time price, no strings.\n" + URL,
    "Your music library, auto-sorted with album art, then retuned and EQ'd to taste. Bring your own songs.",
    "A warm drone, a soft rain, your own voice reading something kind. Built in two minutes. Played all night.",
    "Most apps rent you calm by the month. We sell you the instrument once.",
    "432 Hz done right (true time-stretch). 7.83 Hz one tap away. Full binaural range. Headphones ready.",
    "The studio in your pocket: tones, music, voice, soundscapes, 3D placement, timeline, export. One purchase.",
    "Genuine question: why is relaxing a monthly bill? It shouldn't be. So we fixed it.",
    "Drag-and-drop a whole album folder, get instant album art and playlists. Then make it 432. 🎧",
    "Coming soon: 'Sounds Good'. Pay once. Own it. Customize your vibe.\n" + URL,
    "Save everything you make to MP3. Your creations belong to you, on any device.",
]

# ---------------------------------------------------------------------------
# PINTEREST POOL — headline goes on the image; description is the caption.
# ---------------------------------------------------------------------------
PINS = [
    dict(slug="no-subscription", headline="No subscription.\nPay once.\nOwn it forever.",
         desc="Sounds Good is a one-time purchase sound + meditation studio for Android. No account, works offline, your data stays yours. Customize your vibe.",
         keywords="meditation app, no subscription, binaural beats, sound app, offline"),
    dict(slug="build-binaural", headline="Build your own\nbinaural beat",
         desc="The Frequency Playground: set the carrier and beat rate, watch the live L / center-beat / R readout, and explore the whole brainwave range. Headphones recommended.",
         keywords="binaural beats, frequency, focus music, brainwave, meditation"),
    dict(slug="3d-meditation", headline="Place sounds\nall around\nyour head",
         desc="Real 3D spatial audio — drag a chant in front of you and rain behind you, then build your own meditation. Best with headphones.",
         keywords="spatial audio, 8d audio, meditation, 3d sound, headphones"),
    dict(slug="432-retune", headline="Retune any song\nto 432 Hz",
         desc="True time-stretch retuning — 432, 440 or 444 Hz — so the tempo never changes. Plus parametric EQ and a tone bed for your own music.",
         keywords="432 hz, tune music, eq, music player, retune"),
    dict(slug="sleep-timer", headline="A sleep timer\nthat fades to\nsilence",
         desc="Drift off to rain, ocean, raging river, waterfall or a warm drone — with a timer that tapers gently to silence instead of cutting off.",
         keywords="sleep sounds, rain sounds, sleep timer, white noise, relax"),
    dict(slug="solfeggio-chakra", headline="Every Solfeggio\n& Chakra tone",
         desc="The full tone sets, exactly as the traditions list them, 396–963 Hz. Tap to play, tap to layer. For entertainment and personal exploration.",
         keywords="solfeggio, chakra, 528 hz, tones, meditation"),
    dict(slug="voice-affirmations", headline="Affirmations\nin your own voice",
         desc="Record your voice, clean it up, add a warm tone, and lay it over a soundscape — all on-device, nothing uploaded.",
         keywords="affirmations, voice recorder, manifestation, meditation, on-device"),
    dict(slug="offline-private", headline="100% offline.\nNothing\nuploaded.",
         desc="No account, no internet needed, and your recordings and music never leave your phone. Privacy by design.",
         keywords="offline app, privacy, meditation, no account, secure"),
    dict(slug="customize-vibe", headline="Customize\nyour vibe",
         desc="Focus, sleep, create or drift. Presets are a starting line, not a cage — every tone, beat, EQ band and 3D position is yours to move.",
         keywords="meditation app, focus, sleep, relax, soundscape"),
    dict(slug="own-the-studio", headline="Stop renting calm.\nOwn the studio.",
         desc="Tune your music, build meditations in 3D, record your voice, and export to MP3 — for a one-time price, not a monthly bill.",
         keywords="meditation studio, no subscription, sound design, indie app"),
    dict(slug="mp3-export", headline="Make it.\nExport it.\nKeep it.",
         desc="Build a mix you love and export it to MP3 — yours to keep and play on any device. No lock-in.",
         keywords="mp3 export, sound mix, meditation, ambient, save"),
    dict(slug="soundscapes", headline="Rain. Ocean.\nRiver. Waterfall.",
         desc="Hand-built soundscapes with no audible loop that run all night. Layer a binaural bed and a tone underneath for your perfect sleep.",
         keywords="rain sounds, ocean sounds, sleep, ambient, soundscapes"),
    dict(slug="music-player", headline="Your music,\nretuned & EQ'd",
         desc="Auto-reads your library with album art, sorts by album/artist/genre, builds playlists — then retunes to 432 and shapes it with EQ.",
         keywords="music player, album art, 432 hz, eq, playlists"),
    dict(slug="timeline", headline="Layer 10+ tracks\non a timeline",
         desc="A real multi-track timeline for sound design — fades and per-track volume — for meditations, podcasts and bedtime stories.",
         keywords="audio timeline, sound design, podcast, meditation, multitrack"),
    dict(slug="bedtime-story", headline="Bedtime stories,\nin surround sound",
         desc="Record your voice over a soundscape you built, place sounds in 3D, and press play. Your sounds, your rules.",
         keywords="bedtime story, kids, soundscape, voice, meditation"),
    dict(slug="pay-once-math", headline="$70/yr forever\nvs $20 once",
         desc="Five years of a meditation subscription is $350+. Sounds Good is a one-time unlock. No account, fully offline.",
         keywords="no subscription, save money, meditation app, one time purchase"),
    dict(slug="schumann", headline="Hear the Earth's\n7.83 Hz hum",
         desc="One tap for the Schumann resonance, plus the full binaural range to explore. Headphones for the full effect.",
         keywords="schumann resonance, 7.83 hz, binaural, frequency, meditation"),
    dict(slug="focus", headline="Deep-work\nfocus mode",
         desc="Stack a focus beat under a rain bed and get to work — no ads, no playlist hunting, no subscription.",
         keywords="focus music, deep work, study music, productivity, binaural"),
    dict(slug="volume-11", headline="The volume\ngoes to 11",
         desc="A little extra, made safe by a soft limiter so it sounds fuller, not harsher. Customize your vibe.",
         keywords="meditation app, audio, sound, ambient, music"),
    dict(slug="no-account", headline="No sign-up.\nNo email.\nJust sound.",
         desc="Open it and play — no login wall, no trial timer, no upsell screen. One-time purchase, offline, private.",
         keywords="no account, offline, privacy, meditation, indie app"),
]


# ---------------------------------------------------------------------------
def _font(bold: bool, size: int):
    win = Path("C:/Windows/Fonts")
    name = "segoeuib.ttf" if bold else "segoeui.ttf"
    try:
        return ImageFont.truetype(str(win / name), size)
    except Exception:
        return ImageFont.load_default()


def render_pin(headline: str, path: Path):
    """A 1000x1500 (2:3) branded Pinterest pin: gradient + lotus + headline + footer."""
    W, H = 1000, 1500
    img = Image.new("RGB", (W, H), BG_TOP)
    # vertical gradient
    for y in range(H):
        t = y / H
        r = int(BG_TOP[0] + (BG_BOT[0] - BG_TOP[0]) * t)
        g = int(BG_TOP[1] + (BG_BOT[1] - BG_TOP[1]) * t)
        b = int(BG_TOP[2] + (BG_BOT[2] - BG_TOP[2]) * t)
        ImageDraw.Draw(img).line([(0, y), (W, y)], fill=(r, g, b))
    d = ImageDraw.Draw(img)
    # lotus near top
    if LOTUS.exists():
        try:
            lot = Image.open(LOTUS).convert("RGBA").resize((180, 180))
            img.paste(lot, (int((W - 180) / 2), 150), lot)
        except Exception:
            pass
    # headline (centered)
    fH = _font(True, 86)
    lines = headline.split("\n")
    total_h = sum((d.textbbox((0, 0), ln, font=fH)[3] - d.textbbox((0, 0), ln, font=fH)[1]) + 18 for ln in lines)
    y = (H - total_h) / 2 - 40
    for ln in lines:
        bb = d.textbbox((0, 0), ln, font=fH)
        w = bb[2] - bb[0]
        d.text(((W - w) / 2, y), ln, font=fH, fill=WHITE)
        y += (bb[3] - bb[1]) + 18
    # footer: wordmark + tagline + url
    fW = _font(True, 56)
    fT = _font(False, 34)
    fU = _font(False, 30)
    bb = d.textbbox((0, 0), "Sounds Good", font=fW)
    d.text(((W - (bb[2] - bb[0])) / 2, H - 230), "Sounds Good", font=fW, fill=PURPLE)
    bb = d.textbbox((0, 0), "Customize your vibe", font=fT)
    d.text(((W - (bb[2] - bb[0])) / 2, H - 165), "Customize your vibe", font=fT, fill=MUTE)
    url_txt = "practicalpathpdfs.com/apps/sounds-good"
    bb = d.textbbox((0, 0), url_txt, font=fU)
    d.text(((W - (bb[2] - bb[0])) / 2, H - 100), url_txt, font=fU, fill=MUTE)
    img.save(path, "PNG")


def render_square(headline: str, path: Path):
    """A 1080x1080 (1:1) branded card for the Instagram feed — same look as the pin."""
    S = 1080
    img = Image.new("RGB", (S, S), BG_TOP)
    dd = ImageDraw.Draw(img)
    for y in range(S):
        t = y / S
        dd.line([(0, y), (S, y)], fill=(
            int(BG_TOP[0] + (BG_BOT[0] - BG_TOP[0]) * t),
            int(BG_TOP[1] + (BG_BOT[1] - BG_TOP[1]) * t),
            int(BG_TOP[2] + (BG_BOT[2] - BG_TOP[2]) * t)))
    d = ImageDraw.Draw(img)
    if LOTUS.exists():
        try:
            lot = Image.open(LOTUS).convert("RGBA").resize((150, 150))
            img.paste(lot, (int((S - 150) / 2), 110), lot)
        except Exception:
            pass
    # headline centered
    fH = _font(True, 76)
    lines = headline.split("\n")
    heights = [d.textbbox((0, 0), ln, font=fH)[3] - d.textbbox((0, 0), ln, font=fH)[1] for ln in lines]
    total = sum(heights) + 16 * (len(lines) - 1)
    y = (S - total) / 2 - 20
    for ln, h in zip(lines, heights):
        w = d.textlength(ln, font=fH)
        d.text(((S - w) / 2, y), ln, font=fH, fill=WHITE)
        y += h + 16
    # footer
    fW, fT, fU = _font(True, 50), _font(False, 30), _font(False, 27)
    d.text(((S - d.textlength("Sounds Good", font=fW)) / 2, S - 200), "Sounds Good", font=fW, fill=PURPLE)
    d.text(((S - d.textlength("Customize your vibe", font=fT)) / 2, S - 145), "Customize your vibe", font=fT, fill=MUTE)
    url_txt = "practicalpathpdfs.com/apps/sounds-good"
    d.text(((S - d.textlength(url_txt, font=fU)) / 2, S - 95), url_txt, font=fU, fill=MUTE)
    img.save(path, "PNG")


def video_file_text(v: dict, idx: int) -> str:
    # Exact Practical Path caption format: caption with the link woven inline,
    # a blank line, then one line of hashtags (no separate URL line).
    tags = HASHTAGS[idx % len(HASHTAGS)]
    return f"{v['caption']} {URL_CLEAN}\n\n{tags}\n"


# Short hashtag sets for X (kept to 2 so posts stay under the 280-char limit).
X_TAGS = [
    "#meditationapp #binauralbeats", "#sleepsounds #ambient", "#432hz #focusmusic",
    "#meditation #soundscapes", "#nosubscription #indieapp", "#focusmusic #deepwork",
]

def x_file_text(post: str, idx: int) -> str:
    # Practical Path X format: post body, blank line, the link on its own line,
    # blank line, hashtags. Strip any inline link from the body first.
    body = post.replace(URL, "").rstrip().rstrip("\n").rstrip()
    return f"{body}\n\n{URL}\n\n{X_TAGS[idx % len(X_TAGS)]}\n"


def _pin_tags(p: dict) -> str:
    return "#" + " #".join(k.replace(" ", "").replace(",", "") for k in p["keywords"].split(", ")[:5])


def pin_caption_text(p: dict) -> str:
    # Practical Path Pinterest format: title + description + hashtags in one
    # paragraph, a blank line, then the link on its own line.
    headline = p["headline"].replace("\n", " ")
    return f"{headline}. {p['desc']} {_pin_tags(p)}\n\n{URL}\n"


def ig_caption_text(p: dict, idx: int) -> str:
    # Instagram captions can't carry a clickable link, so point to bio.
    headline = p["headline"].replace("\n", " ")
    extra = HASHTAGS[idx % len(HASHTAGS)]
    return f"{headline}\n\n{p['desc']}\n\n🔗 Link in bio\n\n{_pin_tags(p)} {extra}\n"


def main():
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)
    plan_rows = [("date", "platform", "type", "item")]

    for d in range(DAYS):
        day_date = START_DATE + timedelta(days=d)
        folder = OUT / f"day-{d + 1:02d}"
        (folder / "video").mkdir(parents=True)
        (folder / "x").mkdir()
        (folder / "pinterest").mkdir()
        (folder / "instagram").mkdir()

        vids = [VIDEOS[(d * VIDEOS_PER_DAY + i) % len(VIDEOS)] for i in range(VIDEOS_PER_DAY)]
        xs = [XPOSTS[(d * X_PER_DAY + i) % len(XPOSTS)] for i in range(X_PER_DAY)]
        pins = [PINS[(d * PINS_PER_DAY + i) % len(PINS)] for i in range(PINS_PER_DAY)]
        # IG feed: offset into PINS so the day's square isn't a repeat of its pins
        igs = [PINS[(d * IG_PER_DAY + i + len(PINS) // 2) % len(PINS)] for i in range(IG_PER_DAY)]

        today = [f"=== {day_date.isoformat()}  (day {d + 1}) ===", ""]

        today.append(f"VIDEO  -> post to: {VIDEO_PLATFORMS}  (two styles per slot — pick one)")
        for i, v in enumerate(vids, 1):
            base = f"vid-{i:02d}-{v['slug']}"
            caption = video_file_text(v, d + i)
            # Narrated Practical-Path-style version (default) + its caption.
            (folder / "video" / f"{base}.txt").write_text(caption, encoding="utf-8")
            narrated = VIDEO_ASSETS / f"vid-{v['slug']}.mp4"
            if narrated.exists():
                shutil.copy(narrated, folder / "video" / f"{base}.mp4")
                today.append(f"   - {base}.mp4   (narrated; caption in {base}.txt)")
            # Original animated motion-card version + the SAME caption.
            motion = VIDEO_ASSETS_MOTION / f"vid-{v['slug']}.mp4"
            if motion.exists():
                shutil.copy(motion, folder / "video" / f"{base}-motion.mp4")
                (folder / "video" / f"{base}-motion.txt").write_text(caption, encoding="utf-8")
                today.append(f"   - {base}-motion.mp4   (animated; caption in {base}-motion.txt)")
            plan_rows.append((day_date.isoformat(), "TikTok/IG/YT/FB", "video", v["slug"]))
        today.append("")

        today.append("X (Twitter):")
        for i, post in enumerate(xs, 1):
            fn = f"x-{i:02d}.txt"
            (folder / "x" / fn).write_text(x_file_text(post, d + i), encoding="utf-8")
            today.append(f"   - {fn}")
            plan_rows.append((day_date.isoformat(), "X", "post", f"x{d+1:02d}-{i}"))
        today.append("")

        today.append("PINTEREST  (upload the .png, paste the .txt as title/description, set the link):")
        for i, p in enumerate(pins, 1):
            base = f"pin-{i:02d}-{p['slug']}"
            if HAVE_PIL:
                render_pin(p["headline"], folder / "pinterest" / f"{base}.png")
            (folder / "pinterest" / f"{base}.txt").write_text(pin_caption_text(p), encoding="utf-8")
            today.append(f"   - {base}.png  (caption in {base}.txt)")
            plan_rows.append((day_date.isoformat(), "Pinterest", "pin", p["slug"]))
        today.append("")

        today.append("INSTAGRAM  (feed post — square image; link in bio):")
        for i, p in enumerate(igs, 1):
            base = f"ig-{i:02d}-{p['slug']}"
            if HAVE_PIL:
                render_square(p["headline"], folder / "instagram" / f"{base}.png")
            (folder / "instagram" / f"{base}.txt").write_text(ig_caption_text(p, d + i), encoding="utf-8")
            today.append(f"   - {base}.png  (caption in {base}.txt)")
            plan_rows.append((day_date.isoformat(), "Instagram", "feed", p["slug"]))

        (folder / "_TODAY.txt").write_text("\n".join(today) + "\n", encoding="utf-8")

    with (OUT / "POSTING_PLAN.csv").open("w", newline="", encoding="utf-8") as f:
        csv.writer(f).writerows(plan_rows)

    readme = textwrap.dedent(f"""\
        SOUNDS GOOD — 60-DAY SOCIAL CAMPAIGN (ready to post)
        ====================================================

        Open the lowest-numbered day-NN folder you haven't done yet and read _TODAY.txt.
        Same workflow as Practical Path: each item is a ready-to-post file + a caption .txt.

        - video/      -> TWO styles per slot, pick one: "<name>.mp4" (narrated brand
                          video) or "<name>-motion.mp4" (the animated lotus version).
                          Paste the matching .txt as the caption. Goes to all four:
                          {VIDEO_PLATFORMS}.
        - x/          -> paste the .txt straight into an X post.
        - pinterest/  -> upload the .png (2:3), paste the .txt as title/description,
                          set the destination link to the app page.
        - instagram/  -> post the .png (1:1 square) to your IG FEED, paste the .txt
                          as the caption (link goes in your bio, not the caption).

        Cadence: {VIDEOS_PER_DAY} videos, {X_PER_DAY} X posts, {PINS_PER_DAY} pins, {IG_PER_DAY} IG feed post per day, for {DAYS} days.
        Destination link: {URL}

        VIDEOS: narrated brand-card videos (free Microsoft edge-tts voiceover, hook ->
        message -> call-to-action), generated by marketing/generate_videos.py into
        marketing/video_assets/ and copied in here. Ready to post as-is. Pinterest pins
        and Instagram squares are generated branded quote cards.

        Edit the content pools at the top of marketing/generate_social_calendar.py and
        re-run `python marketing/generate_videos.py` then
        `python marketing/generate_social_calendar.py` to refresh / add your own selling
        points. Content rotates across the {DAYS} days so nothing clusters.
        Start date: {START_DATE.isoformat()}.
        """)
    (OUT / "README.txt").write_text(readme, encoding="utf-8")

    print(f"Wrote {DAYS} days to {OUT}")
    print(f"  videos/day={VIDEOS_PER_DAY}  x/day={X_PER_DAY}  pins/day={PINS_PER_DAY}")
    print(f"  pin images: {'generated (Pillow)' if HAVE_PIL else 'SKIPPED (no Pillow)'}")


if __name__ == "__main__":
    main()
