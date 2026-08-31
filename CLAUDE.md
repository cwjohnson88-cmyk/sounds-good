# Sounds Great

Sounds Great is a cross-platform (iOS + Android + Windows) sound and frequency app.
(Older notes below may still say "Sounds Good" — that was the working name. Play listing and user-facing name are **Sounds Great**. Package id stays `com.soundsgood.sounds_good` so Play updates keep working.)
Tagline: "Enhanced frequency tuning experience."

## 7-fix batch (2026-06-17) — My Music + Sleep + page persistence
1. **SEEK-NEAR-END no longer stalls (FilePlayer).** Dragging the timeline past the
   progressively-rendered point (common on long 432 songs that render slower than
   they play) used to output silence until the sequential render crawled there.
   Added a ready WINDOW `[renderedLo_, rendered_)` that always contains the playhead;
   `seekSeconds` now, when the target is outside the window, calls new
   `spawnSeekRender(startAt)` which cancels the in-flight load (loadGen_) and renders
   FORWARD from the seek point (15ms fade-in at the edge), so audio resumes in a
   fraction of a second. Normal in-window seeks stay instant. renderedLo_ reset to 0
   in every buffer-(re)establishing path; spawnRetuneInPlace resets the window to full.
2. **REVERB denormal flush (Reverb.h `sgFlushDenorm`).** Comb/allpass feedback is now
   flushed below ~1e-15 so the reverb tail decaying to silence can't drift into
   denormal range (x86/desktop denormal arithmetic is ~100x slower -> CPU spikes ->
   faint crackle). Fixes the desktop silent-tail case. NOTE: the user's PHONE
   "binaural-beat + Space = tick like a record" was MEASURED clean offline
   (crackle_probe.cpp: steady level, 0 kinks/30s, limiter never pinned; bed
   continuously excites the reverb so no denormals there) -> that symptom is a
   realtime delivery artifact (almost certainly Bluetooth earbuds, the documented
   gotcha), NOT a DSP bug. Pending user confirm: BT vs wired.
3. **MUSIC PERSISTS ACROSS PAGES (home_page.dart).** Removed `AudioBus.stopActive()`
   on drawer page-switch. Music keeps playing while you browse; the AudioBus still
   stops it the moment another page CLAIMS the bus (starts a tone/sound). Removed the
   now-unused audio_bus import.
4. **Volume in save-setting description (music_page).** "Saves tuning, EQ, space,
   orbital sound, tone bed and volume together." (volume was already saved). es/ru/th updated.
5. **ALBUM-SWITCH LAG (MainActivity.kt + media_store + music_page).** Root cause: a
   single shared 2-thread `io` executor handled query + prefetch copies + album-art,
   so the just-TAPPED track's copy queued behind background work (intermittent "few
   seconds"). Added a dedicated `ioPlay` single-thread executor; `cacheUri` takes a
   `priority` flag; `cachePath(priority:true)` for the tapped track (_playIndex),
   background prefetch stays on `io`.
6. **TUNING never slips (verified).** Audited every load/preload/gapless/retune path —
   all apply `currentFactor()` consistently and re-preload on tuning change. Found +
   fixed one real gap: `loadFile` (sync path) never set `curPath_`, so a sync-loaded
   file couldn't retune; now it does. file_player_test was failing 440 (PRE-EXISTING,
   proven by stashing my changes) because of that + an async-retune race; fixed the
   test to wait for the async retune, now passes 432. App path (loadAsyncAndPlay) was
   always fine.
7. **PER-PLAYLIST EQ settings (music_page).** Opening (expanding) a playlist now applies
   ITS saved setting via `onExpansionChanged` (the saved tuning/EQ "pops up"), not just
   on play. Playlists with no saved setting are left untouched. Relabeled the binding
   from "track" to "setting"/"settings" to match the EQ panel wording; new strings in
   es/ru/th. (MixPreset/pl.mix data model unchanged.)
- Native: full suite + click_test PASS (all clicks=0), numpy parity PASS. Windows
  release built + deployed to both install paths (sandboxed + real LOCALAPPDATA);
  APK built + pushed to phone. `flutter analyze` clean. NOT yet committed.
- Diagnostic kept: native/audio_core/tests/crackle_probe.cpp (measures Drift bed+Space).
- FOLLOW-UP (2026-06-17): the "Saved settings" chip now highlights by CONTENT MATCH
  (_mixMatchesCurrent) instead of the old `_activeEq` key, so the active saved setting
  lights up however it was applied — tapped, opened from a playlist, or restored on
  launch. Removed the now-unused `_activeEq` field. Both platforms rebuilt + deployed.
- FOLLOW-UP 2 (2026-06-17): GLOBAL vs PLAYLIST setting. A playlist's setting used to
  "stick" after you played a non-playlist song. Now music_page tracks a `_globalMix`
  (the all-songs setting, persisted via mixStore.saveLast) + `_playlistContext`:
  `_playQueue(mix!=null)` -> playlist context (apply playlist setting); `mix==null`
  (library/album/genre/artist) -> general context (RESTORE _globalMix). `_markMixDirty`
  only persists the global when NOT in playlist context (guarded by `_applyingPlaylistMix`
  during playlist/auto applies), so opening/playing a playlist never overwrites the
  global. _globalMix seeded in initState + from loadLast.
- GUIDE: volume explainer + CREATOR'S SETTINGS one-tap (2026-06-17): (1) Added a "The
  volume — a two-stage amp" card to the in-app guide (+ user-guide.md): the in-app volume
  bar 0–11 = the amp's power/gain; the phone's own buttons = actual up/down loudness on top.
  ~6 = clarity with headroom, 11 = supercharge. (2) Added a "Creator's suggested settings"
  card (expanded, top of guide). (3) NEW one-tap button in My Music effects panel
  "Try the creator's settings" → _applyCreatorSettings(): 432 Hz + Rock EQ (from
  kBuiltInEqPresets, a rich all-rounder better than flat) + Space on @0.9 + volume 6;
  pushes to engine, re-preloads, snackbar confirms. New strings translated es/ru/th via the
  audit→subagents→merge pipeline (maps now 457 each, 0 missing). analyze clean.
- 🎤 POCKET KARAOKE — Phase 1 + CD+G (2026-06-21): new module lib/modules/karaoke/
  (karaoke_page.dart + lrc.dart + cdg.dart). Supports the STANDARD karaoke format
  **CD+G (.cdg + .mp3)** — cdg.dart is a from-scratch CD+G decoder (24-byte packets
  @300/s: memory-preset, tile-block normal+XOR, CLUT lo/hi, scroll) that renders
  the real karaoke graphics (lyrics + sung/upcoming colour wipe) to a ui.Image
  synced to the mp3 playhead; VERIFIED against real files (python render of ABBA
  Dancing Queen showed correct lyrics+highlight). NOTE: .cdg can't convert to .lrc
  (lyrics are pixels, not text) — so we render CD+G natively. Desktop auto-loads the
  sibling .mp3 next to the .cdg; Android needs a manual .mp3 pick (picked file is a
  cache copy). ALSO supports .lrc timed-text lyrics (pick a song file + a timed-lyrics .lrc → lyrics
  SCROLL + highlight in sync with playback (SgMusicEngine position ticker + LRC
  binary-scan; auto-loads a sibling .lrc on desktop). Gated (LockedModule when
  !isFull). Nav entry added under "Relax & create" (Icons.lyrics_outlined) — nav
  index order: ...Composer(5), Karaoke(6), Guide(7). l10n done (maps 491). Cross-
  platform (Windows + Android verified building; LRC parser unit-checked). PLANNED
  NEXT PHASES (see [[project_pocket_karaoke]]): P2 record-along + tuned/mixed
  playback + export (the core; universal, no live-latency); P3 live wired monitor
  (experiment, keep if good); P4 video. Test assets: Downloads/karaoke-test/
  test_song.wav + .lrc (also pushed to the A42).
- 🎤 POCKET KARAOKE — SONG LIBRARY + per-song tune/EQ (2026-07-10): karaoke is now a
  managed LIBRARY, not one-off file picks. NEW lib/modules/karaoke/karaoke_library.dart:
  KaraokeSong{id,title,audioPath,cdgPath?,lrcPath?,tuning?,eq?} + KaraokeLibraryStore
  (shared_preferences key karaoke_library_v1; copies imported files into <appDocs>/
  karaoke/ as <id>.<ext> so paths never break). Import three ways — Import songs (files),
  Import .zip (unzip a downloaded karaoke pack), Import folder (desktop) — all funnel to
  _ingest(): pairs files by BASENAME (song.mp3+song.cdg+song.lrc → one entry), requires a
  playable audio ext, dedups by title. karaoke_page.dart REWRITTEN: library browse grid
  (import buttons) when nothing open; player view when a song is tapped — auto-loads its
  audio + .cdg graphics + .lrc lyrics and applies the song's SAVED tuning/EQ. "Tune & EQ"
  panel: 432(Corrected)/440(Standard) chips + built-in EQ presets + 6-band sliders +
  "Save tuning & EQ for this song" (persists per KaraokeSong). Gated behind isFull. Both
  Windows (deployed both paths, launch-verified) + Android (creator APK pushed to A42
  R5CR80QPNRR + WKB… phone). l10n maps now 510 each (0 missing). Test pack pushed:
  /sdcard/Download/KaraokePack.zip (DancingQueen .cdg+.mp3). NEXT: playlists/groupings with
  their own saved EQ, then P2 (record-along + tuned mix + export).
  - BUILD-FIX GOTCHA (2026-07-10): adding the `archive` pkg surfaced a Gradle
    `checkReleaseAarMetadata` failure — **flutter_native_splash 2.4.4 hardcodes
    `compileSdkVersion 31`** in its android/build.gradle, which fails vs newer androidx
    (fragment/window-core need 33+). REAL FIX = bump flutter_native_splash to **2.4.8**
    (it dropped its Android native module entirely → no compileSdk-31 drag; it's a pure
    build-time resource generator, main.dart never references it at runtime). Also pinned
    `archive: ^4.0.0` (^3.6.0 downgraded from the already-resolved 4.0.9 → churn) and set
    app compileSdk=36 (belt-and-suspenders). archive 4.x API: ZipDecoder().decodeBytes(),
    ArchiveFile.isFile/.name/.content (content aliased to readBytes(), returns Uint8List).
- 🎤 POCKET KARAOKE — ROOM SELECTOR + SET LISTS (2026-07-10): (1) "Headspace · room"
  selector added to the karaoke Tune & EQ panel — chips Dry/Studio/Room/Hall/Cathedral
  map to the FilePlayer Space amount (engine.spatial + spatialMovement = reverb wet +
  a little width; const _rooms in karaoke_page.dart). Saved per song (KaraokeSong.space).
  (2) SET LISTS (playlists) — completes the original "save EQ for songs OR groupings OR
  playlists" ask. NEW KaraokePlaylist{id,name,songIds,tuning?,eq?,space?} + store CRUD
  (key karaoke_playlists_v1). A set list's OWN saved sound (if set) overrides each song's
  settings while singing through it. Library got a Songs/Set lists SegmentedButton; songs
  have a ⋮ menu (Add to set list / Remove from library); set-list detail = create/rename/
  delete, add/remove songs, "Play set list" (auto-advances song→song via the ticker's
  natural-end detection: _activeList/_listIndex + _advanceList), per-list "Save sound to
  this set list" (from the player) + "Clear sound". Player header shows list name + N/M.
  Both platforms built + deployed (Windows both paths launch-verified; creator APK pushed
  to both phones). l10n maps 535 each (0 missing).
- 🎤 POCKET KARAOKE — RECORD-ALONG "sing & perfect" (2026-07-10): the core feature. Sing over
  the backing, record your voice, balance/sync, save as MP3. ARCHITECTURE (verified engine
  behavior first — no guessing): SgSceneEngine drives the backing during record + preview +
  export (ONE signal path → preview == export; scene.positionSec keeps CD+G/lyrics synced).
  SgVoiceEngine captures the mic (copyTake() is auto-normalized), written to a WAV via
  saveVoiceWav and added as a SECOND scene layer. ⚠️ KEY FINDING: VoiceEngine.loadFile REPLACES
  take_ (VoiceEngine.cpp `take_ = std::move(buf)`) so it CANNOT hold vocal+backing together —
  SceneEngine (multi-file addFile layers + exportMp3Async + positionSec) is the mixer, not
  VoiceEngine. State machine _KRec off/recording/recorded; Record btn on transport; live REC
  timer + Stop; performance panel = Play back / Voice level (setLayerLevel live) / Sync (±300ms,
  _applySync trims or pads the vocal head then _rebuildMix) / Save to phone (runExportFlow →
  scene.exportMp3Async) / Re-record / Discard. Backing plays RAW at standard pitch so
  heard==recorded==exported (432-baked karaoke recording = follow-up). Bus-loss mid-take
  finalizes the capture. Both platforms built + deployed (Windows launch-verified; APK on both
  phones). l10n 548 each (0 missing). ⚠️ MIC CAN'T BE VERIFIED VIA ADB — user must test on the
  A42: record a song, then nudge Sync until the voice lines up. Sg{Voice,Scene}Engine created in
  karaoke initState, disposed in dispose; separate from the practice "Sing" path (SgMusicEngine,
  which keeps tuning/EQ/room). NEXT (optional): 432-baked recording (needs offline-render of the
  tuned backing), persist performances as a list, live wired monitor (P3), video (P4).
- 🌐 SYSTEM 432 INITIATIVE (2026-07-10): retune ALL device audio (Spotify/YouTube/etc)
  to 432 Hz, per-platform. RESEARCH VERDICTS (two web-research agents, sources in chat):
  • WINDOWS ✅ BUILT+VERIFIED: native/system432/sg432_vst.dll — clean-room minimal VST2
    ABI wrapping vendored Signalsmith Stretch @432/440, hosted by Equalizer APO (driver
    level → all apps). Offline test host PROVES 440→431.92/432.12 Hz @48k/44.1k, ~87ms.
    ⚠️ EMPIRICAL: block=0.09s is MORE accurate AND lower-latency than presetDefault
    (0.12s → +0.15..0.55 Hz); 0.06s is off-pitch (+1.3..2 Hz). Don't shrink the block.
    ⚠️ This machine can't exec a freshly-linked exe inside the same cmd session (AV/
    sandbox) — build script runs the test as a separate process. NOT yet live-tested in
    EAPO on the user's PC (needs EAPO install + reboot; README.md has steps).
    ✅ IN-APP PAGE DONE (2026-07-10): lib/modules/system432/ — desktop-only nav entry
    ("This computer" section, appended LAST so page indices stay platform-stable).
    Service finds EAPO via HKLM\SOFTWARE\EqualizerAPO ConfigPath (reg query; Program
    Files fallback), copies the bundled dll into <config>\sg432\, toggles the
    `VSTPlugin: Library` line in config.txt (EAPO hot-reloads → instant). Page = guided
    install card (download link, tick devices, reboot, "Check again") + master switch +
    double-shift warning. windows/CMakeLists.txt bundles native/system432/build/
    sg432_vst.dll next to the exe (⚠️ run native/system432/build_and_test.ps1 BEFORE
    flutter build windows or the bundle warns + page reports the engine missing).
    l10n 568/lang. REMAINING: user must install EAPO once (+reboot) then flip the switch
    — end-to-end EAPO hosting our VST still needs that live test.
    ✅ FULL EQ + ROOM ADDED (2026-07-17): plugin chain now = stretch → sg::ParametricEq →
    Space (FilePlayer's exact recipe: mid/side w=1+amt*0.5 + Freeverb wet=amt*0.55, room
    0.7/damp 0.5; Eq.cpp+Reverb.cpp compiled into the dll, NOMINMAX needed vs windows.h).
    LIVE SETTINGS: plugin watches sg432_settings.txt NEXT TO THE DLL (500ms poll thread →
    atomics; space smoothed per block) — the page's "Sound shaping" card (EQ preset chips +
    6 sliders + Dry/Studio/Room/Hall/Cathedral) debounce-writes that file → whole-computer
    EQ/room changes apply live with NO plugin reload/dropout. VERIFIED offline: pitch
    unchanged, EQ +12dB@2k = 3.97x (theory 3.98x), reverb tail 0→0.011 RMS incl. the
    hot-reload path. Settings also persisted in prefs (sys432_eq_v1/sys432_space_v1) and
    re-synced to the file on refresh/enable. l10n 570/lang. A42 also got a CLEAN
    uninstall+reinstall (v5, build-number 5) after the stale-old-APK saga — old install
    fully removed, fresh install verified by versionCode+timestamp; user data (karaoke
    imports) reset by the wipe, KaraokePack.zip still in phone Downloads.
  • ANDROID ⚠️ EXPERIMENTAL AT BEST: Spotify = DEAD (sets allowAudioPlaybackCapture=
    false, OS-enforced; only rooted or ReVanced-patched-APK workarounds — not shippable).
    YouTube app = capturable and works via RootlessJamesDSP-style AudioPlaybackCapture +
    DUMP-permission mute trick (Shizuku/adb setup, consent dialog EVERY session on
    Android 14+, breaks on lock in 15, lip-sync drift) — enthusiast feature, never a
    listing promise. Root path (JamesDSP Magisk) covers everything incl. Spotify.
  • iPHONE ❌ ARCHITECTURALLY IMPOSSIBLE (sandbox; no API; why no system EQ app exists
    on iOS). In-app 432 playback only.
  • macOS ✅ FEASIBLE for the Mac port: CoreAudio process taps (macOS 14.4+,
    AudioHardwareCreateProcessTap + CATapMuted + aggregate device) = sanctioned
    driverless system-wide DSP; one TCC prompt. Direct distribution (notarized) is the
    safe route; Mac App Store possible-but-unproven. ~3-5 wks engine work. Don't fork
    BlackHole (GPLv3) — use Apple's null-driver sample if a legacy fallback is needed.
- 👂 SOUND AMPLIFIER (2026-07-17): live mic→earbuds boost, FREE tier, phone-first (works
  on desktop too). ⚠️ COMPLIANCE-CRITICAL NAMING: the user calls this the "hearing aid"
  feature — NEVER use "hearing aid"/hearing-loss/medical wording anywhere user- or
  store-visible (regulated medical device ⇒ rejection risk). Framing = Google's own
  "Sound Amplifier": boosts the sounds around you (quiet talks, lectures, TV at low
  volume); discreet-benefit line = "with ordinary earbuds in, you just look like you're
  listening to music". NATIVE: HearEngine (include/sg + src, in shared core + Android
  CMake): full-duplex miniaudio device (mono mic → stereo out, 20ms×4 — live monitor,
  lower buffering than music engines), chain = ~100Hz rumble HP → optional noise gate →
  boost 0..11 (3dB/step ≤ +33dB, smoothed) × L/R balance → 6-band ParametricEq →
  SoftLimiter 0.9 ALWAYS ON (ear safety). capi sg_hear_* (+process_offline for tests).
  tests/hear_test.cpp in the suite: boost 7.68x/theory 7.94, balance R=0, limiter capped
  0.900, EQ 3.94x/3.98. APP: sg_hear_ffi.dart + modules/hear/hear_page.dart — Start/Stop
  (AudioBus + mic permission), BOOST slider UNCAPPED on free tier (deliberate), Clarity
  presets (Natural/Clear voice/Bright = speech-band EQ), noise-reduction toggle, L/R
  balance (per-ear differs — key feature), earbuds-required warning (speaker feedback
  howl), BT-delay honesty note. Settings persisted (hear_*_v1). Nav: "Listen" section,
  page index 8 (System 432 → 9; restore clamp handles it). l10n 589/lang. ⚠️ LIVE mic
  path can't be verified via adb — user must test on phone (v6 APK built; A42 was
  offline at install time — install pending reconnect). BT latency is inherent (~0.1-0.3s);
  wired earbuds recommended in-UI.
