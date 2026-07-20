import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../l10n/l10n.dart';
import '../../entitlements.dart';
import '../../widgets/brand_footer.dart';
import '../chakra/chakra_tone.dart' show kChakraDisclaimer;
import '../solfeggio/solfeggio_tone.dart' show kSolfeggioDisclaimer;

const _accent = Color(0xFF9D7BFF);

// Every page's safety/disclaimer wording, collected here (moved out of the page
// footers, which now show the brand banner instead). Keep these strings byte-for-
// byte identical to the originals so the translation lookups still match.
const _kPlaygroundDisclaimer =
    'For entertainment and personal experimentation only. This app produces '
    'sounds and tones. It is not a medical device and does not diagnose, treat, '
    'cure, or prevent any condition. Range names describe frequency bands people '
    'commonly explore — they are not promises of any effect. Keep the volume '
    'comfortable; consult a professional before use if you have epilepsy or a '
    'seizure disorder, are pregnant, or have a pacemaker or implanted device.';
const _kMusicDisclaimer =
    'For entertainment and personal experimentation only. Works on audio files you import '
    'from your own device — it does not access Apple Music, Spotify, or other streaming/DRM '
    'tracks. Tunings are described by sound character ("warmer, slightly lower"), not by any '
    'effect. Not a medical device.';
const _kDriftDisclaimer =
    'For entertainment and personal experimentation only. This produces sounds and tones; '
    'it is not a sleep aid or medical device and does not treat any condition. Keep the '
    'volume comfortable. Consult a professional before use if you have epilepsy or a seizure '
    'disorder, are pregnant, or have a pacemaker or implanted device.';
const _kVoiceDisclaimer =
    'For entertainment and personal experimentation only. Records and plays back your own '
    'voice layered with sound. It is not a medical device and does not treat any condition. '
    'Recordings are stored only on your device.';
const _kComposerDisclaimer =
    'For entertainment and personal experimentation only. Layers your own audio with tones and '
    'ambience. Tones are described by their range/tradition, not by any effect. Not a medical device. '
    'Use headphones for the binaural layers; keep the volume comfortable.';

/// "How to use" — an in-app guide: what each part does, creative ways to use it,
/// and what makes Sounds Great different (privacy, offline, ownership, no subs).
/// Claim-free wording (relaxation/focus framing only; never medical).
class GuidePage extends StatelessWidget {
  const GuidePage({super.key});

  @override
  Widget build(BuildContext context) {
    // const page in an IndexedStack -> rebuild on language change here.
    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(tr('Welcome to Sounds Great'),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: _accent)),
          const SizedBox(height: 8),
          Text(
            tr('Sounds Great is your personal sound studio — create tones, music '
                'tracks, meditations, and immersive 3D audio, all on your own device. '
                'Here is what you can make and what makes it different.'),
            style: const TextStyle(height: 1.45, color: Colors.white70),
          ),
          const SizedBox(height: 16),

          // The creator's recommended starting point — front and center.
          _StepsCard(
            icon: Icons.auto_awesome,
            title: tr('Creator’s suggested settings'),
            initiallyExpanded: true,
            steps: [
              tr('In My Music, open “Track · tune & effects” — or just tap “Try the creator’s settings” to apply the tuning, EQ, space and volume in one tap.'),
              tr('Set the reference tuning to 432 Hz — the whole reason this app was built.'),
              tr('Turn on Space (room & width) and open it to about 90%.'),
              tr('It starts you on the Rock EQ — a great all-rounder, far richer than flat. Switch to your genre preset any time.'),
              tr('Set the Volume to about 6 to start.'),
              tr('Play a song you love and hear the difference — then adjust anything to taste.'),
            ],
          ),

          _GuideCard(
            icon: Icons.apps_outlined,
            title: tr("What's inside"),
            points: [
              tr('Frequency Tuner — generate binaural beats; pick a band or a preset and press play.'),
              tr('My Music — import your own tracks, build playlists, and shape them: Hertz tuning (432 / 440), EQ, room space, and a tone bed underneath.'),
              tr('Solfeggio & Chakra Tones — tap to play; with the full version you can layer several at once.'),
              tr('Sleep — calming soundscapes with an optional binaural bed and a gentle timer that fades to silence.'),
              tr('Meditation Composer — record your voice, place sounds in 3D around your head, layer tones, ambience, instruments and your own audio on a timeline, then export the result.'),
            ],
          ),

          // Detailed, step-by-step how-to for each page (collapsed by default).
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(tr('Step by step: using each page'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _accent)),
          ),
          _StepsCard(
            icon: Icons.graphic_eq,
            title: tr('Frequency Tuner'),
            steps: [
              tr('Put on headphones — binaural beats work by playing a slightly different tone in each ear.'),
              tr('Tap a starting point (Delta, Theta, Alpha, Beta, Gamma). It sets the base pitch and beat for that band; the label up top shows the band you are in.'),
              tr('Press Play to start the sound, Stop to end it.'),
              tr('Fine-tune with the Carrier (base pitch) and Beat rate (the difference between ears) sliders — or use the − / + buttons to dial exact values.'),
              tr('Turn on Space for a sense of room and width.'),
              tr('Set the Volume (0–11).'),
              tr('Tap Save to name and store your sound settings. Starting points (the Hz/band) and saved presets (your sound settings) are kept separate, so recalling one never changes the other.'),
            ],
          ),
          _StepsCard(
            icon: Icons.library_music_outlined,
            title: tr('My Music'),
            steps: [
              tr('Add your music: on the phone tap "Scan device for music" and allow access — it finds everything on the device, including your SD card. On desktop use Import files or Import folder.'),
              tr('Browse with the tabs: Playlists, Albums, Artists, Genres, Songs. Tap an artist to see their albums, then an album to see its songs.'),
              tr('Tap a song to play. Use the transport row — previous, play, pause, stop, next, and loop — and drag the timeline to jump around.'),
              tr('Long-press a song (phone) or right-click it (desktop) to add it to a playlist or remove it from the app.'),
              tr('Open "Track · tune & effects" to shape the sound: Hertz tuning (432 Corrected / 440 Standard), EQ presets and a 6-band EQ, Space (room & width), a Tone bed under the music, and Volume.'),
              tr('432 Hz (Corrected) is a touch warmer and lower than the 440 Standard; the change applies right at the playhead.'),
              tr('Tap Save to store a named setting — it keeps tuning, EQ, space, tone bed and volume together. The active setting lights up so you can see what is on.'),
              tr('Give a playlist its own setting: open or play the playlist and its setting loads automatically; play any non-playlist song and your everyday (global) setting returns.'),
            ],
          ),
          _StepsCard(
            icon: Icons.grid_view_rounded,
            title: tr('Solfeggio & Chakra Tones'),
            steps: [
              tr('Tap a tone to play it; tap it again to stop.'),
              tr('With the full version, tap several tones to layer them together.'),
              tr('Use the controls below: Volume, an optional binaural overlay, Space (room & width), and an auto-stop timer.'),
              tr('Tap a tone’s info for its background and tradition.'),
            ],
          ),
          _StepsCard(
            icon: Icons.bedtime_outlined,
            title: tr('Sleep'),
            steps: [
              tr('Choose a soundscape (Rain, Ocean, Raging river, Waterfall, Warm drone) — or pick None to drift off to just your own track.'),
              tr('Optional layers: turn on the binaural bed and set its level, add a tone, or drop in your own audio file.'),
              tr('Adjust the Soundscape level, add Space (room & width), and set the Volume.'),
              tr('Set the timer (a preset or Custom…). It tapers gently down to silence rather than cutting off.'),
              tr('Press Begin to start, Stop to end. You can also Save your sleep track to your phone as an MP3.'),
            ],
          ),
          _StepsCard(
            icon: Icons.layers_outlined,
            title: tr('Meditation Composer'),
            steps: [
              tr('Set the track length at the top — pick a preset or type an exact time.'),
              tr('Add layers: Tones, Binaural, Ambience (soundscapes), Instruments, your own audio file, or Voice — record straight into the app.'),
              tr('Each layer is a track card: set its Volume, Start time, Fade in, Fade out, Stop at, and Loop.'),
              tr('For 3D placement, turn on a layer’s 3D, then drag its dot on the top-down stage to position it around your head. The Height slider sets above/below, and Auto-orbit makes it circle you.'),
              tr('Use the Space slider for the size of the room.'),
              tr('Press Play to preview and scrub the timeline; playback stops on its own at the end.'),
              tr('Save the track, and use "Save track to phone (MP3)" to choose where it goes. The file is yours to keep, share, or use however you like.'),
            ],
          ),
          _StepsCard(
            icon: Icons.menu_open,
            title: tr('Getting around'),
            steps: [
              tr('Tap the lotus in the top-left to open the menu and switch pages.'),
              tr('Your music keeps playing as you move between pages; it only stops when you start a sound on another page.'),
              tr('Change the language any time from the menu (English, Español, Русский, ไทย).'),
              tr('Headphones are recommended for binaural beats and 3D spatial audio — that is where they come alive.'),
            ],
          ),

          _GuideCard(
            icon: Icons.volume_up_outlined,
            title: tr('The volume — a two-stage amp'),
            points: [
              tr('The volume bar (0–11) is like the power setting on an amplifier — it sets how hard the app drives the sound. Your phone’s own volume buttons then control the actual up-and-down loudness on top of that.'),
              tr('Lower on the bar (around 6) gives strong, clean clarity with plenty of headroom; push it toward 11 to really supercharge headphones, home speakers, or a DJ rig.'),
              tr('It behaves the same through whatever you are playing on — earbuds, headphones, home speakers, or a bigger system.'),
              tr('Keep the overall volume comfortable for your ears.'),
            ],
          ),

          _GuideCard(
            icon: Icons.lightbulb_outline,
            title: tr('Creative ways to use it'),
            points: [
              tr('Build your own guided meditation or relaxation session.'),
              tr('Wind down at night with a custom sleep track and timer.'),
              tr('Make focus or study soundscapes.'),
              tr('Record affirmations or notes in your own voice.'),
              tr("Sound-design a children's story or an audiobook — add ambience, effects, and 3D placement."),
              tr('Tune your music to 432 Hz, or shape it with EQ and room space.'),
              tr('Design custom binaural or tone sessions for relaxation or focus.'),
            ],
          ),

          _GuideCard(
            icon: Icons.verified_outlined,
            title: tr('Why Sounds Great'),
            points: [
              tr('No subscription, ever — unlock everything once and it is yours.'),
              tr('Works fully offline — no internet connection needed.'),
              tr('Your privacy is built in — nothing is uploaded and nothing is shared.'),
              tr('Everything you create stays on your device — and is yours to keep, share, or sell.'),
              tr('Real 3D spatial audio places sound all around you on any headphones.'),
              tr('Volume goes to 11 with a built-in limiter, so louder still sounds clean.'),
            ],
          ),

          // Cross-promo: point phone users to the desktop version (a separate
          // product on the website). Hidden on desktop (you're already there).
          if (!Entitlements.isDesktop)
            Card(
              child: ListTile(
                leading: const Icon(Icons.computer, color: _accent),
                title: Text(tr('Also on Windows')),
                subtitle: Text(tr('Get the full desktop studio at practicalpathpdfs.com')),
                trailing: const Icon(Icons.open_in_new, size: 18, color: Colors.white54),
                onTap: () async {
                  final u = Uri.parse('https://practicalpathpdfs.com/apps/sounds-great/');
                  if (await canLaunchUrl(u)) await launchUrl(u, mode: LaunchMode.externalApplication);
                },
              ),
            ),

          // Safety & disclaimers — the per-page footers moved here so they all
          // live in one place (collapsed by default; it's reference text).
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.shield_outlined, color: _accent),
              title: Text(tr('Safety & disclaimers'), style: const TextStyle(fontWeight: FontWeight.w600)),
              childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              children: [
                _Disclaimer(tr('Frequency Tuner'), tr(_kPlaygroundDisclaimer)),
                _Disclaimer(tr('My Music'), tr(_kMusicDisclaimer)),
                _Disclaimer(tr('Solfeggio'), tr(kSolfeggioDisclaimer)),
                _Disclaimer(tr('Chakra'), tr(kChakraDisclaimer)),
                _Disclaimer(tr('Sleep · Drift'), tr(_kDriftDisclaimer)),
                _Disclaimer(tr('Voice'), tr(_kVoiceDisclaimer)),
                _Disclaimer(tr('Meditation Composer'), tr(_kComposerDisclaimer)),
              ],
            ),
          ),

          const SizedBox(height: 8),
          const BrandFooter(),
        ],
      ),
    );
  }
}