- 🔍 PRE-PUBLISH AUDIT (2026-07-28, v17): 3 parallel code audits (audio lifecycle /
  UI+gating / store readiness) + deterministic suites. 14 CONFIRMED defects fixed —
  see commit e23592d for the full list. THREE THAT MATTER MOST, and the lessons:
  1. billing.dart init() returned BEFORE subscribing to purchaseStream when the store
     was unreachable at launch → a later purchase never unlocked AND Play auto-refunded
     it after 3 days. ⚠️ ALWAYS subscribe to purchaseStream unconditionally.
  2. ⚠️⚠️ THE NATIVE ENGINES NEVER CLEAR isPlaying AT A NATURAL END — FilePlayer.cpp
     sets playing_=false ONLY in pause(); a finished track just renders silence with
     the device running (SceneEngine identical). Karaoke's end-detection was built on
     `if (!playing)`, so set lists played ONE song and record-along never auto-
     finalized. ANY new end-of-track logic MUST detect by POSITION (pos >= dur - 0.25)
     the way music_page always has.
  3. ⚠️⚠️ sg_music is a PROCESS-WIDE SINGLETON (capi.cpp g_music) and BOTH My Music and
     Pocket Karaoke construct SgMusicEngine() — same native player. Karaoke's _openSong
     now claims the AudioBus + silenceNow() + clearPreload() first (it was hijacking
     live music mid-stream, and My Music's stale gapless preload could swap an
     unrelated song in under the karaoke track); karaoke's dispose must NOT pause the
     shared engine. Any future page touching SgMusicEngine needs the same discipline.
  Also fixed: pubspec versionCode 3→4 (store collision), first-run disclaimer/language
  picker were back-dismissible (compliance gate recorded as accepted), MediaService HIDE
  foreground-service crash risk, trial clock-rollback, pause-during-cache-copy resuming,
  restore-by-index → restore-by-track-id, Drift export silenced by an armed sleep fade,
  Composer export orbit corruption, drawer-context swallowing purchase errors, static
  MediaNotification callbacks retained, CD+G image leak. OPEN PRODUCT DECISION: "Space"
  is gated on Playground/My Music but FREE on Solfeggio/Chakra (tone_player.dart) while
  the upgrade sheet sells it — user must decide gate-or-free.
- 🎚️ FULL-RANGE TUNER + 432 PROOF (2026-08-03, v20): user asked to (a) prove music
  really lands on 432 Hz and (b) add flat tones + a 0.1–100,000 Hz dial.
  (a) tests/tune_verify_test.cpp is the proof: an A-major CHORD (440/554.37/659.25)
  with a 4 Hz tremolo through the real player, measured by Goertzel peak-scan. Every
  partial lands within 4 cents of its 432/440 target (432.14 / 545.51 / 648.15) and
  the tremolo + duration are unchanged — i.e. true time-stretch, not resampling.
  ⚠️ MEASUREMENT GOTCHA: a Hann Goertzel over 3 s has a ~0.3 Hz bin, so probing one
  exact frequency reads near-ZERO if the peak is a fraction of a Hz off. Always SCAN
  for the argmax and report the error in CENTS; the first version of this test
  "failed" purely from that, not from any audio problem.
  (b) ⚠️⚠️ NYQUIST IS REAL: at 48 kHz nothing above 24 kHz can be reproduced, and the
  naive phase accumulator would FOLD a 30 kHz request down to an audible 18 kHz —
  i.e. silently play a DIFFERENT note than the one dialed. Oscillator (Dsp.h) now
  fades out 0.45–0.49×sr and mutes above; the Tuner says so in plain language rather
  than pretending. Carrier slider is LOGARITHMIC (linear would bury everything
  audible in the first fraction of travel) + tap-the-number-to-type for exactness.
  ⚠️ v21 FOLLOW-UP: user said "no point having 100,000 on there if we can't get it up
  that high" — dial top is now the DEVICE'S NYQUIST (engine.ceilingHz, 24,000 Hz at
  48 kHz), derived not hardcoded, and the Oscillator taper narrowed 0.45–0.49 → 0.48–
  0.50 x sr so the whole dial stays live instead of fading from 21.6 kHz. Restored
  presets are clamped to the ceiling (older saves could hold 100 kHz). Decade ticks
  are now positioned by real log fraction (_TickRow) — the old evenly-spaced Row only
  looked right because 0.1→100k happened to be exactly 6 decades.
  Binaural leftFreq floor lowered 20 Hz → 0.1 Hz so sub-audible carriers keep an
  exact beat. AudioCore::setMode now CROSSFADES (12 ms) — the two generators sit at
  independent phases, so a bare swap clicked; it snaps instead of fading before the
  first render (else the opening ms leak the other generator, which broke the
  "isochronic L == R" invariant). New click_test scenarios cover the mode switch and
  a 0.1 Hz→100 kHz sweep: 0 clicks. USER-FACING NAME IS "Flat tone" — never
  "isochronic" (compliance). l10n 614/lang, 0 missing.
- 🛡️ AUDIO HARDENING vs SKIPS (2026-07-21, v12): user heard skips + "degradation" on
  the Redmi 14C (budget CPU) after v10/v11. VERIFIED FIRST: git log shows ZERO
  FilePlayer/DSP commits since the known-good build and the full native suite (incl.
  click_test + numpy cross-check) passes — signal chain bit-identical, so "degradation"
  = the stutter events, not the DSP. ROOT CAUSE: MainActivity's Kotlin worker pools
  (io×2 + ioPlay + ioArt×2 — ioArt added in the v10 thumbnail speed-up) ran at DEFAULT
  thread priority and competed with the realtime audio callback. FIX: all pools now use
  a THREAD_PRIORITY_BACKGROUND ThreadFactory (bgFactory in MainActivity — mirror of the
  C++ decode workers' nice+5/+10), + FilePlayer device buffer deepened 6→8 periods
  (~240ms; period size unchanged so start latency same). ⚠️ LESSON: any new Android-side
  executor MUST use bgFactory — default-priority background threads = underruns on weak
  phones. v12 installed on BOTH phones; user listening test pending.
- 🎨 DESIGN POLISH ROUND 1 IMPLEMENTED (2026-07-20): the design team returned a
  48-change spec (Downloads "Polish Spec and Mockups Review.zip" -> handoff/SPEC.md +
  7 annotated mockups) following the Design Brief's delivery contract; ALL 48 changes
  implemented 1:1 + the copy table (C1 Songs-tab fix as title+caption, C2 "Play track",
  C3 karaoke empty-stage, C4 composer disabled-play caption). NEW lib/widgets/polish.dart
  = the shared spec components (MicroLabel, PrimaryButton 52dp stadium, SliderHeader
  label/value rows, SelectGrid/SelectCell uniform chip grids, SelectTile icon tiles,
  EdgeFadeScroller, DashedRectPainter, PressScale, detentTick haptics, kTonalContainer/
  kTonalLabel C9B6FF pair, kWhite16). Card theme: radius 16 + #1A1D2A tint (approved
  flagged change). Every page restyled (see commit 40cf043 for the per-page list).
  DEVIATIONS noted to design: #42 title uses a separately-translated "part of the full
  version" fragment (ru/th word order); #21 record-dot pulse not implemented; #45/47
  satisfied by stock M3 behavior. l10n now 602/lang. VERIFIED on the A42 (v11 creator
  build) with QA screenshots matching mockups 01/02/04/05/06; QA return package =
  Downloads/SoundsGreat-Polish-QA.zip (screenshots + answers to the spec's open
  questions + deviations, cited by change number). Windows built + deployed both paths,
  launch-verified. REMINDER for round 2: reference design changes BY NUMBER.
- ⭐ APP RENAMED "Sounds Good" -> "Sounds Great" (2026-06-20): to avoid Play Store
  confusion with an existing "Sounds Good" earbuds app. ALL visible names changed
  (app ×2, website, store copy + 4-lang listings, images, splash/wordmark via live
  tr()). INTERNAL ids kept: Android package, code folder, GitHub repo, sounds_good.exe
  (OriginalFilename/InternalName) — renaming those would break the signing key + live
  license product for no user benefit. Localized brand means WONDERFUL/AMAZING (never
  "large"): es "Suena Increíble", ru "Звучит Потрясающе", th "เสียงเยี่ยม" (l10n maps 499).
  brand.dart brandedText now highlights "Sounds Great". Website route moved to
  /apps/sounds-great/ with redirects from the old path (astro.config). LS product_id
  1159559 unchanged so the desktop license still validates. Images regenerated via
  tools/make_brand_images.py (feature_graphic 1024x500 + LS square cover). USER TODO on
  Lemon Squeezy: rename product to "Sounds Great - Desktop (Windows)", swap cover to
  Downloads\SoundsGreat-LS-cover.png, replace file with Downloads\SoundsGreat-Windows.zip.