class _Disclaimer extends StatelessWidget {
  const _Disclaimer(this.label, this.body);
  final String label;
  final String body;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _accent)),
            const SizedBox(height: 2),
            Text(body, style: const TextStyle(fontSize: 11, color: Colors.white60, height: 1.4)),
          ],
        ),
      );
}

class _StepsCard extends StatefulWidget {
  const _StepsCard({required this.icon, required this.title, required this.steps,
      this.initiallyExpanded = false});
  final IconData icon;
  final String title;
  final List<String> steps;
  final bool initiallyExpanded;
  @override
  State<_StepsCard> createState() => _StepsCardState();
}

class _StepsCardState extends State<_StepsCard> {
  late bool _open = widget.initiallyExpanded;

  IconData get icon => widget.icon;
  String get title => widget.title;
  List<String> get steps => widget.steps;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        initiallyExpanded: widget.initiallyExpanded,
        onExpansionChanged: (v) => setState(() => _open = v),
        leading: Icon(icon, size: 22, color: _open ? _accent : Colors.white54),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 24, height: 24, alignment: Alignment.center,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: const BoxDecoration(color: Color(0x299D7BFF), shape: BoxShape.circle),
                  child: Text('${i + 1}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFC9B6FF))),
                ),
                Expanded(child: Text(steps[i], style: const TextStyle(fontSize: 13, height: 1.4))),
              ]),
            ),
        ],
      ),
    );
  }
}

class _GuideCard extends StatefulWidget {
  const _GuideCard({required this.icon, required this.title, required this.points});
  final IconData icon;
  final String title;
  final List<String> points;
  @override
  State<_GuideCard> createState() => _GuideCardState();
}

class _GuideCardState extends State<_GuideCard> {
  bool _open = false;

  IconData get icon => widget.icon;
  String get title => widget.title;
  List<String> get points => widget.points;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        onExpansionChanged: (v) => setState(() => _open = v),
        initiallyExpanded: true,
        leading: Icon(icon, size: 22, color: _open ? _accent : Colors.white54),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        children: [
          for (final p in points)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(
                  padding: EdgeInsets.only(top: 6, right: 10),
                  child: Icon(Icons.circle, size: 6, color: _accent),
                ),
                Expanded(child: Text(p, style: const TextStyle(fontSize: 13, height: 1.4))),
              ]),
            ),
        ],
      ),
    );
  }
}