- SAME BATCH (2026-06-20) feature changes: removed Orbital Sound from My Music + Spatial
  mode from the Frequency page (kept Space/reverb + the Composer's 3D stage). Renamed
  Frequency Playground -> Frequency Tuner; My Music "Reference tuning" -> "Hertz tuning".
  Hz labels: 432="Corrected", 440="Standard", 444 DROPPED (old 444 saves fall back to 440).
- DESKTOP LICENSE GATE — BUILT (2026-06-19): desktop is now license-gated (no longer
  always-full). license.dart (LicenseService) calls the Lemon Squeezy License API
  (activate/validate/deactivate, client-side, no secret) and locks to product_id 1159559
  (verified live: key valid, activation_limit 3, perpetual). Entitlements reworked:
  `isDesktop` (platform), `isFull = isDesktop ? _licensed : (_full||inTrial)`, license
  persisted (license_active/key/instance _v1); desktop has NO trial. main.dart `_Root`
  gates: desktop && !licensed -> ActivationScreen (activation_screen.dart: enter key ->
  activate -> unlock; "Buy" link via url_launcher; debug-only skip). revalidateStored() on
  startup revokes only on a definitive server "invalid" (offline keeps it = works offline).
  About dialog: desktop shows "Deactivate this device" (frees an activation) instead of the
  mobile dev toggle. Guide (mobile only): "Also on Windows" cross-promo link to the site.
  Added http + url_launcher deps. New strings translated es/ru/th (maps 481, 0 missing).
  VERIFIED: LS API end-to-end via curl with the real key (activate->deactivate clean);
  GUI activation flow is the user's on-device test. The GATED Windows build is deployed +
  repackaged to Downloads\SoundsGood-Windows.zip for the user to upload to Lemon Squeezy
  (replacing the un-gated file). Play Billing for the mobile $19.99 is still the only
  remaining launch-time wiring.
- DISTRIBUTION MODEL DECIDED (2026-06-17): TWO SEPARATE products, ~$40 for the pair.
  (1) PHONE on Google Play: free + $19.99 Android unlock via Play Billing (+ the 7-day
  auto trial). (2) DESKTOP (Windows) on Lemon Squeezy: PAY-ONLY, no free tier, unlocked
  by a LICENSE KEY (LS License API activate/validate, client-side, activation-limited so
  it can't be copied/shared). Kept separate on purpose to avoid Google Play's anti-steering
  rule (the Play app must NOT funnel users to an external purchase of the same unlock;
  promoting the *desktop* product — a different product/platform — is fine). Apple (Mac +
  iPhone) = "coming soon" (iPhone must be App Store; can't sell an APK-equivalent). User
  sets up: LS product w/ licensing enabled + activation limit + hosts the Windows file;
  Play Console product. WEBSITE: practicalpathpdfs.com/apps/sounds-good rebuilt for the
  two-product model + Apple coming soon (PracticalPath repo, src/pages/apps/sounds-good/
  index.astro; PLAY_URL/WINDOWS_URL placeholder constants -> show "Coming soon" until
  filled; committed locally, NOT yet deployed). STILL TO BUILD (app side, do together when
  LS licensing is enabled so it's verifiable with a real key): desktop license-activation
  gate (desktop becomes license-gated instead of always-full) + an in-app phone->desktop
  cross-promo link (url_launcher). "Buy phone -> get desktop free" (one purchase, both
  platforms) was considered but needs a Play<->site server bridge — deferred.
- FREE/PAID SPLIT + 7-DAY AUTO TRIAL (2026-06-17): defined the launch monetization.
  TRIAL: Entitlements gained trialStart (auto-set on first load), inTrial/trialEnded/
  trialDaysLeft; `isFull = purchased || desktop || inTrial`. Everyone gets a 7-day
  full-access trial that auto-starts on first launch and reverts to free; tracked
  locally (no accounts/server — Android auto-backup keeps the start time across most
  reinstalls; chosen deliberately to fit the no-tracking promise). FREE TIER: unlimited
  library/playlists/playback + EQ presets + volume to 5. PAID: 432/444 tuning, Space,
  Orbital, tone bed, manual EQ + saved/per-playlist settings, creator one-tap, volume
  6–11, tone layering, all Sleep scapes/bed, Composer, MP3 export. IMPL: My Music
  effects panel restructured to per-section Gated() (EQ presets + volume free; rest
  locked) — replaced the all-or-nothing _lockedMix. VolumeBar caps at 5 when !isFull
  (+ "Unlock 6–11" hint); volumeForEngine() clamps the engine push so a >5 value from
  the trial can't leak after expiry. Sleep/Playground/Tones already gated (kept). UX:
  first-run trial welcome dialog; drawer _TrialStatusTile (days left / Unlock);
  trial-aware upgrade sheet + refreshed feature bullets. TESTING: the About-dialog dev
  control now cycles TRIAL→FULL→FREE (Entitlements.devSet/devState) so the tiers are
  testable on-device (works in release). New strings translated es/ru/th (maps 472 each,
  0 missing). $19.99 Play Billing purchase wiring is still the launch-time step.
- FIRST-RUN LANGUAGE PICKER + LANGUAGE DROPDOWN (2026-06-17): (1) On first launch the app
  now shows a blocking language chooser (4 languages) BEFORE the disclaimer, so the
  disclaimer renders in the chosen language. home_page `_firstRunFlow()` (post-frame in
  initState): if prefs flag `language_chosen_v1` unset → `showLanguagePicker(firstRun:true)`
  (non-dismissible) → set flag → then `maybeShowFirstLaunchDisclaimer`. (2) The drawer's
  always-open 4-chip `_LanguagePicker` was replaced by `_LanguageTile` — a "Language"
  dropdown ListTile showing the current language; tap → `showLanguagePicker()` dialog (the
  same dialog, dismissible) → pick → setLocale → live-updates everything. `_kLanguages` =
  (code, nativeName) list; names stay in their own script. New l10n key 'Choose your
  language' (es/ru/th); 'Language' already existed. Also the drawer header wordmark/tagline
  now live-refresh (wrapped in ListenableBuilder) so language changes show instantly.
- FULL IN-APP TRANSLATION before launch (2026-06-17): audited every tr() literal vs the
  es/ru/th maps (tools/l10n_audit.py — extracts tr() keys incl. adjacent-concat literals,
  diffs against the maps). Found 57 English-fallback strings (the new guide step-by-step
  content + a few export/upgrade dialog words: Done/Quality/Share/Show/Name/Length/Sleep/
  etc.). Translated all into es/ru/th via 3 parallel subagents (consistent with existing
  terminology, kept binaural/EQ/3D/MP3/Hz/Solfeggio/Chakra/Delta..Gamma as-is, strictly
  experiential), merged with tools/l10n_merge.py (safe Dart escaping, skips duplicate
  keys). Maps now 439 keys each, in sync. The 1 remaining "missing" ('Unlock — $kFullPrice')
  is a false positive — at runtime it interpolates to 'Unlock — $19.99', which is already
  translated. analyze clean; spot-checked es/ru/th wording. Reusable tooling kept:
  tools/l10n_audit.py + l10n_merge.py (re-run audit after adding any new tr() string).
- LAUNCH CONTENT: in-app guide + selling points + store copy (2026-06-17): (1) Expanded
  the in-app "How to use" page (guide_page.dart) with a "Step by step: using each page"
  section — a new `_StepsCard` (numbered steps) per module (Playground, My Music,
  Solfeggio/Chakra, Sleep, Composer, Getting around). Folded the removed Voice page into
  the Composer entry. New strings are tr()-wrapped (English now; es/ru/th fall back until
  translated). (2) docs/help/user-guide.md = written manual mirroring the in-app guide.
  (3) docs/store/selling-points.md = the launch selling points (432 retune, real 3D space,
  "tiny amplifier"/volume-to-11, frequency playground, Composer ownership, privacy/no-ads,
  buy-once) with per-point AD HOOKS + taglines. (4) Refreshed docs/store/store-listing.md
  (EN+ES) leading with 432/3D/amplifier + "no ads ever". ALL strictly experiential (no
  health claims), per the cardinal rule. NEXT (user's stated goal): dynamic video/animated
  ADS built from selling-points.md (beyond the pin cards) — not yet done.
- ARTISTS GROUPED BY TOP FOLDER (2026-06-17, refinement): bands with album SUBfolders
  still split because grouping used the immediate folder (the album). Now the Artists
  view groups by the TOP folder under the music root (Music/<Band>/<Album> -> "<Band>"),
  for EVERYTHING — folder is the source of truth, fallback to albumArtist then artist.
  Native: queryAudio reads RELATIVE_PATH; `topFolder()` returns the first segment after
  the last recognized root container (mediaRoots set); returns null when files sit
  directly in a root (then tags decide) -> avoids an "everything = Music" trap. Dart
  `_folderName` uses t.folder (Android) or parses the path the same way (desktop);
  `_artistGroupKey` = folder ?? albumArtist ?? artist ?? Unknown. The compilation
  heuristic + 'Various Artists' bucket were removed (top-folder grouping handles comps
  AND nested-album bands in one rule). NEEDS A DEVICE RE-SCAN to populate the folder.
- ARTISTS GROUPED BY ALBUM ARTIST + FOLDER (2026-06-17): compilations were flooding
  the Artists list with every track's individual artist. The Artists view now groups
  by ALBUM ARTIST for normal bands (they consolidate, even across album subfolders),
  and — crucially — by the containing FOLDER for compilations (the user organizes
  music by folder, so the folder name is the source of truth). MusicTrack gained
  `albumArtist` + `folder`; MainActivity.queryAudio reads the "album_artist" column
  and BUCKET_DISPLAY_NAME (projection guarded — query falls back without them if a
  provider lacks them); media_store parses both. `_compilationFolders` = a folder
  crediting >=4 distinct (album)artists -> compilation; `_artistGroupKey` = folder
  name if it's a compilation folder, else albumArtist, else artist, else folder.
  `_folderName` = MediaStore bucket (Android) or parent-dir name (desktop). A normal
  band folder credits one artist so it's never flagged. Albums/Genres/Songs views
  unchanged. NEEDS A DEVICE RE-SCAN to populate folder/albumArtist (auto-runs on
  launch when audio permission is granted). (The earlier album-based heuristic +
  'Various Artists' bucket was replaced by the folder approach per user; the
  'Various Artists' l10n keys are now unused but harmless.) Threshold (>=4) tunable.
- SCAN BUTTON ON EVERY TAB (2026-06-17): after a fresh reinstall the app opens on the
  Playlists tab with an empty library, but the "Scan device for music" button lived ONLY
  inside the Songs tab (_libraryView) -> looked like there was no way to populate. Fixed:
  the top-of-list control block now shows, on EVERY tab, a full-width "Scan device for
  music" button on Android (and the existing Import files/folder buttons on desktop). The
  Songs-tab empty-state CTA is still there too.
- REMOVE TRACK FROM APP (2026-06-17): long-press (phone) / right-click (desktop) on any
  song row -> `_trackActions` bottom sheet (Add to playlist / Remove from app). "Remove
  from app" = `_removeTrackFromApp`: drops it from the library AND (for MediaStore tracks)
  adds the id to a persisted hidden set (HiddenTracksStore, key sg_hidden_tracks_v1) that
  `_scanDevice` + the initial library load now filter by, so a device re-scan can't bring
  it back. App-level only — does NOT delete the file from the device. Undo snackbar restores
  it (`_restoreHiddenTrack`). Wired on _songTile (songs/albums/artists/genres) and playlist
  rows. _hidden loaded BEFORE the first scan in initState. Replaced the old non-persistent
  `_deleteTrackById`. Trailing delete icon now also persists; in playlists the trailing icon
  still means "remove from playlist" (distinct from the menu's app-wide removal). es/ru/th added.
- DESKTOP ICON -> matches phone (2026-06-17): regenerated app_icon.ico from a WHITE
  tile with CURVED corners (tools/make_desktop_icon_master.py rounds icon_master.png at
  ~22% radius, transparent outside) for cross-platform consistency. make_ico_bmp.py now
  derives the 1bpp AND mask from alpha so the rounded/transparent corners render on every
  icon path. Shortcut repointed to a fresh-named lotus_white.ico (dodges the icon cache).

## Tech stack (decided)
- Flutter (Dart) for the app UI.
- A shared C++ audio/DSP core, called from Dart via FFI. All real-time audio lives here.
- Offline-first: all core features work on-device with no internet.

## The most important rule (never break this)
No health, medical, or treatment claims anywhere a user or app reviewer can read —
feature names, labels, presets, screenshots, and store text included.
Describe sounds by what they ARE, not what they supposedly DO. See spec section 9.

## Where the details live
- Full architecture, all modules, data models, compliance, and build order:
  @docs/sounds-good-architecture-and-handoff.md
- Supporting source docs (background context):
  docs/sound-app-project-brief.md, docs/sound-app-research-findings.md, docs/sound-app-store-compliance-guide.md
- Experience references (how each feature should feel) are HTML prototypes in docs/prototypes/.
  See docs/prototypes/README.md for the file → module map. Open the relevant one when
  building a module. They are references, NOT code to copy.

## How to work
- Build the shared C++ audio core first (spec section 4); it is the foundation everything reuses.
- Then follow the build order in spec section 10, one module at a time.
- Spec section 11 lists where the prototypes only approximate things — build the real versions.

## Project status (2026-06-07)
All planning docs and prototypes are present and authoritative. Nothing is stubbed.
- ✅ docs/sounds-good-architecture-and-handoff.md — master spec (build order §10, audio core §4, compliance §9, prototype-vs-native gaps §11). **Start here.**
- ✅ docs/sound-app-project-brief.md — original brief; origin of the §2.x module numbering and the two-tier pricing model.
- ✅ docs/sound-app-store-compliance-guide.md — Apple (Guideline 1.4.1) + Google health-content rules, word lists, disclaimer template.
- ✅ docs/sound-app-research-findings.md — the 7 research areas, evidence status + safe framing.
- ✅ docs/prototypes/ — all 6 experience prototypes (filenames match the spec's §2 index; see prototypes/README.md).

Note: the original source batch had its filenames scrambled relative to content; that has been
untangled. Prototype files are now named exactly as the architecture spec's §2 index references them.

## Gotchas (learned the hard way)
- **"Random occasional pops" on playback = the user's BLUETOOTH earbuds, NOT the app.** Confirmed
  2026-06-08: wired headphones = perfectly clean; BT = occasional pops. The audio engine is provably
  glitch-free (see `tests/click_test.cpp` offline scanner; and live-device telemetry showed 0 buffer
  underruns / 0.23ms render per 40ms even with all 12 cores saturated). Pops are introduced
  downstream in the BT wireless link (2.4GHz interference / SBC codec). Distinguish: STEADY
  machine-gun clicking = underruns (was fixed by the 160ms buffer); RANDOM occasional pops = BT.
  Don't chase BT pops as an engine bug. Temp diag instrumentation was added then removed once
  confirmed; `click_test` (offline discontinuity scanner) is kept as a regression test.
- **App opened then crashed after a few seconds on Windows (exit, no Dart error)** = the
  **Flutter Windows accessibility-bridge engine bug**. Symptoms: `[ERROR:...accessibility_bridge.cc]
  Failed to update ui::AXTree ... will not be in the tree and is not the new root`, then an
  ACCESS_VIOLATION (0xc0000005) / 0xc000041d in `flutter_windows.dll` at a fixed offset. It's a
  NATIVE crash (Dart FlutterError/runZonedGuarded/PlatformDispatcher handlers do NOT catch it — no
  crash log written), triggered when the OS accessibility/automation system queries the semantics
  tree a few seconds after the window appears. Fine under `flutter run` (debugger timing differs),
  crashes as a standalone exe. **Fix:** wrap the shell in `ExcludeSemantics` **on Windows only**
  (`Platform.isWindows ? ExcludeSemantics(child: shell) : shell` in `home_page.dart`) — keeps full
  accessibility on Android/iOS for the stores. Revisit/remove when the bundled Flutter engine is
  upgraded past the fix. (Global Dart error logging was added to `main.dart` while diagnosing — it's
  harmless, keep it; writes to `getApplicationSupportDirectory()/sounds_good_crash.log`.)
- **Clicks/pops came BACK on the heavier modules (Voice/Music) but not simple tones** = the
  **DEBUG build** is too slow: bounds-checked vector access + per-sample biquads/gate underrun the
  audio callback. All engines already use the conservative 40ms x4 buffer. **Test audio in a RELEASE
  build** (`flutter build windows --release`) — it's optimized, click-free, and is what actually
  ships. Don't judge audio quality from `--debug`.
- **`vector subscript out of range` assert (MSVC vector:1931) in sg_audio_core_ffi.dll on Voice page
  with ambience ON** = VoiceEngine::renderBlock sized the bg scratch (`bgL_/bgR_`) only when `cbL_`
  was short, but renderInterleaved grows `cbL_` first, so bg buffers stayed empty -> OOB at `bgL_[i]`.
  Fix: size each scratch buffer on its own length. (SceneEngine was already correct via `ensureTemp`.)
  Lesson: when a renderInterleaved sizes one buffer then delegates to renderBlock, never key OTHER
  buffers' sizing off the first one.
- **Windows build fails at INSTALL step (MSB3073 / cmDone)** = the app exe is still running
  and locking `sounds_good.exe`. Kill `sounds_good` before `flutter build windows`.
- **Audio pops/clicks were buffer UNDERRUNS**, not gain steps. The real fix: a large device
  buffer in `AudioOutput::start()` (`ma_performance_profile_conservative`, periodSize 40ms ×4 ≈
  160ms) so the callback survives Flutter debug-build UI jank. Latency is irrelevant for tones.
  If clicks ever return, suspect underruns first (buffer / CPU load), not the DSP.
  - Also done (good hygiene, keep): gain smoothing (`SmoothedValue` ~8ms) + start/stop master
    fades (`beginFadeIn/Out`), and the UI computes readouts in Dart instead of per-frame FFI
    calls (less lock contention with the audio thread). Waveform/mode switch mid-play isn't
    crossfaded yet — minor transient TODO.

## Code layout
- `native/audio_core/` — the shared C++ DSP core (spec §4). **Build/verify: see its README.md.**
  - `include/sg/`, `src/` — the engine; `verify/verify_core.py` — numpy reference (runs with no compiler).
- `app/` — Flutter app (not scaffolded yet; needs the Flutter SDK).

## Build progress (per spec §10)
- ✅ **Step 1: shared C++ audio core — BUILT, COMPILED, AND VERIFIED.** Oscillators, binaural +
  isochronic generators, tuning/cents math, volume 1..11, master soft limiter, and the C ABI for
  Dart FFI. Two layers of proof:
  - `verify/verify_core.py` (numpy reference) — 15/15 pass.
  - Compiled MSVC build (`build_and_test.ps1`) — native test 13/13 pass, and `verify/verify_wav.py`
    confirms the compiled C++ output matches the numpy reference 5/5. Artifacts in `build/`:
    `sg_audio_core.lib`, `sg_audio_core_ffi.dll` (the FFI lib), `render_wav.exe`.
  - Still to add to the core: gapless scheduling/sequencer, true time-stretch pitch shift
    (SoundTouch), parametric EQ, Vinyl effects bus.
- ✅ **Spatial / "8D" layer (§5.8) — toggleable, in the core.** `Spatializer` (include/sg +
  src/Spatializer.cpp): binaural orbit. **v2 (2026-06-08, after user feedback):** continuous per-ear
  ITD + ILD (no front/back branch → seamless wrap, fixed the audible back "cutoff"); front/back
  brightness cue (rear duller via cos(az)) so motion reads circular not just L↔R; **mid/side** —
  orbits the mono image but keeps the stereo side for width/fullness. Click-free wet/dry; exact
  passthrough off. C ABI `sg_set_spatial`/`sg_set_spatial_movement`. Verified: passthrough-off + ILD
  asymmetry + orbit demo WAV. STILL not measured HRTF — true "inside the music" + above/below is the
  deferred HRTF pass (SOFA/Steam Audio). Pure tones (Playground binaural) comb through the ITD; best
  on broadband music.
- ✅ **App ↔ native bridge: BUILT AND VERIFIED AT RUNTIME.** `app/` (Flutter, Android+Windows).
  Native core wired into both the Windows runner (`app/windows/CMakeLists.txt`) and Android Gradle
  (`app/android/app/build.gradle.kts` + `app/android/app/src/main/cpp/CMakeLists.txt`), built from
  `native/audio_core` (no source copy). Dart FFI bindings in `app/lib/audio/sg_audio_ffi.dart`.
  - Windows build (`flutter build windows --debug`) succeeds; `sg_audio_core_ffi.dll` is bundled
    next to `sounds_good.exe`.
  - Runtime FFI proof: `app/tool/ffi_smoke.dart` loads the real DLL on the Dart VM — **7/7 pass**
    (195/205 Hz, 10 Hz beat, exact cents, non-silent stereo render).
- ✅ **Real-time audio OUTPUT works.** `native/audio_core` now has `AudioOutput` (include/sg +
  src/AudioOutput.cpp) driving the device via **miniaudio** (third_party/miniaudio, v0.11.25; WASAPI
  on Windows, AAudio/OpenSL on Android, CoreAudio on Apple). C ABI gained `sg_start/sg_stop/
  sg_is_playing`; params are mutex-guarded against the audio callback. Verified on Windows by
  `tests/play_test.cpp` (device opened + played, exit 0).
- ✅ **Frequency Playground — §5.1 COMPLETE** (`app/lib/modules/playground/`): Play/Stop, binaural/
  isochronic, carrier/beat, **waveform select (sine/tri/sqr/saw)**, **per-channel L/R level**, master
  volume 1–11, live L/center-beat/R readouts + band label, **curated starting-point presets**, and
  **save/name/delete custom presets persisted on-device** (shared_preferences; `PresetStore`, interim
  ahead of the §6 DB). App now structured per spec (`lib/modules/<module>/`, `lib/audio/`).
  `flutter analyze` clean; `flutter test` 6/6. Runs on Windows with live audio.
- ✅ **Android APK builds** (`flutter build apk --debug`, 140 MB) with `libsg_audio_core_ffi.so`
  embedded for arm64-v8a, armeabi-v7a, x86_64. `flutter doctor` green (SDK 36, NDK, Windows, devices).
## Deferred / TODO (decided 2026-06-08)
- **Full 3D spatial (above/below/all-around)** = deferred to a dedicated pass AFTER Module 2.4.
  The current `Spatializer` is horizontal-only by design (ITD/ILD cue L-R only). True full-sphere
  needs **HRTF** (per-direction pinna filtering) — plan: SOFA dataset + convolution in our core,
  or Steam Audio. Don't try to fake elevation with delay/level; it requires spectral cues.
- **Spatial is a music/soundscape feature, not for binaural beats.** A pure tone through the
  spatializer's ITD delay combs (timbre/beat wobble). Broadband music is fine. TODO: grey-out/hint
  Spatial when in binaural mode so the combo isn't confusing.
- Verify audio on a physical Android device (only host-verified so far).

## Module 2.4 — Tune Your Own Music (spec §5.4) — IN PROGRESS
- ✅ **Pitch-shift core: DONE + VERIFIED.** `PitchShifter` (include/sg + src/PitchShifter.cpp),
  pimpl over **Signalsmith Stretch (MIT)** in `third_party/signalsmith-stretch` + `third_party/
  signalsmith-linear`. `setTuning(432/440/444)`, `setCents`, `setFactor`; backend swappable behind
  the wrapper. Verified (render_wav + verify_wav.py): 440→432.0 Hz exact; octave-up keeps the 4 Hz
  tremolo at 4.00 Hz and preserves length → **true time-stretch, not resampling.** Built into the
  host static lib (compiles with MSVC). NOT yet added to the Android cpp/CMakeLists or wired into a
  live signal path — that comes with the player.
- ✅ **Parametric EQ: DONE + VERIFIED.** `ParametricEq` + `Biquad` (RBJ cookbook) in `include/sg/Eq.h`
  + `src/Eq.cpp`: 6 bands (60 LS / 200 / 600 / 2k / 6k peaking / 12k HS), stereo, 0 dB = exact
  passthrough. Verified via render_wav RMS-response checks: +12 dB @2k → 3.981× (theory 3.981),
  100 Hz untouched (1.005×), low-shelf +6 dB lifts 40 Hz. In host static lib; not in Android build /
  live path yet (added with the player).
- ✅ **File player core: DONE + VERIFIED.** `FilePlayer` (include/sg/FilePlayer.h + src/FilePlayer.cpp):
  decodes WAV/MP3/FLAC via miniaudio (MA_NO_DECODING removed), plays through
  decode → PitchShifter → EQ → Spatializer → +binaural tone bed → master/limiter, with its own
  device (40ms×4 buffer), play/pause/seek. C ABI `sg_music_*` (separate `sg_music` handle, incl.
  `sg_music_render_offline` for tests). FilePlayer.cpp added to the FFI lib. Verified end-to-end via
  `tests/file_player_test.cpp` + verify_wav.py: decoded a 440 WAV, tuned to 432.0 Hz, non-silent.
  Not yet in the Android cpp/CMakeLists (add with the UI build).
- ✅ **Music UI: DONE — Module 2.4 COMPLETE.** `SgMusicEngine` FFI (`lib/audio/sg_music_ffi.dart`)
  + `TunePage` (`lib/modules/tune/tune_page.dart`): import via `file_picker` (mp3/wav/flac),
  transport (play/pause/seek + position timer), tuning 432/440/444 + fine cents + A/B-to-440, 6-band
  EQ sliders, tone-bed (use-case + level), spatial toggle, volume, compliance disclaimer. App now has
  bottom-nav (`lib/home_page.dart`, IndexedStack) between Playground + Tune Music. Android CMake
  updated with PitchShifter/Eq/FilePlayer + signalsmith includes. Runs on Windows.
  - File import uses **`file_selector`** (Flutter first-party): `openFile(acceptedTypeGroups:[XTypeGroup(extensions:['mp3','wav','flac'])])` → `XFile.path`/`.name`. (Avoid `file_picker` — v11.0.2's Android plugin breaks the build: GeneratedPluginRegistrant references a missing `com.mr.flutter.plugin.filepicker.FilePickerPlugin`. Windows-only it works, but the APK Java compile fails.)
  - ✅ Both **Windows app and Android APK build** with the full player (APK has the .so for all 3 ABIs).
  - **Tune UI refinements (2026-06-08, user feedback):** removed the cents fine-tune slider and the
    A/B-to-440 toggle (reference tuning 432/440/444 only). Added **EQ presets**: built-in (Flat/Bass/
    Rock/Vocal/Bright/Warm, `lib/modules/tune/eq_preset.dart`) + user-saved custom presets persisted
    via shared_preferences (`EqPresetStore`, key sg_eq_presets_v1). (native setCents still exists, just
    not exposed.)

- ✅ **Shared tone-player component** (`lib/modules/tones/tone_player.dart`): `TonePlayer`
  (ChangeNotifier over SgAudioEngine — toggle/stop/volume/overlay/warm/timer) + `ToneControls`
  widget. Reused by BOTH the Solfeggio and Chakra modules (spec said "build the player once"). The
  Solfeggio page was refactored onto it.
- ✅ **Chakra Tones module — DONE (v1).** Spec: `docs/sounds-good-chakra-module.md`. Vertical
  body-ordered column (Crown top → Root bottom), traditional colors, 7 tones (= 7 of the 9 Solfeggio
  freqs), `lib/modules/chakra/`. Reuses the shared TonePlayer (no new DSP). Claim-free copy from
  spec §2/§4 (no balance/unblock/organ/medical wording). 4th bottom-nav tab. Same deferrals as
  Solfeggio (bed / sequence / paywall).
- ✅ **Solfeggio Tones module — DONE (v1).** Spec: `docs/sounds-good-solfeggio-module.md`. Tap-and-play
  grid of 9 tones (`lib/modules/solfeggio/`), reuses `SgAudioEngine` (binaural, beat=0 = pure sine;
  beat=6 for the optional overlay; warm = triangle), fade in/out via play/stop, volume, auto-stop
  timer, per-card info sheets, About + disclaimer. Third bottom-nav tab. Claim-free copy straight from
  the spec's §2/§4 tables. No new DSP. DEFERRED per plan: soundscape bed (needs the not-yet-built
  soundscape library), sequence builder (fast follow), real paywall gating (needs IAP/§8 — everything
  available for now).

- ✅ **Sleep / Drift module (§5.6) — DONE (v1).** New core DSP: `Soundscape` (rain/ocean/drone,
  procedural, stereo, one-pole filtered noise + drone sines; include/sg/Soundscape.h + src) and
  `DriftEngine` (soundscape + delta binaural bed + master with **slow sleep-taper** + own device;
  include/sg/DriftEngine.h + src). C ABI `sg_drift_*`. Verified: `tests/drift_test.cpp` renders all
  3 scapes + bed non-silent (rain/ocean/drone peaks ~0.27–0.30). Dart `SgDriftEngine`
  (`lib/audio/sg_drift_ffi.dart`) + `DriftPage` (`lib/modules/drift/`): soundscape picker, delta bed,
  volume, Begin/Stop, sleep timer with taper + countdown, disclaimer. 5th nav tab. Android CMake
  updated (Soundscape.cpp + DriftEngine.cpp). **This builds the soundscape generator** — can now back-
  fill the deferred "soundscape bed" in Solfeggio/Chakra if wanted. Deferred: screen-dim overlay.

- ✅ **Voice recorder (§5.7) — DONE.** `VoiceEngine` (mic capture → mono take → rumble HP ~85Hz →
  noise gate → 5-band voice EQ → voice gain → + Soundscape bed → master/limiter), verified
  (rumble 30Hz→0.34x, voice EQ +12@3k). Dart `SgVoiceEngine` + `VoicePage` (`lib/modules/voice/`):
  record (mic permission via `permission_handler`; Android `RECORD_AUDIO` in manifest), on-device
  **take library** (save/name/delete; WAV files in app docs dir via `path_provider`, indexed in
  prefs — `VoiceTakeStore`), clean-up (rumble/gate+depth), voice-EQ **presets** (Natural/De-tinny/
  Warm/Radio/Close), **Solfeggio/Chakra tone layer** under the voice, loop, Play-mix, volume,
  privacy + disclaimer. 6th nav tab. VoiceEngine.cpp in Android CMake. **Both Windows + APK green.**
  - Revised per user (2026-06-08): recordings **auto-normalize** on stop (quiet mics → healthy level,
    gain capped); **removed** sleep timer + background soundscape (those go in the Sleep/meditation
    creator); added the tone layer. Recording level only confirmable by actually recording on a device.
  - Mic capture only smoke-verified (real recording needs a device/voice).
- ✅ **Navigation = drawer (2026-06-08).** `home_page.dart` now uses a `NavigationDrawer` (hamburger)
  grouped by purpose (Create & explore / Tones / Relax & create) over an IndexedStack — replaced the
  cramped 6-tab bottom bar so it scales to the remaining modules. Add new modules as a
  `NavigationDrawerDestination` + a page in `_pages` (order must match).

- ✅ **Sleep screen is now a user-mixable bed (DONE, user request 2026-06-08).** DriftEngine gained a
  configurable binaural bed (`setBed(on, beat, level)` — UI: Delta/Theta/Alpha chips + level) and a
  Solfeggio/Chakra **tone layer** (`setTone(hz, level)` — Oscillator + smoothed gain; UI: set picker
  + dropdown of kSolfeggioTones/kChakraTones + level). Mix = soundscape + binaural bed + tone, each
  with its own level. Bed on/off via smoothed channel gains (no click). C ABI `sg_drift_set_bed`
  (now 4-arg) + `sg_drift_set_tone`.

## Requested enhancements still queued
- **Meditation composer (§5.12, future): Solfeggio/Chakra tones as overlay layers** — when that
  module is built, expose the tone sets as mixable sources alongside voice/music/soundscape.

## Music library + playlists (§5.9) — IN PROGRESS
- ✅ **Vinyl effect: DONE + VERIFIED.** `VinylFx` (include/sg/VinylFx.h + src/VinylFx.cpp): warmth
  tilt (low-shelf +/high-shelf −) + high rolloff (one-pole ~12k) + surface crackle/hiss + wow/flutter
  (modulated fractional delay); wet/dry smoothed, off = exact passthrough. In static core lib;
  integrated into FilePlayer (after EQ, before spatial); C ABI `sg_music_set_vinyl(on, amount)`;
  Android CMake updated. Verified (render_wav): off=passthrough, 10k rolled off (0.48x), crackle
  present. (Reverb from spec deferred.)
- ✅ **Music Library v1 — DONE.** `lib/modules/music/` (music_library.dart = MusicTrack + store via
  shared_preferences; music_page.dart) + Dart `setVinyl`. Multi-import (file_selector `openFiles`),
  persisted track list, transport (prev/play/next/seek) with **auto-advance** on track end, and a
  "Tune & effects" ExpansionTile applying the full bus (tuning 432/440/444, EQ presets, vinyl,
  spatial, tone bed, volume) via FilePlayer. 7th module; in the drawer ("Create & explore"). Both
  Windows builds; APK not re-verified this round (pure Dart + already-wired native — low risk).
- ✅ **Playlists — DONE.** `MusicPlaylist` + `MusicPlaylistStore` (music_library.dart, prefs key
  sg_music_playlists_v1). music_page has a Library/Playlists SegmentedButton; playback uses a `_queue`
  (library order or a playlist's tracks). Library: import/play/add-to-playlist (bottom sheet)/delete.
  Playlists: create, expand to show tracks, play-all, remove track, delete. **Module 2.9 complete.**
  Deferred only: playlist reorder, tag auto-read (filenames used).
- ✅ **Meditation composer (§5.12) — v1 DONE.** Native `SceneEngine` (include/sg/SceneEngine.h +
  src/SceneEngine.cpp): multi-layer mixer, each layer a tone / soundscape / decoded file, per-layer
  smoothed level, add/remove/clear by id, master + limiter + device. C ABI `sg_scene_*`. Verified
  (scene_test + verify_wav: layer add/remove/clear, tone+soundscape+file mix non-silent, tone layer
  440). Dart `SgSceneEngine` + `ComposerPage` (`lib/modules/composer/`): add Tone (Solfeggio/Chakra)
  / Ambience / Audio-file layers, per-layer level slider + remove, master Play/volume. 8th module
  (drawer). Both Windows + (Android CMake has SceneEngine.cpp; APK not re-verified this round).
  - **v1 is a simultaneous layered mixer.** Future enhancements (the full §5.12): timeline scheduling
    (per-layer startAt/fade/clips, scrubbable playhead), save/name scenes, per-layer spatial position.

## "EVERY SECTION = LAYER -> MIX -> SAVE/SHARE" BATCH (requested 2026-06-08)
User vision: make every section a simple studio to mix/compile sounds, then SAVE/DOWNLOAD to phone
storage + share/sell. Items:
1. **Binaural beat layer in Composer — DONE (2026-06-08).** SceneEngine LType `Binaural` + `BinauralGenerator
   bin` per layer; `addBinaural(carrier,beat,level)` + `setLayerBinaural`. Renders STEREO directly (NOT
   through the mono 3D placer — binaural is already a two-ear effect; binaural layers have no 3D controls,
   `_Layer.canSpatialize=false`). C ABI `sg_scene_add_binaural`/`sg_scene_set_layer_binaural`; Dart
   `addBinaural`/`setLayerBinaural`. Composer UI: "Binaural" add button -> sheet (carrier 80-400Hz + beat
   0.5-40Hz sliders + brainwave preset chips Delta/Theta/Alpha/Beta/Gamma). scene_test verifies L!=R.
2. **Binaural beat option in Voice — DONE (2026-06-08).** VoiceEngine got a `BinauralGenerator bin_` bed
   (binOn_/binLevel_), rendered stereo pre-master after the bg mix. `setBinaural(carrier,beat,level)` (level<=0
   off). C ABI `sg_voice_set_binaural`; Dart `SgVoiceEngine.setBinaural`. Voice page: "Binaural beat" toggle +
   carrier/beat sliders + Delta/Theta/Alpha/Beta/Gamma chips + level (sits alongside the Solfeggio/Chakra tone
   layer; both can run at once).
3. **File-drop in Sleep/Drift AND Voice — DONE (2026-06-08).**
   - VOICE: reused existing `sg_voice_load_file`; added "Load an audio file instead" button (file_selector)
     so a dropped track becomes the base played through the voice chain + overlays.
   - DRIFT: DriftEngine got a decoded-to-memory file layer (fileL_/fileR_, looped, smoothed fileGain_):
     `loadFile`/`setFileLevel`/`clearFile`; C ABI `sg_drift_load_file`/`sg_drift_set_file_level`/
     `sg_drift_clear_file`; Dart `loadFile`/`fileLevel`/`clearFile`. Also added a soundscape **None**
     option (setScape(-1) -> scapeOn_=false; Dart `setScapeNone()`) so users can "just run my track".
     Drift page: "Your own track" section (drop button / name + level + remove) + "None — just my track" chip.
4. **EXPORT everywhere (headline) — DONE (2026-06-08).** MP3 bounce of the configured mix.
   - ENCODER: vendored **`shine`** (LGPL MP3 encoder) at third_party/shine; built as `shine_mp3` static lib
     (host CMake + Android CMake). MSVC needs `project(... C CXX)` + a forced-include shim
     (third_party/shine_msvc_shim.h via `/FI`) to neutralize shine's GCC `__attribute__((unused))`. NDK
     clang needs neither. **LGPL note:** fine because shine is statically linked into our SHARED core lib
     (relink requirement satisfiable); same license as LAME. MP3 patents expired 2017.
   - `src/Mp3Export.cpp` (`writeMp3(path, sr, bitrate, totalFrames, renderCb)`): JOINT_STEREO, feeds
     shine_samples_per_pass blocks of int16 interleaved, flush, frame-sync verified in scene_test.
   - Each engine: `beginOffline()` (snap master full + reset playheads/filters) + `sampleRate()`. C ABI
     `sg_{scene,drift,voice}_export_mp3(path, seconds, bitrate)` — calls stop() then beginOffline() then
     writeMp3 looping renderBlock. Dart `exportMp3(path, seconds, {bitrateKbps})` on all 3 engines.
   - UI: shared `lib/export/export_flow.dart` `runExportFlow()` — name + length(1-60min) + quality
     (128/192/320) sheet -> save location (desktop = file_selector getSaveLocation; mobile = app docs dir)
     -> blocking render w/ "Rendering…" dialog -> snackbar w/ path + "Show" (reveal in folder, desktop).
     "Save mix to phone (MP3)" button in Composer, Voice, Sleep.
   - SHARE SHEET DONE (2026-06-08): `share_plus ^11` (resolved 11.1.0). After a successful export a
     `_SavedDialog` shows path + **Share** (SharePlus.instance.share(ShareParams(files:[XFile(path,
     mimeType:'audio/mpeg')]))) + **Show** (desktop reveal) + Done. `shareAudioFile()` in export_flow.dart
     is try/caught (some desktops don't support file share). Builds on Windows + Android.
   - REMAINING/follow-ups: Android public Downloads/Music via MediaStore (currently app docs dir — fine on
     Windows where user tests; the Share sheet covers getting files off-device meanwhile); export runs on
     main isolate (blocks UI briefly — offline render is fast, but could move to isolate for long renders).

## BLUETOOTH HARDENING (user 2026-06-08: "make BT earbuds work, kill the pops")
- Centralized output buffering in include/sg/AudioBuffer.h: `kOutPeriodMs=50`, `kOutPeriods=5` (~250ms,
  up from 40x4=160ms). All 5 device engines (AudioOutput, FilePlayer, DriftEngine, VoiceEngine,
  SceneEngine) now use these constants — bigger cushion vs BT's higher-latency path. Tune in one place.
- HONEST LIMITS: earlier diagnosis (see BT gotcha) showed the engine is underrun-free; "random occasional
  pops" on BT are usually the WIRELESS LINK (2.4GHz interference / SBC codec / packet loss), NOT fixable
  app-side. Bigger buffer fixes UNDERRUN pops; can't fix link dropouts. Possible further steps if pops
  persist ON BT specifically: (1) let miniaudio use the device's NATIVE sample rate (we force 48000; BT
  A2DP is often 44100 -> extra resample) — needs engines at variable SR (bigger change); (2) re-add the
  temp xrun telemetry (was removed) and have user reproduce on their BT device to MEASURE; (3) BT mic/HFP:
  Voice recording opens a capture device -> Windows/Android may flip BT earbuds to low-quality HFP "call
  mode" (mono + pops). That's a recording-only artifact, inherent to BT; note in UI if it bites.

## COMPLIANCE PASS + DISCLAIMER (2026-06-08)
- AUDITED all on-screen text vs the cardinal no-health-claims rule (grep heal/cure/treat/therap/anxiety/
  depress/pain/immune/DNA/disease/detox/diagnos/clinical/proven/miracle/boost/insomnia/etc). RESULT CLEAN:
  every hit was negation/disclaimer text or attributed heritage ("traditionally nicknamed", the real book
  title "Healing Codes for the Biological Apocalypse"). Solfeggio/Chakra data already claim-free + tradition-
  attributed (labels = theme words; notes = "in the tradition, associated with..."; no organ/condition
  mapping; per-section disclaimers). No copy changes needed.
- ADDED required first-launch disclaimer: lib/disclaimer.dart (original wording, spec §9): entertainment-
  only / not a medical device / no diagnose-treat-cure-prevent / tradition names are heritage not effects /
  comfortable volume / binaural=headphones / epilepsy-seizure-pregnancy-pacemaker consult-a-pro / historical
  freq = reference. `maybeShowFirstLaunchDisclaimer` (shared_preferences key disclaimer_ack_v1, blocking,
  must "I understand") called from home_page initState post-frame; ALSO always available via an AppBar
  info-icon ("About & safety") -> showDisclaimerDialog. Built + analyzer clean.
- STILL TODO for store: per-section frequency notices already exist (Playground/Drift/Voice/Solfeggio/
  Chakra/Composer have disclaimers); store listing copy + privacy labels + screenshots must also be claim-
  free at submission. Tune/Music have no explicit medical disclaimer but make no claims (just user's own
  music + tone bed) — fine; the global disclaimer covers them.

## SMALL UI/SOUND CHANGES (user, 2026-06-08)
- "Schumann · 7.83 Hz" binaural preset added to Playground curated presets (preset.dart), Composer binaural
  sheet chips, and Voice binaural chips. carrier = **203.915** (NOT 200) + beat 7.83 so the EARS land on
  exactly 200.0 L / 207.83 R (carrier is the CENTER: left=carrier-beat/2). Composer/Voice brainwave chips
  changed from (label,beat) to (label,CARRIER,beat) — they now set carrier too (matching playground:
  Delta110/Theta170/Alpha200/Beta240/Gamma300), so each chip is a complete preset.
- Playground: removed the waveform selector (always sine now; _waveform field kept = sine for presets).
- Solfeggio/Chakra: removed "Warmer character" switch from shared ToneControls (always sine; warm field
  default false kept).
- Playground MODE SELECTOR REMOVED entirely (user 2026-06-08) — always binaural now. Dropped the Binaural/
  Steady-tone SegmentedButton; `_mode` is now `final SgMode.binaural`; readout/sliders/desc are binaural-only
  (no more isBinaural branching); _loadPreset no longer sets mode. (Earlier this session the old "Isochronic"
  was made a flat steady tone via IsochronicGenerator::render no longer gating + verify_wav "flat envelope"
  check — that engine change stays, but the mode is no longer user-selectable.)

## MUSIC "SPATIAL" -> CLEAN "SPACE" (user feedback 2026-06-08)
The old `Spatializer` (ITD orbit panner) on FINISHED STEREO MUSIC (Tune + Music Library, via FilePlayer)
sounded bad: underwater/blurred (comb from delayed copy), dim (head-shadow LP), and pitch-wobble/"slows
down" (moving delay line = Doppler) — inherent to that technique on broadband stereo. User chose: REPLACE
with a clean "Space". FilePlayer now uses `Reverb` (room) + gentle mid/side WIDENING instead of Spatializer
(removed from FilePlayer; Spatializer still used by AudioCore playground tones — fine there). API names kept
(`setSpatial`=on/off, `setSpatialMovement`=Space amount 0..1) to avoid FFI churn; reverb wet = amt*0.55,
width = 1+amt*0.5. UI relabeled "Spatial · 8D" -> "Space · room & width" in tune_page + music_page. The
real 3D point-source HRTF stays in the Meditation Composer (correct tool there).

## SPATIAL RESEARCH + PIVOT TO REAL HRTF (2026-06-08)
User tested the parametric Spatializer3D: front/back STILL reads as "side to side" even after the
muffle-behind cue; asked for deeper research. FINDINGS (web research, sources in chat):
- Parametric ITD/ILD + EQ CANNOT resolve front/back or elevation — that REQUIRES the pinna SPECTRAL
  cues captured only by measured **HRTF** (head-related transfer functions). This is a known hard limit;
  left/right is the only axis parametric nails. So the current Spatializer3D is a dead end for true 3D.
- Real fix = **HRTF convolution**: convolve each mono source with L/R head-related impulse responses for
  its direction (azimuth+elevation). Captures the spectral fingerprint -> real front/back/up/down +
  externalization. Naive interpolation that blurs spectral notches reintroduces front/back confusion.
- RECOMMENDED LIB: **Steam Audio (Valve)** — Apache-2.0 (free commercial), C API, ALL our platforms
  (Win/Android/iOS/macOS/Linux), ships PREBUILT binaries, very low CPU ("hundreds of sources on mobile").
  Core call: `iplBinauralEffectApply(effect, params{ IPLVector3 direction, interpolation }, monoIn, stereoOut)`;
  nearest or bilinear HRTF interpolation. Replaces Spatializer3D's role per composer layer.
  Alternatives: roll our own (MIT KEMAR/SOFA via libmysofa + own partitioned convolution — smaller but
  lots of easy-to-get-wrong DSP, esp. interpolation); both keep our "constant loudness w/ distance" by
  NOT using the lib's distance attenuation (direction-only HRTF + our air-absorption LP for distance).
- Caveats to set expectations: generic (non-individualized) HRTF still has SOME residual front/back
  confusion for some listeners (individual ears differ); head-tracking (device sensors, future) is the
  biggest further improvement. Steam Audio's generic HRTF is well-tuned and far beyond parametric.
- INTEGRATION COST: vendor Steam Audio prebuilt libs per platform (host CMake link phonon; Android
  libphonon.so per ABI; iOS framework), rewire SceneEngine per-layer spatial path mono->binaural via
  IPLBinauralEffect, build both platforms. Meaningful but bounded. (User approved.)

## HRTF INTEGRATION — WINDOWS + ANDROID DONE (2026-06-08)
- Vendored Steam Audio 4.8.1 (Apache-2.0) at third_party/steamaudio (include + lib/windows-x64 +
  lib/android-{armv7,armv8,x64}). phonon.dll ~50MB; .so's ~18-20MB each.
- `HrtfSpatializer` (include/sg/HrtfSpatializer.h phonon-FREE pimpl + src/HrtfSpatializer.cpp): wraps
  IPLBinauralEffect. Shared global IPLContext+IPLHRTF (DEFAULT, volume 1.0), lazily created. Per source:
  binaural effect + iplAudioBufferAllocate'd in(1ch)/out(2ch). Fixed-frame (512) FIFO adapter (device
  gives variable block sizes). Direction from az/el (right-handed: +x right, +y up, -z front). Distance =
  our air-absorption one-pole (constant loudness kept). interpolation=BILINEAR, spatialBlend=1.
  GOTCHA (cost 2 crashes): (1) SA buffers MUST be iplAudioBufferAllocate'd (alignment) else AVX access-
  violation; (2) HrtfSpatializer owns a raw handle -> MUST be move-only with a real move ctor/assign
  (Layers live in a std::vector that relocates -> default shallow-move double-freed -> heap corruption).
- SceneEngine: Layer.spat (Spatializer3D) -> Layer.hrtf (HrtfSpatializer). Spatializer3D now UNUSED by the
  app (kept only for spatial3d_test; deletable later).
- EXTERNALIZATION (user feedback 2026-06-08 "doesn't feel 3D yet / far still loud"): HRTF alone is
  anechoic -> feels in-head + distance unconvincing. Added a shared **room reverb** (Reverb.h/.cpp,
  compact Freeverb, in static lib) on the 3D bus: each spatial layer sends mono to `revSend_` with a
  distance-based send (Layer.revSend = 0.08 + 0.42*distNorm, far=roomier), reverb mixed in before master.
  Also re-added a GENTLE direct-sound distance taper in HrtfSpatializer (distGain_ 1.0 near -> 0.6 far) —
  orbiting at fixed distance unaffected, only in/out changes. reverb_.reset() in beginOffline.
- AUTO-ORBIT ("8D", 2026-06-08): composer per-layer `orbit`/`orbitSpeed`; Dart Timer.periodic(50ms)
  `_tickOrbit` drives LIVE (advances azDeg -> _pushPos + setState, dot animates). UI = "Auto-orbit" switch +
  SLOW..FAST slider in selected-dot panel. NOW BAKES INTO EXPORT: SceneEngine Layer stores az/el/dist +
  orbit/orbitRate; `setLayerOrbit(id,on,revs)` (C ABI sg_scene_set_layer_orbit, Dart setLayerOrbit); engine
  self-advances orbit in renderBlock ONLY when `offline_` (set in beginOffline, cleared in start) so live
  stays UI-driven (no double-advance) and export self-drives.
- INSTRUMENT PALETTE (2026-06-08): synthesized built-in instruments so users can play immediately (spec
  §5.12). NATIVE `Element` (include/sg/Element.h + src/Element.cpp, in static lib): one parametric voice,
  8 presets (Element::Kind 0..7 = Heartbeat, SoftDrum, Flute, Bell, WindChimes, SingingBowl, Harp,
  WoodBlock) — partials + AD env + retrigger/jitter + vibrato + breath noise + pitch-drop + pentatonic
  pick; sustained vs struck. SceneEngine LType `Elem`; Layer.elem; addElement(kind,level); renderBlock
  Elem case (mono -> 3D or stereo, like Tone). C ABI sg_scene_add_element; Dart addElement. Element.cpp in
  host + Android cmake. COMPOSER UI: prominent "Instruments ▾" button -> bottom sheet PALETTE (the 8
  generics + "Add your own sound…" file picker); tap to add to mix, X to remove from palette. Palette is
  SESSION state (`_palette`, resets to _defaultPalette() on New) — NOT persisted. "New" button (clears
  layers + resets palette/space/volume, confirm if non-empty). Element layers serialize in scenes
  (kind='element', params{element:kind}) -> recreate via addElement. _elementIcon(k) maps kind->icon.
- COMPOSER POLISH BATCH (2026-06-08): (a) orbit-in-export ^. (b) QUICK-PLACE chips (Front/Behind/Left/
  Right/Above/Ear level) in selected-dot panel -> _quickPlace sets azDeg/elDeg + _pushPos. (c) SCENE
  SAVE/LOAD: composer_scene.dart (ComposerScene + ComposerSceneStore, shared_preferences key
  composer_scenes_v1). _Layer now carries `kind`('tone'|'binaural'|'ambience'|'file') + `params` (set in
  add flows) so layers recreate on load via addTone/addBinaural/addSoundscape/addFile (file skipped if path
  gone). Save dialog + "Load (n)" bottom sheet (load/delete). Saves layers+positions+orbit+levels+space+
  volume. SOLVES the "composer forgets on launch" annoyance. (d) STAGE VISUALS (spatial_stage.dart): center
  radial glow, dot size+alpha by distance (near big/bright, far small/dim), selected-dot glow halo.
- POLISH (user "much better, fine-tune & polish" 2026-06-08): Reverb got an ~18ms PRE-DELAY (dry transient
  lands before the room = more depth/clarity), defaults nudged to roomSize 0.76 / damp 0.5. Added a user
  "Space" control: SceneEngine.setReverbAmount (0..2, scales wet) -> C ABI sg_scene_set_reverb -> Dart
  `reverbAmount` setter -> composer "SPACE" slider in the 3D stage section (dry .. room .. roomy, default 1.0).
- Host CMake: add HrtfSpatializer.cpp, include steamaudio/include, link windows-x64/phonon.lib, POST_BUILD
  copy phonon.dll next to ffi dll (tests need it). App windows/CMakeLists.txt: phonon.dll in
  PLUGIN_BUNDLED_LIBRARIES. Verified Windows release builds + runs (HRTF active); native suite green.
- ANDROID DONE (2026-06-08): app/android/.../cpp/CMakeLists.txt compiles HrtfSpatializer.cpp + Reverb.cpp,
  includes steamaudio/include, IMPORTED phonon per ${ANDROID_ABI} from src/main/jniLibs/<abi>/libphonon.so.
  Placed libphonon.so in jniLibs/{arm64-v8a<-armv8, armeabi-v7a<-armv7, x86_64<-x64} (gradle abiFilters
  already = those 3). APK builds; verified lib{phonon,sg_audio_core_ffi}.so packaged for all 3 ABIs
  (~7MB compressed phonon each). NOT yet run on a physical phone. iOS later (needs Mac; SA ships an ios
  framework — add to Runner, no jniLibs equivalent).

## 3D SPATIAL SOUND SYSTEM — IN PROGRESS (started 2026-06-08, user's priority feature)
Goal: meditation composer where each element is positioned anywhere on a full SPHERE around the head
(azimuth + elevation + distance), top-down draggable-head UI + a height control for elevation.
- **Phase 1 DONE: `Spatializer3D`** (include/sg/Spatializer3D.h + src/Spatializer3D.cpp). Per-source
  MONO->binaural placer. Parametric model (NOT measured HRTF — chosen for phone CPU + no data files;
  upgradeable behind same interface per spec §11): azimuth = ITD delay + ILD + far-ear head-shadow LP;
  ALL brightness cues now via ONE smooth per-ear one-pole low-pass (NOT a biquad shelf — recomputing
  biquad coeffs while dragging caused a crackle/pop; user feedback 2026-06-08, fixed): far=duller (air),
  BEHIND strongly muffled vs front-open (brightMul=1-0.80*backness — THE front/back cue; ITD/ILD are
  symmetric front-to-back so without this it's "side to side"), below duller (1-0.70*belowness), far-ear
  head-shadow. No high-shelf/Biquad in Spatializer3D anymore;
  distance = air-absorption LP ONLY (far=duller), **NO loudness change** (user feedback 2026-06-08: a
  source must stay equally loud as it moves in/out; distance read via tone, not volume — distGain removed).
  Block-rate geometry smoothing + per-sample interp = click-free
  drags. `setPosition(az,el,dist)` az 0=front +right, el +pi/2=above, dist 1=ref. Tests: tests/
  spatial3d_test.cpp (L/R, above>below brightness 4.6x, near>far, orbit click-free) — ALL PASS, in
  build_and_test.ps1. NOTE: this is separate from the existing `Spatializer` (the music/tune ORBIT
  panner) — don't confuse them; Spatializer3D is the composer's per-element placer.
- **Phase 2 DONE (2026-06-08): SceneEngine integration.** Each Layer has a `Spatializer3D spat` +
  `bool spatial`. renderBlock: spatial layers render to mono `tmpM_` (tone=osc; scape/file summed to
  mono) then `spat.process(...,add=true)` into the L/R mix; non-spatial layers sum as before. C ABI
  `sg_scene_set_layer_position(id,az,el,dist)` (turns spatial on) + `sg_scene_set_layer_spatial(id,on)`.
  Dart `SgSceneEngine.setLayerPosition/setLayerSpatial`. Spatializer3D.cpp added to host + Android
  cmake. Composer page got BASIC per-layer 3D controls (`_Spatial3DControls`: toggle + Direction
  -180..180 / Height -90..90 / Distance 0.2..3 sliders + direction label) as an audition stand-in.
  click_test gained "scene multi-tone mix" + "scene 3D orbiting tone" (both click-free); its old
  tone+scape case was dropped (soundscape broadband noise false-positived the slew detector).
  Verified: full native suite + spatial3d_test pass; release app builds + launched. PAUSED here for
  user to audition before Phase 3.
- **Phase 3 DONE (2026-06-08): top-down draggable-head UI.** `modules/composer/spatial_stage.dart`
  (`SpatialStage` + `SpatialSource`): CustomPaint top-down stage, listener head (with nose=front) at
  centre, concentric distance rings + FRONT/BEHIND/L/R labels; each 3D-placed layer is a NUMBERED dot you
  drag to set direction (angle) + distance (radius). GestureDetector onPanDown picks nearest dot; az =
  atan2(dx,-dy), dist = kMinDist..kMaxDist (0.2..3) from radius. Composer: per-layer "3D" FilterChip
  toggles `spatial` (binaural excluded via canSpatialize); stage shows all spatial layers; tap a dot to
  select; a HEIGHT slider below the stage sets elevation for the selected dot (the one axis a flat map
  can't show) + a direction/distance readout. Replaced the old per-layer `_Spatial3DControls` slider
  expander (deleted). Both Windows + Android build. SPATIAL SYSTEM COMPLETE (engine + integration + UI).
Also: removed temp BT-click diagnostics from AudioOutput/VoiceEngine; kept tests/click_test.cpp
(offline discontinuity scanner) as a regression test.

## ALL 8 PLANNED MODULES BUILT (2026-06-08): Playground, Tune Music, Music Library(+playlists),
Solfeggio, Chakra, Sleep, Voice, Meditation Composer. Rife scrapped. Remaining = enhancements/store:
composer timeline+save, full 3D HRTF spatial, paywall/IAP (two-tier §8), physical-Android test,
playlist reorder, store prep (icons/screenshots/listing copy per compliance guide), iOS (needs a Mac). Still
deferred: full 3D HRTF spatial, physical-Android audio test, binaural+spatial UI guard, Solfeggio/
Chakra sequence builder, paywall/IAP gating.

## OUT OF SCOPE — Rife archival bank (§5.10): **SCRAPPED by user (2026-06-08).** Do NOT build it
(compliance risk: frequencies next to condition names; not worth the extra layer). It was never
implemented, so nothing to remove in code. The architecture & compliance SOURCE docs still describe
Rife (§5.10, §2.7, build-order step 8, word lists) — ignore those Rife sections; they're superseded
by this decision.

## Toolchain (this Windows machine, as of 2026-06-07) — INSTALLED
- ✅ MSVC C++ workload + CMake/Ninja in VS Build Tools 2026 (`...\18\BuildTools`). `cl.exe` =
  MSVC 14.50. Build the core via `native/audio_core/build_and_test.ps1` (it sets up vcvars itself).
- ✅ Flutter 3.44.1 / Dart 3.12.1 at `C:\Users\cwjoh\flutter` (on user PATH). Run via
  `C:\Users\cwjoh\flutter\bin\flutter.bat`.
- 🔄 Android Studio (Android SDK + NDK) installing. After it lands: install SDK packages, accept
  licenses (`flutter doctor --android-licenses`), confirm `flutter doctor`.
- **iOS builds still require a Mac** — this machine targets Android (+ Windows desktop) only.
- Python 3.14 + numpy 2.4 (DSP verifier). Pillow 12.2 (raster/compositing). Headless Edge/Chrome
  available for SVG->PNG (`msedge.exe --headless --screenshot --window-size=W,H --default-background-color=00000000 file.svg`).
  NOTE: `convert` on PATH is Windows' disk tool, NOT ImageMagick — don't use it.

## BRANDING — app icon + wordmark DONE (2026-06-13)
- **Tagline:** "Customize your vibe" (replaced "Enhanced frequency tuning experience"). Set in
  app/lib/home_page.dart drawer header. App display name "Sounds Good" set in AndroidManifest
  (android:label), windows/runner/main.cpp (window title) + Runner.rc (FileDescription/ProductName);
  main.dart MaterialApp title already "Sounds Good". (Runner.rc OriginalFilename/InternalName left as
  sounds_good.exe — actual binary name.)
- **Icon art:** purple sharp-tip lotus on white tile with upward-radiating sound ripples (tile-2 arcs
  rotated to rise from the crown). Source of truth = branding/icon_master.svg (full-bleed white bg)
  + branding/icon_foreground.svg (transparent, Android adaptive foreground). 100x100 design:
  lotus `translate(50 89) scale(1.18)` 7 petals (path M0 0C10 -10 11 -26 0 -40C-11 -26 -10 -10 0 0Z;
  rot 0/±30/±60 + back ±45 scale .9) fill grad #9D7BFF->#6342C6 white stroke 1.7; ripples
  `translate(50 45) rotate(-90) scale(0.78 0.94) translate(-40 -50)` arcs r22/33/44 op .9/.6/.35
  stroke #7C4DFF sw4.
- **Generation:** `flutter_launcher_icons: ^0.14.1` (dev_dep) configured in app/pubspec.yaml
  (adaptive_icon_background #FFFFFF + foreground PNG; windows .ico 256). Regenerate after editing
  art: rasterize SVGs via headless Edge to branding/*.png (1024, force-device-scale-factor=1), then
  `dart run flutter_launcher_icons`. NB the adaptive XML wraps foreground in a 16% inset, so the
  foreground SVG must fill the canvas (~8% margin), NOT add its own big padding.
- **Wordmark:** branding/wordmark_horizontal_light|dark.svg + wordmark_stacked(.|_dark).svg
  (Segoe UI 800, tagline tracked uppercase). Raster at 2x via Edge. Previews: wordmark_preview_*.png.
- **Splash:** `flutter_native_splash: ^2.4.1` (dev_dep) configured in app/pubspec.yaml — color
  #0B0D18, image ../branding/splash_logo.png (stacked dark wordmark), android_12 image
  ../branding/icon_foreground.png. Generated via `dart run flutter_native_splash:create` (Android
  only; iOS folder absent = Mac-only, skipped). Re-run after editing splash_logo.
- **Merch:** branding/lotus_mark_merch.png = ~3758px transparent lotus+ripples (no tile) for
  black-tee/hat printing; lotus_on_black_preview.png / lotus_on_white_preview.png.
- **VERIFIED 2026-06-13:** `flutter build windows --release` green; built exe VersionInfo
  ProductName/FileDescription = "Sounds Good", 256px lotus .ico embedded, title bar "Sounds Good".
  (The "Nuget.exe not found" line during build is harmless plugin stderr, not a failure.)
- **In-app logo (2026-06-13):** bundled app/assets/branding/app_glyph.png (transparent lotus, used
  in-app) + app_icon.png (white-tile, kept as asset, currently unused in-app). Registered in
  pubspec flutter: assets. Shown in home_page.dart drawer header (38px, right of "Sounds Good") +
  AppBar actions (32px top-right, before the info button) — one AppBar = every module page. User
  chose the transparent glyph (no white tile) so the purple lotus sits directly on the dark UI.
- TODO if desired: store feature graphic / screenshots; physical-device icon + splash check; iOS (Mac).

## BACKLOG from phone testing (2026-06-14)
1. NOISE GATE choppiness — FIXED (VoiceEngine gate: dual-threshold hysteresis + ~120ms hold +
   gentler 0.12 floor + smoother attack/release). Shipped in the test APK.
2. COMPOSER TIMELINE — DONE (2026-06-14, Windows-verified; APK pending user OK). Native SceneEngine:
   per-layer {level, tStart, tFadeIn, tStop(0=never), tFadeOut, loop} + sessionSec_ clock advanced
   every renderBlock; timelineGain() envelope folds into each layer's SmoothedValue target each
   block (no zipper); inactive tracks skipped (file pos waits at cue); sessionSec_ resets in start()
   + beginOffline() so live AND export play from the top. New FFI: sg_scene_set_layer_schedule,
   sg_scene_position, sg_scene_seek, sg_scene_set_layer_loop (+ SG_EXPORT decls in capi.h + Dart
   bindings). UI (composer_page.dart): each layer is an ExpansionTile track card with Volume/Start/
   Fade in/Fade out/Stop at/Loop + 3D chip + Remove; shared transport row (playhead _pos polled in
   _tickOrbit + scrub Slider -> seekSec); _sessionLen auto from tracks; timeline persisted in scene
   save/load. Orbit also flipped to clockwise (live + export). es strings added. 10+ tracks OK.
3. MY MUSIC overhaul (big build): (a) AUTO-READ tags on import (artist/album/genre/title/track#) —
   needs an offline Dart metadata reader (evaluate audio_metadata_reader / id3, pure-Dart,
   cross-platform). (b) Real media-player BROWSE structure: Library=all songs, plus browse by
   ALBUMS / ARTISTS / GENRES / SONGS (folder-like grouping); import a whole album/FOLDER at once;
   build playlists from any grouping (genre/artist/album/song). Matches architecture §5.9 (tag
   auto-read + browse-by + playlists), the deferred gap (§11 native tag reading). MusicTrack needs
   new fields (artist/album/genre/title/trackNo) + migration of existing saved entries.

## NO "ISOCHRONIC" IN USER-FACING COPY (2026-06-13)
The isochronic/steady-tone MODE was removed from the Playground UI long ago (binaural-only). So
NEVER describe the app as offering "isochronic" tones in any user-facing copy. Fixed 2026-06-13 in:
guide_page.dart, l10n.dart (es key), docs/store/store-listing.md (EN+ES), and the .pptx deck — now
say "binaural beats" / "pulsos binaurales". The SgMode.isochronic enum + native IsochronicGenerator
still exist in code (unused by UI) — harmless, internal only. The ORIGINAL planning docs
(sound-app-*.md, sounds-good-architecture-and-handoff.md, prototypes/README) still mention isochronic
as a considered feature — left as historical source (like the scrapped Rife sections); they are NOT
user-facing. Scrub them only if asked.

## IN-APP GUIDE + STORE PREP + DECK (2026-06-13)
- NEW MODULE "How to use" (Guía): app/lib/modules/guide/guide_page.dart — GuidePage (stateless,
  wrapped in ListenableBuilder on LocaleController so it re-translates live). Sections: Welcome,
  What's inside (the modules), Creative ways to use it (incl. children's books/audiobooks), Why
  Sounds Good (selling points: no sub / offline / privacy / files are yours / 3D / volume 11).
  Claim-free. Added to home_page nav as a "Help" section (8th page, index 7, after Composer).
  All strings translated (es) in l10n.dart.
- STORE DOCS in docs/store/: store-listing.md (EN+ES title/short/full description + ASO keywords),
  data-safety.md (Play Data Safety = collects/shares NOTHING; mic local-only; permission notes),
  screenshots-and-device-test.md (8-shot carousel list + feature graphic + the on-device #3 test
  checklist). Content mirrors the in-app Guide (single source of truth) and stays compliance-safe.
- SLIDE DECK: docs/store/Sounds_Good_overview.pptx (9 slides, dark brand theme + lotus). Generated
  with python-pptx (pip-installed). Regenerate by re-running a python-pptx script (see git history /
  recreate). Covers overview, features, use cases, differentiators, privacy, pricing, tech, close.
- PRIVACY POLICY DONE + LIVE (2026-06-13): hosted on the existing Practical Path site (Astro/
  Cloudflare Pages, repo cwjohnson88-cmyk/practicalpathpdfs-site at C:\Users\cwjoh\PracticalPath).
  LIVE URL for Play = https://practicalpathpdfs.com/apps/sounds-good/privacy/ (page:
  src/pages/apps/sounds-good/privacy.astro; contact hello@practicalpathpdfs.com). Policy = collects
  nothing / on-device / offline. Source copies also in docs/store/privacy-policy.md (EN+ES) +
  privacy-policy.html. BRANDING DECISION: Practical Path = parent brand; Sounds Good = first of
  several planned apps; all apps live under practicalpathpdfs.com/apps/<app>/ and share the existing
  Practical Path social accounts + site (no separate brand/socials). TODO later: /apps/ hub + "Apps"
  nav link + the Sounds Good landing page at /apps/sounds-good/ (needs screenshots + Play link).
- STILL NEEDS THE USER'S PHONE: actual store screenshots + the physical-device functional test (#3)
  — checklist is in screenshots-and-device-test.md.
- DISTRIBUTION DECIDED (2026-06-14): **Google Play FIRST** (use Google Play Billing for the $19.99
  unlock). Direct APK + Lemon Squeezy license-key sale is a LATER add-on once there's market traction
  (LS has a License API; the single purchaseFullUnlock() swap-point makes adding it easy — see the
  Lemon-Squeezy-vs-Play analysis from this session). Marketing = existing Practical Path social
  accounts driving traffic to the Play listing (no separate brand/socials).
- REMAINING BEFORE PLAY SUBMISSION: (1) device test + screenshots; (2) wire real in_app_purchase
  (Google Play Billing) into purchaseFullUnlock/restore; (3) remove dev unlock toggle (disclaimer.dart);
  (4) Play dev account ($25) + create app + $19.99 managed in-app product; (5) listing copy (have it,
  docs/store/store-listing.md) + data safety (have it) + privacy URL (LIVE) + screenshots + feature
  graphic; (6) submit -> review -> launch -> then swap landing-page "Coming soon" badge for the real
  Play button.
- NEXT SESSION PLAN (user, 2026-06-13): tomorrow install on a test phone + play with it (#3); then
  wire the IAP/rollout-purchase side; then discuss which platform(s) to sell on.

## LOCALIZATION — English + Spanish, in-app language picker (2026-06-13)
- lib/l10n/l10n.dart: LocaleController (ChangeNotifier, shared_preferences app_locale_v1, supported
  [en,es]) + `tr(String en)` = fallback-safe lookup in const `_es` map keyed by the EXACT English
  source string (untranslated -> returns English, never a missing-key placeholder). Add a language
  by adding a map + Locale to supported.
- main.dart: loads LocaleController; MaterialApp wrapped in ListenableBuilder(LocaleController) with
  locale + supportedLocales + GlobalMaterial/Widgets/Cupertino localizationsDelegates
  (flutter_localizations added to pubspec). Whole app rebuilds on language change so tr() re-evals.
- Language picker = _LanguagePicker in home_page.dart drawer (English / Español ChoiceChips under
  the header).
- TRANSLATED (es) — FULL app (2026-06-13): chrome + disclaimer + upgrade/Gated/LockedModule +
  ToneControls + ALL module bodies (Playground, My Music, Solfeggio, Chakra, Sleep/drift, Voice,
  Composer) incl. per-page compliance footers, sheets, snackbars, palette names. ~230 es entries in
  _es. Latin-American Spanish (tú, "audífonos"). Voice EQ preset names (Natural/De-tinny/Warm/Radio/
  Close) intentionally NOT wrapped — 'Close' would collide with the dialog 'Close'=Cerrar.
- STILL English (minor, fallback): long kSolfeggioAbout/kChakraAbout About-dialog BODY text;
  tone-data labels in dropdowns (SolfeggioTone.label / ChakraTone.chakra names); composer
  _dirLabel/_distLabel readout (Front/near/etc). To finish: wrap + add es pairs.
- To translate a string: wrap the literal in tr('English') and add the exact English->Spanish pair
  to _es in l10n.dart. Watch const: wrapping tr() in a const widget tree breaks (make it non-const).
- LIVE SWITCH: HomePage + every module page listen to LocaleController (addListener(_onEnt/_onLocale)
  -> setState) so language changes apply instantly (home is `const HomePage()` so the MaterialApp
  rebuild alone does NOT reach it / the const pages).
- GOTCHA (fixed 2026-06-13): a key whose English text contains a ';' got truncated when auto-extracted
  by slicing at the first ';' — must slice at the closing "'; (statement terminator). This had left
  the 4 long Solfeggio/Chakra About+disclaimer keys truncated -> English fallback. Now full.
- Data ALSO translated: chakra names/labels/notes + solfeggio labels/notes/centers, curated
  Playground preset names, Voice-EQ preset names (via local _eqLabel map, NOT tr, to avoid
  Close=Cerrar collision), MP3 export dialog (export_flow.dart), upgrade snackbars.
- Still English by design: Sanskrit chakra names, classical solfège syllables, brand 'Sounds Good',
  language names English/Español, dev toggle, native-load error text, composer dir/dist readout.

## TONE LAYERING — free 1-at-a-time, paid multi (2026-06-13)
TonePlayer (lib/modules/tones/tone_player.dart) REWRITTEN onto SgSceneEngine (multi-layer mixer,
one device) instead of single-carrier SgAudioEngine. State = Map<int hz,int layerId> `_active`.
toggle(hz): if active -> removeLayer; else claim bus + (FREE: clear existing first) + addTone (or
addBinaural when overlay on) + play if stopped. Free tier (Entitlements.isFull false) capped at ONE
tone; paid layers unlimited. stopAll = bus stop callback. setOverlay rebuilds active layers as
binaural pairs (carrier=hz, beat=6). Per-tone level 0.5, master limiter handles the sum. Solfeggio +
Chakra pages: use _c.isPlaying(hz) (not playingHz, removed) for the active highlight, listen to
Entitlements for a live hint ("tap to layer" vs "unlock to layer"). "warm"/triangle dropped (was
already not in ToneControls). ToneControls = Volume + Binaural overlay + Timer.

## SINGLE-PAGE AUDIO (no cross-page layering) — 2026-06-13
Each module owns its own engine and all stay alive in the IndexedStack, so they used to layer
(e.g. a tone kept playing under a Chakra tap). FIX: lib/audio/audio_bus.dart — AudioBus singleton
with claim(stop)/release(stop)/stopActive(). Every transport claims the bus with a STABLE
`late final VoidCallback _busStop` when it starts (stopping the previous owner) and releases on
stop. Wired in: tone_player.dart (Solfeggio+Chakra), playground, music, drift, voice (+ stopActive
on record start), composer. home_page.dart onDestinationSelected calls AudioBus.stopActive() so
switching pages silences the outgoing one. Tier-independent.

## ENTITLEMENT SCAFFOLDING — free vs $19.99 Full Unlock (2026-06-13)
Pricing: FREE base + ONE-TIME Full Unlock $19.99 (kFullPrice in lib/upgrade.dart), NO subscription.
- lib/entitlements.dart: Entitlements singleton (ChangeNotifier, isFull, shared_preferences key
  full_unlock_v1). Loaded fire-and-forget in main.dart after ensureInitialized.
- lib/upgrade.dart: `isFull` getter, `purchaseFullUnlock(context)` (THE single swap-point for real
  store billing; currently debug-only unlock, release shows "arrives with store release"),
  `restorePurchase` stub, `showUpgradeSheet(context)`, `Gated({locked, child})` wrapper (dims +
  IgnorePointer + lock chip overlay -> opens sheet), `LockedModule` full-screen preview.
- Each gated page adds an Entitlements listener (addListener(_onEnt)->setState in initState,
  removeListener in dispose) so locks update live when the flag flips.
- GATES: Playground (manual carrier/beat/levels + spatial + save Gated; presets/play/volume free) ·
  My Music (whole Mix panel -> _lockedMix card; play+playlists free) · Sleep/drift (Drone scape card
  locked, binaural bed Gated, tone layer Gated, MP3 export button gated; Rain/Ocean+own-track+timer
  free) · Voice (recording auto-caps at 120s when !isFull via _freeRecordCap in the rec ticker;
  clean-up+EQ Gated, background ambience Gated, tone+binaural Gated, export gated; record/save/play
  free) · Composer (whole module -> LockedModule preview) · Solfeggio+Chakra FULLY FREE.
- DEV TEST TOGGLE: About dialog (disclaimer.dart) has a "Sounds Good · v1.0.0" line; LONG-PRESS it
  flips the unlock flag (works in release too, for testing). TODO: remove before store submission.
- TODO: wire real IAP (in_app_purchase pkg) into purchaseFullUnlock + restorePurchase when the
  store/distribution decision is made; create the store product at $19.99.

## UI: "My Music" = Music Library + Tune merged into ONE page (2026-06-13)
Per user ("merge into one page... build music files, separate playlists, mix and play, all from one
page"). app/lib/modules/music/music_page.dart is now the single music experience: Library/Playlists
segmented tabs + ALWAYS-VISIBLE transport (per-row play/pause buttons fixed the "no play button"
confusion) + "Mix · tune & effects" expander that now also has the deep studio controls ported from
the old Tune page (reference tuning chips, 6-band manual EQ sliders + save/load custom EQ presets,
plus space/tone-bed/volume). VINYL REMOVED from the UI 2026-06-13 (user: "doesn't sound good" —
native VinylFx kept but no longer called). TONE BED now offers the FULL binaural range (Delta/Theta/
Schumann 7.83/Alpha/Beta/Gamma, carrier/beat from playground preset.dart) with use-case sublabels
on Theta=Creativity / Alpha=Relaxation / Beta=Workout; default bed = Alpha. fmtHz used for labels. DELETED app/lib/modules/tune/tune_page.dart (kept
modules/tune/eq_preset.dart — still used). home_page.dart: removed the TunePage import + drawer
destination; Create&explore now = Frequency Playground + "My Music" only. NAV IS NOW 7 entries
(order must stay in sync across _titles/_pages/destinations): Playground, My Music, Solfeggio,
Chakra, Sleep, Voice, Composer. Both engines were already the same SgMusicEngine; merged page uses
one instance. Windows build green, analyze clean.

## My Music: transport + tag-reading + browse structure (2026-06-14)
Per user: full transport (play/stop/pause/next/previous/play-all/shuffle) + auto-read audio tags +
file-folder browse (Library=all, browse by Genre/Artist/Album/Song) + drop a whole album/folder in +
playlists from any grouping.
- DEP: audio_metadata_reader ^1.6.0 (pure-Dart, OFFLINE). API: readMetadata(File,{getImage}) ->
  AudioMetadata{title, artist, album, genres(List<String>), trackNumber, duration}.
- music_library.dart: MusicTrack extended with title/artist/album/genre/trackNo (all nullable,
  migration-safe toJson/fromJson) + displayTitle getter (filename fallback). Top-level
  readTrackMetadata(id,path,name) (try/catch -> bare track on any read error). const kAudioExts set
  {mp3,m4a,aac,flac,wav,ogg,aiff,aif,ape}.
- music_page.dart: _view is now 0=Songs 1=Albums 2=Artists 3=Genres 4=Playlists (horizontal
  ChoiceChip selector, NOT the old 2-seg SegmentedButton). _groupSel (String?) = drilled-into
  group (null = show group list). _groupedView(mode) builds a group list -> drill-down with
  Play all / Shuffle / Add-all-to-playlist. _songTile(track,queue,index) shows displayTitle +
  artist subtitle, plays within its queue. Import: TWO buttons — _import (files) + _importFolder
  (getDirectoryPath -> listSync recursive, filters kAudioExts). Both funnel through _addPaths()
  which dedupes by path + reads tags. _deleteTrack(int) replaced by _deleteTrackById(String) (group
  views aren't index-aligned to _library). _addTracksToPlaylist(list) adds a whole group at once.
- Albums sort by trackNo then title; group lists sort alphabetically. "Unknown album/artist/genre"
  via tr(). Spanish added for all new strings (Songs/Albums/Artists/Genres, import/folder, unknowns).
- Native noise-gate choppiness fix + composer multi-track TIMELINE + clockwise orbit also landed this
  session (see VoiceEngine.cpp gate rewrite + SceneEngine timeline). Windows build green, analyze clean.
- NOT YET re-pushed to phone — user tests on Windows first, then re-push APK when satisfied.

## My Music: Android auto-scan via MediaStore (2026-06-14)
User's music lives on an SD CARD. Path-based engine + Android scoped storage = "Import folder" finds
nothing on SD. User chose (AskUserQuestion) the polished route: auto-scan the device's media library
(like every Android music player) instead of folder-picking.
- AndroidManifest: added READ_MEDIA_AUDIO (13+) + READ_EXTERNAL_STORAGE (maxSdkVersion=32). Read-only.
- MainActivity.kt: MethodChannel "sounds_good/media". queryAudio -> all music across EVERY external
  volume (MediaStore.getExternalVolumeNames on Q+, so SD card included) with title/artist/album/
  genre/duration/track/displayName; genre via separate Genres+Members pass (MediaStore has no join);
  TRACK %1000 to strip disc#. cacheUri(uri,id,name) -> copies content:// to cacheDir/sg_music/t_<id>
  .<ext>, returns path (reused if exists). Native miniaudio decodes from a real path, hence the copy.
- media_store.dart: MediaStoreService.supported (Android only), query() -> List<MusicTrack> (id='ms_'+
  mediaId, path='', mediaUri=content uri), cachePath(track) -> calls cacheUri. _clean() drops
  '<unknown>'.
- music_library.dart: MusicTrack gained mediaUri (String?) + isMediaStore getter; toJson/fromJson
  migration-safe. Store.load() filter now keeps MediaStore tracks (no local path to stat).
- music_page.dart: _playIndex is now async — for isMediaStore tracks it resolves _cachePaths[id] ??=
  await MediaStoreService.cachePath(t) before engine.load. _scanDevice({silent}) requests
  Permission.audio (fallback Permission.storage) then merges scanned set with hand-imported tracks.
  _autoScanIfGranted() runs on init when permission already granted. Songs header shows Scan (refresh
  icon + spinner) on Android / Import folder on desktop; empty-state shows a big "Scan device for
  music" CTA on Android. Transport label uses displayTitle. Spanish added for all new strings.
- Browse-by Albums/Artists/Genres now populated from MediaStore tags automatically.
- Windows + Android(APK) builds green, analyze clean. APK pushed when phone is connected.
- PLAY STORE NOTE: READ_MEDIA_AUDIO is a normal declared permission for a music player (no special
  form, unlike MANAGE_EXTERNAL_STORAGE which we deliberately AVOIDED).
- adb is NOT on PATH; full path = %LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe. Phone blocks
  direct `adb install` (Xiaomi) -> push to /sdcard/Download/SoundsGood.apk + manual tap-install.

## Music lifecycle: background playback + reconnect, no ghost/double (2026-06-14)
Root cause (HyperOS): the FlutterActivity is RECREATED on reopen (fresh Dart state) while the PROCESS
+ audio thread keep running. Old design did `new sg_music` per UI launch -> old player kept playing
with no on-screen controls ("ghost"), and the next track stacked a 2nd device on top (two songs at
once + first one unstoppable). Reopen also always landed on page index 0.
- FIX (native, capi.cpp): sg_music is now a PROCESS-WIDE SINGLETON. sg_music_create returns the one
  global instance (creates on first call); sg_music_destroy is a NO-OP (keeps it alive so background
  audio continues and a relaunched UI reconnects to the SAME stream). Guarantees exactly one music
  device ever -> no double, no ghost, always controllable.
- FIX (music_page.dart): dispose() no longer stops/destroys the engine (would kill background audio).
  _saveNowPlaying() persists queue track-ids + current index on play (keys music_queue_ids_v1 /
  music_current_v1). _restoreNowPlaying() (run after library load in initState) reattaches the
  transport to the singleton: resolves queue ids vs library, reads engine.isPlaying/duration/position,
  restores _playing/_position/_duration and re-claims the AudioBus. So reopening mid-song shows the
  song still playing and Stop/Pause work.
- FIX (home_page.dart): persists active nav index (home_last_page_v1) via _goTo(); restores on init
  so reopening returns to the page you were on (e.g. My Music) instead of Playground.
- NOTE: true robust background audio + lockscreen controls would need a foreground MediaSession
  service (audio_service) — deferred; current approach relies on the process surviving (which it does
  on this device). APK rebuilt + pushed 2026-06-14.

## My Music: album / cover art (2026-06-14)
- MainActivity.kt: query adds ALBUM_ID. New channel method "albumArt"(albumId, uri) -> caches a JPEG
  per album in cacheDir/sg_art/art_<key>.jpg. Tries albumart content uri first
  (content://media/external/audio/albumart/<albumId>), then MediaMetadataRetriever.embeddedPicture.
  Writes an art_<key>.none marker when no art so it never re-tries.
- music_library.dart: MusicTrack gained albumId (String?), json migration-safe.
- media_store.dart: parses albumId; resolveArt(t) Future + _artCache (key=albumId??id, null=no art)
  + _artPending guard + artResolved()/artPathSync() for flicker-free SYNC reads.
- music_page.dart: _artThumb(track,size,{fallbackIcon}) — sync cache read (avoids flicker on the 300ms
  ticker), else resolves once + setState. Used in: song-tile leading (Stack: art + play/pause overlay
  on current; whole thumb tappable), Albums grouped list leading (mode==1, first track's art), and the
  now-playing transport (44px). Artist/Genre keep their icons. Desktop/imported tracks -> fallback box.
- APK rebuilt + pushed 2026-06-14.

## My Music: Artist->Albums->Songs drill + large now-playing cover (2026-06-14)
- music_page.dart: added _albumSel state (2nd drill level). Chips reset both _groupSel + _albumSel.
  _groupedView: Albums(mode1)=album->songs, Genres(mode3)=genre->songs (unchanged), Artists(mode2)
  now = _artistsView(): artist list -> that artist's albums (group artist tracks by _albumKey, art via
  first track) -> that album's songs (sorted by trackNo). Artist subtitle shows "N albums · M tracks".
  Factored helpers: _byTrackNo, _sortedKeys, _drillHeader, _trackToolbar, _albumRow, _songSection.
- _artThumb gained radius param. _transport now shows a LARGE centered cover (side =
  width*0.62 clamp 170..300, radius 14) above the controls when a track is loaded, with title + artist
  beneath; empty state is just the "Nothing playing" text. Small inline thumb removed from transport.
- Spanish: added 'album'/'albums'. analyze clean, APK rebuilt + pushed 2026-06-14.

## Sleep/Drift: two new water soundscapes (2026-06-14)
Added Raging river + Babbling brook (pure procedural DSP, no samples). enum Scape now
{Rain0,Ocean1,Drone2,RagingRiver3,BabblingBrook4} in BOTH Soundscape.h (C++) and sg_drift_ffi.dart
(order = index, must stay in sync). DriftEngine.setScape clamp raised 2->4.
- RagingRiver: broadband rush (noise -> HP120 -> LP3200) + low roar (noise -> LP150), multiplied by a
  slow surge LFO (0.07+0.17Hz). Loud/powerful (levels 0.9 + 0.6).
- BabblingBrook: soft stream bed (noise -> HP700 -> LP3600 @0.16) + a pool of 10 random water "bloops"
  (Bubble struct: short sine ~700-2600Hz, rising chirp, exp decay 30-90ms, random pan, ~10/sec via
  urand(rngEv_) probability). Calm trickle.
- drift_page.dart _scapes: 5 cards now; layout changed Row(Expanded) -> LayoutBuilder+Wrap (3 cols).
  River/brook are FREE (only Warm drone gated). Spanish: 'Río caudaloso' / 'Arroyo murmurante'.
- analyze clean, native compiled in APK, pushed 2026-06-14.
- REVISION (2026-06-14): user found the brook's random sine "bloops" alien. Removed the Bubble system
  entirely (struct/array/urand/rngEv_ deleted). BabblingBrook is now just a calm flowing stream: noise
  -> HP300 -> LP2300 @0.5 with a gentle 0.05Hz flow LFO (±0.1). Label kept "Babbling brook". Rebuilt+pushed.
- REVISION 2 (2026-06-14): brook sounded identical to rain (both bright filtered white noise = static).
  Differentiated: brook now HP180 + DOUBLE-cascaded LP900 (steeper roll-off -> dark/mellow, much less
  hiss) @0.7, undulating via two slow LFOs (0.07+0.13Hz, ±0.24). Rain unchanged (HP400/LP1900 bright).
  Added brookLp2L_/R_ + brookPhaseA_/B_ states.
- Composer ambience (2026-06-14): _addAmbienceSheet now lists all 5 scapes (Rain/Ocean/Raging river/
  Babbling brook/Warm drone) with per-scape icons. SceneEngine.addSoundscape clamp raised 2->4.
- REVISION 3 (2026-06-14): renamed "Babbling brook" -> "Waterfall" (display label only; enum still
  babblingBrook / scape index 4). l10n 'Waterfall'='Cascada'. Raging river de-harshed: LP 3200->2300,
  main level 0.9->0.8 (sub roar unchanged). Rebuilt+pushed.
- NEW SCAPE 'Beehive' (index 5, 2026-06-14): 6 detuned sawtooth voices ~190-239Hz (bee wingbeat),
  LP1100 to mellow, fast wobble trem (7+13Hz) + slow swell (0.1Hz), stereo via offset trem phases,
  @0.42. enum Scape.beehive in sg_drift_ffi.dart + Soundscape.h::BeeHive. Both clamps raised 4->5
  (DriftEngine + SceneEngine). Added to drift_page (Icons.hive_outlined) + composer ambience. l10n
  'Beehive'='Colmena'. Drift now 6 scape cards (Wrap 3-col = 2 rows). analyze clean, pushed 2026-06-14.
- BEEHIVE REVISION (2026-06-14): user wanted steady/deeper/smoother, NO wobble/panning, and a periodic
  "pop" fixed. Pop was the stacked SAWTOOTH edges periodically aligning. Rewrote: 6 pure SINE harmonics
  of a deep 150Hz fundamental (150/300/.../900, weights .55/.26/.13/.08/.05/.03), LP900, MONO (single
  hiveLpL_ to both channels), constant gain — no trem/swell/phases (those members removed). Rebuilt+pushed.
- BEEHIVE REVISION 2 (2026-06-14): sine harmonic stack sounded like a FOGHORN. Rewrote to 4 detuned
  TRIANGLE voices (188/196/205/213Hz) — close detune beats at ~8-17Hz = natural humming buzz / illusion
  of multiple bees. LP1800 (lets buzz harmonics through), still MONO/steady (no trem/pan). hive_[6]->[4].
  Rebuilt+pushed.
- BEEHIVE REMOVED (2026-06-14): user decided to drop it. Reverted everywhere — enum back to 5 scapes
  (0-4 rain/ocean/drone/river/brook), removed BeeHive from Soundscape.h enum + all hive_ state/DSP,
  clamps back to 4 (Drift+Scene), removed Scape.beehive (sg_drift_ffi.dart), drift card, composer
  ambience entry, l10n 'Beehive'. Current scapes = Rain/Ocean/Raging river/Waterfall/Warm drone.
  analyze clean, rebuilt+pushed.

## Animated splash screen + cold-start rule + phone-call audio focus (2026-06-14)
- app/lib/splash.dart: SplashScreen — dark #0B0D18 bg; lotus (app_glyph.png 132px) scales/fades in with
  a pulsing radial glow + continuous "breathing"; expanding sound ripples (CustomPaint _RipplePainter,
  4 rings); "Sounds Good" (kBrandPurple 36 bold) + tr('Customize your vibe') fade/slide up. _intro
  controller 2800ms staggered via Interval; ripple/pulse repeat. After complete + 1600ms hold -> onDone.
- main.dart: home is _Root (StatefulWidget) -> AnimatedSwitcher cross-fade (600ms) Splash->HomePage.
  COLD-START RULE: _Root.initState checks SgMusicEngine().isPlaying (singleton survives a warm
  activity-recreate); if playing -> skip splash (_ready=true) so a reopen mid-music lands back in the
  app (HomePage restores last page + MusicPage._restoreNowPlaying). Cold start / not playing -> splash.
- PHONE-CALL / AUDIO FOCUS: app/lib/audio/audio_focus.dart (MethodChannel 'sounds_good/audio') —
  request()/abandon() + handler that on 'focusLoss' calls AudioBus.instance.stopActive(). Wired into
  AudioBus: claim()->request, release()/stopActive()->abandon (single chokepoint). MainActivity.kt:
  AudioManager + AudioFocusRequest(GAIN, USAGE_MEDIA) on O+ (legacy requestAudioFocus below O);
  OnAudioFocusChangeListener -> on LOSS/LOSS_TRANSIENT(/CAN_DUCK) invokeMethod('focusLoss') -> Flutter
  pauses. No auto-resume (manual). So an incoming call stops our audio.
- analyze clean, APK built + pushed 2026-06-14.

## Native splash: removed cropped-icon flash (2026-06-14)
The OS splash briefly showed the (masked/cropped) launcher icon before the in-app animated splash.
Fixed: flutter_native_splash config now COLOR-ONLY (#0B0D18, no top-level image); android_12 image set
to branding/splash_transparent.png (768x768 fully transparent, made via System.Drawing) so the Android
12+ system splash draws nothing but the dark bg -> seamless handoff to lib/splash.dart animation.
Ran `dart run flutter_native_splash:create` to regenerate res/values*/styles.xml + drawables. Pushed.

## Play release signing + AAB + store assets (2026-06-14)
- Upload keystore created: app/android/app/upload-keystore.jks (alias 'upload', PKCS12). Creds in
  app/android/key.properties (git-ignored via android/.gitignore which already lists key.properties/
  *.jks). build.gradle.kts: loads key.properties, signingConfigs.release uses it, release buildType
  signs with it when present else falls back to debug. USER MUST BACK UP keystore + key.properties.
- Signed AAB: flutter build appbundle --release -> app/build/app/outputs/bundle/release/app-release.aab
  (this is the Play upload artifact; APKs are only for side-loading to the test phone).
- Native splash already color-only (no cropped icon flash) from earlier today.
- docs/store/feature_graphic.png (1024x500, System.Drawing: dark->purple gradient + app_glyph lotus +
  "Sounds Good" purple + tagline). docs/store/google-play-submission-checklist.md written (consolidates
  done vs Play-Console TODO + billing-next note). Screenshots still TODO (need phone; can adb screencap).
- NEXT CODE STEP: wire in_app_purchase into purchaseFullUnlock() (upgrade.dart) — product id
  'full_unlock' $19.99 — only testable after the app is on Play internal testing. Keep dev unlock toggle
  (disclaimer.dart) until submission.

## My Music: playback stability + UX + EQ/8D/volume overhaul (2026-06-14)
Eight fixes from phone testing:
1. RESTART-ON-START + skip/lag: _playIndex now bumps `_playGen`; after the async MediaStore cache copy
   it aborts if a newer play superseded it (no clobber/restart). _tick auto-advance guarded (pos>1.0 &&
   dur>0.5 && pos>=dur-0.25) so a momentary high position right after load can't trigger a skip.
   Live position moved to a ValueNotifier (_posN) — only the seek-bar row repaints on the 300ms tick
   (ValueListenableBuilder), so the page no longer rebuilds 3x/sec (was starving CPU -> audio skips +
   laggy buttons). _prefetchNext() pre-caches the next queue track during playback -> near-gapless skip.
2. Button responsiveness: same ValueNotifier change (no full-page rebuild) makes taps snappy + ripples show.
3. COLLAPSE list when playing: _showList=false on _playIndex -> page shows only the big now-playing card
   + transport (chips/list hidden); "Browse library" button restores the list. showList = _showList||!has.
4. SAVE FULL MIX: new MixPreset model + MixPresetStore (sg_mix_presets_v1) in eq_preset.dart captures
   tuning+EQ(6)+space(on/amt)+bed(on/idx/level)+8D(on/rate). "Save this mix" at panel bottom; "Saved
   mixes" recall chips (_applyMixPreset pushes everything via _pushFx). Old EQ-only save removed.
5. MORE EQ PRESETS: added Country/Hip hop/Reggae/Classical/Dubstep (researched 6-band curves) to
   kBuiltInEqPresets (60/200/600/2k/6k/12k).
6. 8D for music: FilePlayer gained Spatializer eightD_ + setEightD(on,rate) (capi sg_music_set_eightd,
   Dart setEightD). renderBlock calls eightD_.process after vinyl (passthrough when off). UI toggle
   "8D · sound moves around you" + orbit-speed slider. (Separate from "Space · room & width" reverb.)
7. VOLUME 0–11: slider min 0 div 11; FilePlayer.setVolumeLevel clamp `<0->0` (volumeGain(0)=0 already).
8. HARDWARE VOLUME: MainActivity.onCreate sets volumeControlStream=STREAM_MUSIC so phone volume buttons
   control media (works screen-off via OS routing). No MediaSession yet (future for lockscreen controls).
Spanish added for all new strings. analyze clean; APK + Windows built + pushed.
- ROUND 2 (2026-06-14): (1) VOLUME ROUTING: native default Android stream was UNSET so phone volume
  buttons didn't reach our output. Set cfg.aaudio.usage=media + cfg.opensl.streamType=media on ALL
  playback devices (FilePlayer, DriftEngine, SceneEngine, AudioOutput, VoiceEngine) + kept
  volumeControlStream=STREAM_MUSIC. Now hardware buttons control media volume (= our output). (2) SLOW
  LOAD + (5) STUTTER: Kotlin cacheUri/queryAudio/albumArt now run on a 2-thread Executor (io) and reply
  via runOnUiThread — file I/O no longer blocks the platform main thread (the prefetch copy was the
  mid-song stutter). FilePlayer.loadFile reserves the buffer from get_length_in_pcm_frames (no realloc
  churn). _playIndex now sets _current+_showList OPTIMISTICALLY before the await so taps feel instant,
  with `gen != _playGen` re-checked after decode. (3) EQ HIGHLIGHT: built-in EQ chip selected via
  _eqMatches(curve) so it lights up even when the curve came from a saved mix. (4) SCROLL-TO-TOP:
  ScrollController on the ListView + _scrollTop() (jumpTo 0 post-frame) on chip/album/genre/artist
  taps, drill-back, and Browse — opening a new album shows its top.
- ROUND 3 (2026-06-14): user keeps hardware vol + app vol SEPARATE (likes the extra headroom — no
  change). Volume slider now shows numbers 0–11 under each notch (current highlighted purple); label
  shortened to 'Volume'. _scrollTop now double-jumps (post-frame x2) to reliably land at top after
  album-art reflow. _prefetchList(tracks,4) caches an opened album/genre/artist's first 4 tracks in the
  background (Kotlin io threads) so tapping/Play-all after switching albums is near-instant (cold-load
  copy already done; only decode remains). NOTE: per-tap decode still runs on the Dart isolate — if lag
  persists on arbitrary mid-album taps, next step = background-isolate or streaming decode in FilePlayer.
- ROUND 4 — ASYNC NATIVE DECODE (2026-06-14): the per-tap decode was the last UI-freeze. FilePlayer now
  has loadAsyncAndPlay(path): bumps atomic loadGen_, spawns a detached std::thread that decodeFile()s on
  a worker (aborts mid-decode if loadGen_ changed -> rapid skips cancel stale loads), then under mtx_
  move-swaps bufL_/bufR_ and, if not already playing, calls start(). If ALREADY playing, the running
  device just picks up the new buffer -> the OLD track plays until the new one is ready = NO freeze, NO
  silent gap. decodeFile refactored (shared by sync loadFile + async); decodes straight to deinterleaved
  L/R with reserve. capi sg_music_load_play_async; Dart SgMusicEngine.loadAndPlayAsync. _playIndex now
  calls loadAndPlayAsync (no await on decode), sets _playing optimistically + _duration=0; _tick picks up
  e.duration once decode completes. Pin media stream + prefetch + numbered volume all still in. APK built
  + pushed; analyze clean. (Windows DLL not rebuilt this round — phone-focused; rebuild before desktop test.)
- ROUND 5 — INSTANT SKIP (2026-06-14): user wanted skip to STOP the current song the instant the button
  is pressed (not play through the decode). FilePlayer.silenceNow() (capi sg_music_silence, Dart
  silenceNow) sets loaded_=false+playhead_=0+total_=0 -> renderBlock outputs silence immediately, device
  keeps running. _playIndex calls e.silenceNow() at the very top (before the cache-copy await) so audio
  stops + now-playing info updates instantly; new track decodes async and slots in when ready.
  loadAsyncAndPlay also silences (loaded_/total_=0) at call so duration shows 0 during load (no old-length
  flash); _tick picks up real duration on swap. Ticker 300ms->200ms (snappier elapsed time). Prefetch
  now caches BOTH neighbors (_prefetchNeighbors) so back is as instant as forward. APK built + pushed.

## Social media campaign — 60-day (2026-06-14)
Mirrors the Practical Path social_ready workflow. Generator: marketing/generate_social_calendar.py
(edit content pools at top + re-run). Output: social_ready/day-01..60/ each with _TODAY.txt + video/
(*.txt = 9:16 shot SCRIPT + paste-ready CAPTION; no .mp4 — user films/screen-records) + x/ (*.txt
paste-ready) + pinterest/ (*.png branded quote card via Pillow + *.txt caption). Cadence 2 video/3 X/4
pin per day (matches Practical Path). Content pools rotate so nothing clusters. Destination link =
https://practicalpathpdfs.com/apps/sounds-good/ . Pin images 1000x1500 dark->purple gradient + lotus +
headline + wordmark/tagline/url (Segoe UI). Pools: 30 video concepts, 60 X posts, 20 pin headlines —
all selling-point driven (no-subscription, offline/private, 3D spatial, 432 retune, composer, sleep
timer, tone sets, voice, MP3 export, customize-your-vibe). Compliance: experiential framing, NO health
claims. Also POSTING_PLAN.csv + README.txt. Pillow 12.2 + ffmpeg 8.1 (on PATH) confirmed.
- BRANDED VIDEOS (2026-06-14): marketing/generate_videos.py renders 1080x1920 H.264+AAC MP4s via Pillow
  frames piped to ffmpeg (fade + slow zoom motion). Outputs to marketing/video_assets/: intro.mp4 (3s),
  outro.mp4 (3.5s, lotus+wordmark+tagline+"Coming soon to Google Play"+url), and vid-<slug>.mp4 (one per
  video concept, ~13s = intro->hook->caption->outro). Silent track (add audio on upload). generate_
  social_calendar.py now COPIES the matching vid-<slug>.mp4 into each day's video/ folder beside the
  .txt (script+caption). So each day-NN/video/ has real postable .mp4s now. Run order: generate_videos.py
  THEN generate_social_calendar.py.
- EXPANDED (2026-06-14): video pool now 42 concepts (added relatable/tutorial/voice-cleanup/pomodoro/
  album-art/montage/compare/sunday-reset/space-reverb/rate-my-mix/asmr-waterfall/gift). Added INSTAGRAM
  FEED content type: render_square() makes 1080x1080 branded cards (same look as pins), 1/day into
  day-NN/instagram/ (offset into PINS pool by len/2 so it differs from that day's pins), ig_caption_text
  uses "Link in bio" (IG captions can't link). RECORDING_GUIDE.txt (in marketing/, copied into
  social_ready/ each build) = how to screen-record app + stitch intro/outro (CapCut or ffmpeg one-liner).
  Cadence now 2 video/3 X/4 pin/1 IG per day.

## Social: waveform scrub + PP-matched videos & captions (2026-06-14)
- WAVEFORM REMOVED from all user-facing literature (feature was dropped; Playground has no waveform
  picker, _waveform just defaults to sine internally). Fixed 3 marketing pool strings in
  generate_social_calendar.py (video demo-playground caption, X post, build-binaural pin desc) ->
  carrier/beat/per-channel-volume instead. Confirmed NONE in app UI copy, store docs, or the
  practicalpathpdfs.com site. (Word still in C++ engine + internal architecture/brief specs — not public.)
- VIDEOS rewritten to MATCH Practical Path format exactly (marketing/generate_videos.py): narrated
  brand-card videos via free edge-tts (en-US-AndrewNeural, +5%), hook->message->CTA slides, 1080x1920
  H.264+AAC, ffmpeg concat with slide durations = narration length. Sounds Good purple: top rail +
  "SOUNDS GOOD" mark, big centered text, footer rail "Customize your vibe" + url, deep-purple CTA card.
  build_script(v) = [Slide(hook,hook), Slide(caption,default), Slide("Coming soon to Google Play",cta)].
  Dropped the old animated lotus/intro.mp4/outro.mp4 + RECORDING_GUIDE (PP videos are self-contained).
- VIDEO CAPTION .txt now matches PP exactly: "{caption} {URL_CLEAN}\n\n{hashtags}\n" (link woven inline,
  blank line, one hashtag line — NO separate URL line). URL_CLEAN=practicalpathpdfs.com/apps/sounds-good.
- Run order: python marketing/generate_videos.py (needs internet for edge-tts) THEN
  generate_social_calendar.py. edge_tts 7.2.8 + ffmpeg 8.1 on PATH.
- ROUND 2 (2026-06-14): X + PINTEREST captions now match PP format too. x_file_text(post,idx): strips
  any inline URL, then body\n\n{URL}\n\n{2 short hashtags from X_TAGS} (URL on own line — works on
  YouTube too where links aren't clickable pre-verification). pin_caption_text: "{headline}. {desc}
  {hashtags}\n\n{URL}" (one paragraph + blank + url line, exactly like PP). BOTH VIDEO STYLES now ship
  per slot: narrated vid-NN-slug.mp4 (generate_videos.py -> video_assets/) AND the ORIGINAL animated
  lotus vid-NN-slug-motion.mp4 (generate_videos_motion.py -> video_assets_motion/, silent, intro/outro
  bumpers included there too). Calendar copies both + writes a caption .txt beside each. Run order if
  refreshing: generate_videos.py + generate_videos_motion.py, THEN generate_social_calendar.py.

## App polish round (2026-06-14): volume / ambience / composer length / sheets
1. UNIFIED VOLUME: new shared lib/widgets/volume_bar.dart (VolumeBar: "VOLUME" label + 0–11 slider,
   11 divisions, numbered 0–11 row, current highlighted purple — identical to My Music). Replaced the
   volume slider on EVERY page (playground, tones/ToneControls used by Solfeggio+Chakra, drift, voice,
   composer, music). Native setVolumeLevel clamps changed `<1->1` to `<0->0` in AudioCore/DriftEngine/
   SceneEngine/VoiceEngine/FilePlayer so 0 = silent (volumeGain(0)=0 already).
2. AMBIENCE: Voice background picker now has all 5 scapes (None/Rain/Ocean/Raging river/Waterfall/Warm
   drone). VoiceEngine.setBackground clamp raised 2->4. Composer already had all 5.
3. COMPOSER TRACK LENGTH + RULER: added _trackLen (default 300s) with a "TRACK LENGTH" chip row
   (1/2/5/10/20/30 min...) at the top. _sessionLen now = _trackLen (>= any layer end). Layer Start/Stop
   sliders max at _trackLen. Bottom transport now: big m:ss / total clock (purple) + −1s/+1s nudge
   buttons (_nudge) + a _TimelineRuler (CustomPaint _RulerPainter: nice-interval gridlines w/ m:ss
   labels + playhead marker) + the drag slider.
4. BOTTOM SHEETS: export "Save your mix" sheet (export_flow.dart) now SafeArea(top:false) +
   SingleChildScrollView so the save button isn't cut off by the nav bar. Composer _addToneSheet now
   isScrollControlled + SafeArea(top:false). (Other sheets already had SafeArea.)
analyze clean; APK built + pushed.

## App polish round 2 (2026-06-14): playlist mix / stutter / loop / composer time
1. PER-PLAYLIST MIX: MusicPlaylist gained `MixPreset? mix` (music_library.dart imports tune/eq_preset;
   json migration-safe). _playQueue(queue,index,{mix}) applies it via _applyMixPreset before play;
   normal library play passes no mix (keeps last-used). Playlist UI: "Set playlist mix" -> sheet to pick
   a saved mix, snapshot current settings (_currentMix), or remove. Play all/Shuffle/tap pass pl.mix.
   subtitle shows the mix name.
2. STUTTER/"squished" fix: FilePlayer now BYPASSES the Signalsmith pitch shifter (an FFT) when not
   retuning (tuningA==440 && cents==0 -> pitchBypass_, just copies src->out). setTuning/setCents recompute
   the flag + pitch_.reset(). Removes heavy per-block CPU + the FFT artifacts on normal playback. (<cmath>)
3. SKIP WRAP: _next() (manual) now wraps last->first ((cur+1)%len); _prev wraps first->last. Natural
   end-of-track uses new _advance() (respects loop).
4. LOOP: _loop 0=off/1=song/2=album, transport button cycles (repeat / repeat_one icons, accent when on).
   _advance: loop song replays current; loop album wraps to 0 at end; off stops at end.
5. COMPOSER TYPE-IN LENGTH: TRACK LENGTH row has an ActionChip (clock) -> _editTrackLength dialog
   (min + sec fields) for an exact length. _isPresetLen drives the chip label.
6. COMPOSER PRECISE TIME SLIDERS: _trackSlider sec mode is now a 2-row layout (label+value, then
   −1s / full-width Slider / +1s nudge); shows m:ss via _fmtT.
Native volume clamps `<1->1`->`<0->0` (AudioCore/Drift/Scene/Voice/FilePlayer) from prior round stay.
Spanish added. analyze clean; APK built + pushed.

## 432 retune is now OFFLINE-rendered (2026-06-14) — the real stutter fix
User clarified: they mostly play at 432 (the flagship retune), so the realtime pitch path is the one
that must be pristine. Pitch bypass-when-440 didn't help that. REWROTE FilePlayer so the tuning shift is
baked into the buffer at LOAD time on the background thread (zero realtime pitch cost -> no stutter/squish
at 432):
- Removed the realtime PitchShifter member + per-block pitch_.process; renderBlock now always copies
  src->out (pitch already in the buffer).
- spawnLoad(path, preservePos): decode orig -> if factor!=1 renderPitchOffline() (local Signalsmith
  stretch, chunked, skips latency) -> swap. loadAsyncAndPlay stores curPath_ + spawnLoad(false).
- setTuning/setCents: only when the value actually CHANGES (guard), re-render the current track via
  spawnLoad(curPath_, true) preserving the playhead — old audio keeps playing until the retuned buffer
  is ready (smooth). EQ/space/volume/8D stay realtime (no reload).
- currentFactor() = (tuningA/440)*2^(cents/1200). New tracks auto-apply the current tuning at load.
- Tradeoff: ~1-2s to retune a track (background, smooth) + transient ~2x buffer memory during render
  (fine for songs; a 1hr file at 432 would be heavy). loadFile (sync, tests) left decode-only.
- REVISION (2026-06-14): user reported tuning-change STOPPED/reset/caught-up + a residual squish blip.
  Fixed: spawnLoad(preservePos=true) (a tuning change) NO LONGER silences/zeroes up front — the current
  track keeps playing untouched and the retuned buffer swaps in at the LIVE playhead (same length), so
  the pitch change is seamless (no reset, no silence, no time-bar jump). eq/reverb/8D only reset on a NEW
  track (!preservePos), not on a mid-track swap (avoids a click). renderPitchOffline now applies a ~30ms
  fade in/out to the rendered buffer to mask the pitch shifter's warm-up/tail transient (the start/end
  "blip").
- GAPLESS PRELOAD (2026-06-14): user reported ~4-5s gap song1->song2 (next song only decodes+432-renders
  at end) + tiny mid-song glitches. Added double-buffer preload to FilePlayer: nextL_/nextR_/nextTotal_/
  nextReady_/nextGen_/justAdvanced_. preloadNext(path) decodes (+pitch-renders) the NEXT track on a
  LOW-PRIORITY worker (setpriority nice+10 on Android, yield per chunk in renderPitchOffline) so it
  doesn't starve audio. renderBlock fills the block sample-accurately and, when the current track ends
  mid-block AND nextReady_, move-swaps the preloaded buffer in and keeps filling -> TRUE gapless;
  sets justAdvanced_. advanceToPreloaded() = manual instant swap; takeAdvanced() polled by Dart.
  decodeFile now takes std::atomic<int>& genRef (loadGen_ for main, nextGen_ for preload) so they don't
  cancel each other. capi: sg_music_preload/clear_preload/advance_preloaded/take_advanced. Dart:
  preloadNext/clearPreload/advancePreloaded/takeAdvanced. music_page: _preloadedIndex + _upcoming()
  (loop-aware: song=none, album wraps, off stops) + _preloadUpcoming() (resolves cache path, calls
  preloadNext); called after _playIndex, on loop toggle, on tuning change, on _applyMixPreset. _tick
  uses takeAdvanced() to catch the UI up after a native gapless advance (then re-preloads); end-of-track
  with no preload handles loop-song (seek 0) / off-last (stop). Manual _next uses advancePreloaded when
  the target == _preloadedIndex (instant) else _playIndex. APK built + pushed.
- FIX REGRESSIONS (2026-06-14): the preload round broke auto-advance/album-loop (songs STOPPED at end
  when preload wasn't ready) + slow loads at 432.
  - ADVANCE FALLBACK (critical): _tick end-of-track now ALWAYS advances — loop-song seek 0; else
    next=current+1 (or 0 if album-loop) -> _playIndex(next); only _stop() on off+last. Gapless path
    (takeAdvanced) still handles the smooth case; this is the fallback when the next wasn't pre-rendered.
  - PROGRESSIVE 432 RENDER (fast start): FilePlayer added rendered_ (frames pitched so far) + rendering_.
    New retuned track: buffer reserved, loaded_=true with rendered_=0, device starts; a worker pitch-
    renders chunk-by-chunk APPENDING under lock (rendered_+=), so playback begins after a fraction of a
    second instead of after the whole-song render. renderBlock reads up to rendered_ (brief silence-wait
    if render lags; render is faster than realtime so rare). Tuning change (preservePos) still renders
    fully off-to-the-side then swaps (old plays meanwhile). 440 = decode-only (instant).
  - Preload now triggered from _tick at ~25% into the song (not at _playIndex) so the next track's
    render doesn't compete with the current track's start (reduces mid-song hiccups). Worker nice+5.
  - rendered_/rendering_ kept consistent in silenceNow, loadFile, advanceToPreloaded, gapless swap.
- APP BAR REDESIGN (2026-06-15): the lotus glyph IS the menu button now — it sits top-left (leadingWidth
  60, 40px) and opens the drawer; the hamburger is gone and the top-right lotus+info-eye are removed, so
  the page title gets the full width. "About & safety" moved into the drawer Help section as a plain
  ListTile (Navigator.pop + showDisclaimerDialog) — it's not a page, so not a NavigationDrawerDestination.
- MID-SONG BLURB FIX (2026-06-15): the next-track preload's full-song FFT pitch render (renderPitchOffline)
  ran flat-out on a core mid-song (yield doesn't throttle) → occasional audio underrun. Now it sleeps 2ms
  per 8192-chunk (preload + tuning-change paths only; the progressive new-track render still uses yield to
  stay ahead of the playhead). Plus the music device buffer was deepened (period 40ms ×8 = ~320ms) for
  spike headroom. Loop/playthrough/gap were already good per user.
- PROGRESSIVE DECODE (2026-06-15): first-play / non-adjacent skip / album-switch were slow because
  decodeFile decoded the WHOLE file before playback. spawnLoad's new-track path now opens an ma_decoder
  directly and streams: device starts immediately (rendered_=0), a worker reads decode chunks and appends
  them (440: raw; 432: through a per-load PitchShifter with latency-skip + fade) under lock incrementing
  rendered_, so audio begins after the first chunk instead of after the full decode. total_ seeded from
  ma_decoder length (pitch shift preserves duration), finalized to actual written at EOF. preservePos
  (tuning-change) path still decodes fully + renders off-to-the-side + swaps at live playhead. Device
  buffer trimmed 320ms→180ms (period 30×6) so first sound isn't delayed by buffer fill. MediaStore
  cacheUri already skips re-copy when the cache file exists, so replays are copy-free.
- LANGUAGES (2026-06-15): added Russian (_ru) + Thai (_th) full translation maps in l10n.dart (key parity
  with _es, generated by two subagents, disclaimers translated faithfully/unsoftened). supported +=
  ru,th; tr() switch handles them; drawer language picker is now a Wrap (English/Español/Русский/ไทย) so
  chips flow to a 2nd line. Thai renders via Android's Noto fallback. Total 4 languages.
- LAST-USED MIX PERSISTS (2026-06-15): MixPresetStore gained saveLast/loadLast (single key
  sg_mix_last_v1). music_page restores it in initState (sets tuning/eq/space/8D/bed + _pushFx, no
  playback) so the player reopens with the EQ/tuning still dialed in. Saved debounced via a _mixDirty
  flag persisted at the top of _tick (runs even while paused); _markMixDirty() called from every mix
  control (tuning chips, EQ sliders, EQ presets, _applyMixPreset, space/8D toggles+sliders, _pushBed).
- IMMEDIATE TUNING CHANGE (2026-06-15): switching 432/440/444 mid-song used to render the WHOLE file
  off-to-the-side then swap (~seconds of old tuning, then a jump 'later in the song'). New
  FilePlayer::spawnRetuneInPlace() re-pitches the CURRENT buffer IN PLACE starting at the live playhead
  (audible region first, 15ms boundary fade to mask the switch), then backfills [0,playhead) so seek-back
  is retuned too. Buffer stays full-length/playable (rendering_ stays false → no stall). setTuning/setCents
  now call it. Guard: if a progressive load is still streaming (rendering_), falls back to spawnLoad(_,true).
  Uses loadGen_ so a new track load cancels an in-flight retune (and vice-versa) cleanly.
- FOOTER BANNER (2026-06-15): the per-page bottom disclaimer text (under the divider) was replaced on
  every content page (Playground, My Music, Solfeggio, Chakra, Sleep·Drift, Voice, Composer) with the
  "Sounds Good" feature-graphic banner via new widget lib/widgets/brand_footer.dart (ClipRRect + AspectRatio
  1024/500 over assets/branding/feature_graphic.png, the 1024×500 image the user saved). Divider kept; banner
  sits under it. All those disclaimer texts moved into the How-to-use (guide) page under a new collapsible
  "Safety & disclaimers" card (_Disclaimer rows, page-labeled); strings kept byte-identical (consts in
  guide_page.dart + imported kChakra/kSolfeggioDisclaimer) so tr() lookups still match. 'Safety & disclaimers'
  added to es/ru/th. chakra/solfeggio disclaimers also still in their "About these tones" dialogs.
  - GOTCHA FIX (2026-06-15): the banner showed blank because pubspec listed branding PNGs individually;
    feature_graphic.png wasn't bundled. Fixed by registering the whole `assets/branding/` folder. Any new
    image dropped in that folder is now bundled automatically.
- MY MUSIC TAB ORDER (2026-06-15): chips reordered to Playlists, Albums, Artists, Genres, Songs and the
  default view is now Playlists (_view=4). The integer→view mapping (0=Songs 1=Albums 2=Artists 3=Genres
  4=Playlists) is unchanged — only the chip display order and default differ — so all mode-keyed body
  logic stays correct.
- LOCK-SCREEN MEDIA CONTROLS (2026-06-15, phone/Android only): added a notification + lock-screen media
  control for My Music. PURELY ADDITIVE — mirrors the player, does NOT play audio (the C++ FFI engine still
  does). Native (framework APIs, no new Gradle deps): MediaController.kt = a MediaSession (object singleton)
  + MediaService (foreground service, type mediaPlayback). MediaController holds title/artist/album/art/
  duration/position/playing; applyToSession() sets MediaMetadata + PlaybackState (actions PLAY/PAUSE/NEXT/
  PREV/SEEK/STOP) so the Android 13+ system lock-screen controls render; buildNotification() = MediaStyle
  notification (smallIcon ic_stat_lotus = white lotus silhouette generated at all densities; largeIcon =
  album art bitmap; prev/playpause/next actions via PendingIntents to the service). Session callback +
  notification buttons both forward to Dart. MainActivity adds channel 'sounds_good/media_session' (Dart→
  native 'update'/'hide'; native→Dart 'action'/'seek') + startMediaService(). Manifest: FOREGROUND_SERVICE,
  FOREGROUND_SERVICE_MEDIA_PLAYBACK, POST_NOTIFICATIONS + the <service> (foregroundServiceType=mediaPlayback).
  Dart: lib/audio/media_session.dart (MediaNotification.update/hide/onAction/onSeek/ensurePermission). Wired
  in music_page: _syncMedia() on play/pause/togglePlay/playIndex/next(gapless)/prev/stop/stopReset/stopForBus/
  restoreNowPlaying + when duration loads in _tick + gapless auto-advance; onAction routes to the transport
  methods; ensurePermission() on first play (Android 13+ notif permission). System controls update via
  applyToSession even if the FGS can't (re)start in background (startForegroundService is try/caught).
  NEEDS DEVICE VERIFICATION by user (can't see the lock screen via adb): play a song → GRANT the notification
  prompt → lock screen / shade should show art + lotus + transport. Builds + installs + launches clean.
- MEDIA CONTROL REWORKED TO CUSTOM NOTIFICATION (2026-06-15): user rejected the system media widget because
  it forced the output-switcher / "cast / This device" chip (top-right), a phone-speaker swap, and a volume
  slider — all SystemUI that can't be removed while a MediaSession exists. So MediaController.kt now uses a
  PLAIN custom Notification (NO MediaSession, NO MediaStyle): lotus small icon + album-art large icon +
  title/artist + prev/play-pause/next actions (PendingIntents → MediaService → dispatch to Dart). Removed
  the MediaSession, applyToSession, PlaybackState/MediaMetadata, and the seek bar (user didn't want one).
  MainActivity 'update' handler trimmed to title/artist/playing/artPath. TRADE-OFF (told user): without a
  MediaSession, Bluetooth/wired-headset play/pause/skip buttons no longer route to the app (side volume
  buttons still work; output never switches). Revert to MediaSession only if BT-button control matters more
  than hiding the switcher. Dart media_session.dart unchanged (extra album/duration/position args ignored;
  onSeek now dead).
- MEDIA CONTROL: MediaSession RESTORED — FINAL DESIGN (2026-06-15): the custom-notification version broke the
  lock-screen bar AND earbud routing (audio stuck on phone speaker, no switcher to route it back). KEY
  ANDROID FACT: the lock-screen control bar is produced ONLY by a MediaSession+MediaStyle, and that same
  session enables system media routing (Bluetooth earbuds) + headset transport buttons — the output-switcher
  chip is part of the same widget and CANNOT be hidden. So MediaController.kt is back to MediaSession +
  MediaStyle, plus setPlaybackToLocal(USAGE_MEDIA) so it defaults to the active media device not the speaker.
  The output switcher returns by necessity; it defaults to the connected earbuds. MainActivity 'update'
  restores applyToSession + duration/position. Net: lock bar + earbuds + BT buttons, with the unavoidable
  switcher — this is the accepted final design.
- "MIX" → "TRACK" WORDING (2026-06-15): user wants the word "mix" called "track" everywhere user-visible
  ("that's the name of a song/recording"). Changed all visible strings (kept code identifiers MixPreset/
  _mixStore/_activeMix/storage keys UNCHANGED): export sheet (Save your track / Renders your current track…/
  Rendering your track…/ My track), composer (Play track / Add to track / "into a meditation track" / Tap to
  add to your track), drift (Save track to phone / over the track / My sleep track), My Music effects panel
  (Track · tune & effects / Saved tracks / Save this track / Name this track… / Playlist track / Set playlist
  track / Remove track (use last-used) / "· track: name"), guide ("music tracks" / "custom sleep track"),
  upgrade bullet ("My Music track studio"). New track-labels translated in es/ru/th; long strings fall back
  to English. NOTE: My Music's effects "mix" presets are now also called "track" per the user's "every word".
- TONES PAGES: SPACE CONTROL (2026-06-15): Solfeggio + Chakra (shared tone_player.dart) now have a
  "Space · room & width" toggle + amount slider in ToneControls. SceneEngine already has a room reverb
  (reverbAmount, fed by every layer's revSend); TonePlayer.setSpace/setSpaceAmount map the 0..1 slider to
  reverbAmount 0..2 (default on at 0.5 ≈ the prior default room). Each page has its own TonePlayer → independent.
- SLEEP CUSTOM TIMER (2026-06-15): drift timer chips gained a "Custom…" chip → _editTimer dialog (type
  minutes, clamp 0..600) + _isCustomTimer getter (true when _timerMin isn't a preset). New l10n 'Custom
  timer'/'Minutes'.
- DESKTOP ICON RESET-PROOFING (2026-06-15): after a PC restart the shortcut reverted to the generic icon
  (Windows icon-cache rebuild dropped it; the exe still embeds the lotus). Fix: copied app_icon.ico to
  %LOCALAPPDATA%\SoundsGood\sounds_good.ico and pointed the desktop shortcut's IconLocation at that standalone
  .ico (more cache-stable than exe,0). NOTE: the harness sandbox BLOCKS `del` of the IconCache db, so the
  aggressive cache rebuild can't be scripted — used ie4uinit -show. If it reverts again, a fresh .ico-path
  shortcut + sign-out/in is the fallback.
- SLEEP/DRIFT: SPACE + SOUNDSCAPE VOLUME + EXPORT-CRASH FIX (2026-06-15): (1) Added "Space · room & width"
  (reverb) to DriftEngine — Reverb member + setSpaceEnabled/setSpaceAmount, applied in renderBlock (mid/side
  widen + reverb.processAdd at amt*0.55) over the whole mix before master/limiter; tone now mixed BEFORE
  Space so reverb covers it. capi sg_drift_set_space/_space_amount; FFI space/spaceAmount; UI gated toggle +
  slider. (2) Independent SOUNDSCAPE volume: DriftEngine scapeGain_ (SmoothedValue, default 1.0) + setScapeLevel;
  scape now rendered into a scratch buffer and added * scapeGain (was added raw). capi sg_drift_set_scape_level;
  FFI scapeLevel; UI "Soundscape level" slider shown when a scape is selected. (3) EXPORT CRASH (Sleep "save"
  killed the app) — root cause: export ran SYNCHRONOUSLY on the UI thread → long render froze the app → Android
  ANR-kill. Fix: SgDriftEngine.exportMp3Async + SgSceneEngine.exportMp3Async run the render on a background
  isolate (Isolate.run; pass _handle.address + re-open lib + Pointer.fromAddress). runExportFlow's `export`
  callback is now `Future<bool>` and awaited; composer + drift pass exportMp3Async. New l10n 'Soundscape level'.
- COMPOSER PLAYBACK + EXPORT TWEAKS (2026-06-15): (1) Playback now AUTO-STOPS at the end of the track — in
  _tickOrbit, when _pos >= _sessionLen it stops the engine, seeks 0, releases the bus, sets _pos=0 &
  _playing=false (was running on forever past the set length). (2) Composer export button renamed "Save mix
  to phone" → "Save track to phone (MP3)" ("all recordings are tracks"); Sleep/Drift keeps "Save mix".
  (3) runExportFlow gained optional fixedSeconds / sheetTitle / sheetSubtitle: the Composer passes
  fixedSeconds=_sessionLen (+ "Save your track" wording) so the export sheet NO LONGER shows a length picker
  (length is already set on the timeline); Sleep/Drift passes nothing → keeps the length picker + "mix"
  wording. renderSeconds = fixedSeconds ?? opts.minutes*60. New l10n: 'Save track to phone (MP3)',
  'Save your track', 'Renders your track to an MP3…' (es/ru/th).
- MP3 EXPORT: REAL "SAVE TO…" LOCATION PICKER ON ANDROID (2026-06-15): the export used to dump the MP3 into
  the app's PRIVATE documents dir (not user-retrievable) and only offer Share — no location choice. Now on
  Android runExportFlow uses the Storage Access Framework: native channel 'sounds_good/saf' (MainActivity)
  → 'pickSaveUri' launches ACTION_CREATE_DOCUMENT (system Save-to dialog; user picks internal/SD/Downloads/
  Drive + filename, returns a content URI via onActivityResult/pendingSaf) → Dart renders the MP3 to a temp
  file → 'writeUri' copies temp→chosen URI (returns the display name). _SavedDialog shows "Saved to the
  location you chose, as: <name>" (+ Share still works off the temp file). iOS unchanged (docs dir + share);
  desktop unchanged (file_selector getSaveLocation). New l10n 'Saved to the location you chose, as:'.
- VOICE MERGED INTO COMPOSER (2026-06-15): the standalone Voice page was removed (deleted voice_page.dart;
  dropped from home_page _titles/_pages/destinations + import — nav is now 7 entries). Voice recording now
  lives in the Meditation Composer as a "Voice" palette button → _recordVoiceSheet (modal record/stop +
  live timer using SgVoiceEngine mic capture) → on "Add to mix" it saves a WAV (new saveVoiceWav() helper
  in voice_take.dart, reuses _wavMono16) and adds it as a normal file LAYER (e.addFile) so it gets the same
  per-layer dropdown as everything else (volume/start/fade in/fade out/stop/loop/3D). Composer gained _voice
  (SgVoiceEngine) + _ensureMic(). New l10n 'Record voice'/'Add to mix' (es/ru/th). VoiceEngine.cpp already
  in the build (no native change). NOTE: the old Voice page's non-destructive clean-up/EQ/ambience/tone-bed
  extras did NOT carry over — composer voice is record→layer (the take is auto-normalized by VoiceEngine).
- PLAN — 7-DAY FREE TRIAL (user idea 2026-06-15, do at IAP-wiring time): first download = 1 week of full
  unlock, then reverts to the paywall; ONE-TIME PER GOOGLE ACCOUNT (reinstalls can't reset it). Enforcement
  MUST be via Google Play Billing (a free trial / intro offer on the product, which Google tracks per
  account) or a small license backend — NOT a local timer (resets on reinstall = the scam to prevent). Build
  it when wiring the real $19.99 purchase into purchaseFullUnlock()/restore. Rationale: a week of full use
  should lift conversion. See [[project_sounds_good_app]] pricing notes.
- PLAYGROUND PRECISE SLIDERS (2026-06-15): Carrier frequency + Beat rate sliders now have − / + nudge
  buttons (like the Composer's precise time sliders) for exact dial-in. playground_page _Slider gained an
  optional `step` param: when set it renders remove_circle_outline / add_circle_outline flanking the slider
  and snaps to the step grid ((value/step).round()*step ± step). Carrier step=1 (exact Hz), Beat step=0.1.
  Both platforms.
- SPLASH TWEAKS (2026-06-15): (1) Innermost ripple ring now starts just OUTSIDE the lotus —
  _RipplePainter minR 0.20→0.28 of box width (glyph is ~0.235 radius), so the first ring no longer cuts
  through the mark; outer rings unchanged (equidistant to 0.50). Both platforms. (2) DESKTOP splash made
  much bigger: splash.dart build() now scales every dimension by k = clamp(shortestSide*0.62, 280, 520)/280
  so it fills a large window like it fills a phone. Phone stays at the original 280 (k≈1, unchanged);
  desktop windows scale up (~1.6–1.9×). All sizes (box/glow/lotus/wordmark/tagline/spacings) multiplied by k.
- PLAYGROUND PRESET MODEL REWORK (2026-06-15): clarified the model — STARTING POINTS (curated chips) =
  Hz/band only; SAVED presets = SOUND settings only (volume/spatial/space/waveform/channels), NOT the Hz.
  The two are orthogonal and tracked by TWO independent highlight vars: _activeBand (curated) and _activeMix
  (saved). (1) Band label at top is bandFor(_beat) and updates when a starting point is tapped (band-only
  load sets _beat). (2) Highlight persistence: _apply({band}) clears only the relevant tracker — sound
  changes (volume/spatial/space → _apply()) keep the starting point highlighted; only carrier/beat sliders
  (_apply(band:true)) clear the band highlight. So tapping a starting point stays highlighted through
  volume/effect tweaks. (3) _saveCurrent stores a preset but _loadPreset(band:false) applies SOUND fields
  only (ignores carrier/beat) — so recalling a saved preset never changes the band you're on. Launch-restore
  re-highlights the matching starting point if the restored Hz matches a curated band.
- PLAYGROUND POLISH (2026-06-15): (1) Removed the "Orbital sound (headphones)" section label under the
  volume — Spatial mode + Space·room&width now show cleanly with no header. (2) Playground now PERSISTS the
  full last-used state (PresetStore.saveLast/loadLast, key sg_playground_last_v1) — saved debounced (500ms
  Timer) from _apply()/_loadPreset() and restored in initState via _pushAll (no autoplay), so it reopens
  exactly as left and stays until changed/saved. (3) Curated band chips (Delta/Alpha/…) now load BAND-ONLY
  (_loadPreset(.., band:true) → sets carrier+beat only, keeps the user's volume/spatial/space/waveform/
  channels) so switching bands no longer wipes the user's space/volume. Saved USER presets still restore
  the full snapshot. SgPreset already captures space/spaceAmount (added with the Space feature).
- PLAYGROUND "SPACE" ADDED (2026-06-15): added the Space (room reverb + width) control to Frequency
  Playground, underneath Spatial mode (an ADDITION — orbit/Spatial mode kept). AudioCore gained a Reverb
  member + setSpaceEnabled/setSpaceAmount (mirrors FilePlayer's Space: mid/side widen + reverb.processAdd
  at amt*0.55, applied in render() after the spatializer, before master+limiter). New capi sg_set_space /
  sg_set_space_amount; FFI sg_audio_ffi space/spaceAmount setters; SgPreset gained space/spaceAmount
  (back-compat). UI: SwitchListTile 'Space · room & width' + amount slider. Reverb.cpp already in both
  CMake builds (host + android) alongside AudioCore, so no build-graph change. New l10n string 'Opens the
  sound up with a sense of room.' added to es/ru/th.
- "8D" TERM DROPPED (2026-06-15): the brand term "8D" is no longer used anywhere user- or
  advertising-facing. UI labels renamed to "Orbital sound" — My Music switch ('8D · sound moves around
  you (headphones)' → 'Orbital sound'), Playground section ('Spatial · "8D" (headphones)' → 'Orbital sound
  (headphones)'), and the saved-mix subtitle ('...space, 8D and tone bed...' → '...space, orbital sound and
  tone bed...'). l10n keys+values updated in es/ru/th ("Sonido orbital" / "Орбитальный звук" /
  "เสียงหมุนรอบทิศ"). Marketing/social scrubbed: removed the #8daudio hashtag + "8d audio" SEO keyword from
  generate_social_calendar.py and all social_ready/*. IMPORTANT: this was a WORDING-ONLY change — NO
  functional/structural changes (the orbit effect, Space/room controls, etc. all work exactly as before).
  Internal code identifiers (eightD_, setEightD, sg_music_set_eightd) were intentionally LEFT AS-IS to avoid
  structural churn — they're not user-visible. ("Spatial mode" label in Playground also left as-is.)
- VOLUME IN MIX PRESETS (2026-06-15): MixPreset gained `int? volume` (nullable — older presets without it
  leave volume unchanged). _currentMix captures _volume; _saveMixPreset now reuses _currentMix(name);
  _applyMixPreset restores p.volume (when non-null) then _pushFx() pushes it; the VolumeBar onChanged marks
  the mix dirty; the last-used-mix restore in initState also applies m.volume. So saving an EQ/mix profile
  now locks in the volume too, and reopening/reapplying a preset resets volume to what was saved.

## My Music: artist thumbnails (2026-06-14)
Artists list leading icon (was generic person) now shows one of the artist's album covers via
_artThumb(_artistArtTrack(tracks), 46, fallbackIcon: person_outline). _artistArtTrack prefers a track
whose art is already resolved-present, else first. Falls back to person icon when no art. Pushed.
