import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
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
/// and what makes Sounds Good different (privacy, offline, ownership, no subs).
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
          Text(tr('Welcome to Sounds Good'),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: _accent)),
          const SizedBox(height: 8),
          Text(
            tr('Sounds Good is your personal sound studio — create tones, music '
                'mixes, meditations, and immersive 3D audio, all on your own device. '
                'Here is what you can make and what makes it different.'),
            style: const TextStyle(height: 1.45, color: Colors.white70),
          ),
          const SizedBox(height: 16),

          _GuideCard(
            icon: Icons.apps_outlined,
            title: tr("What's inside"),
            points: [
              tr('Frequency Playground — generate binaural beats; pick a band or a preset and press play.'),
              tr('My Music — import your own tracks, build playlists, and shape them: tuning (432 / 440 / 444), EQ, room space, and a tone bed underneath.'),
              tr('Solfeggio & Chakra Tones — tap to play; with the full version you can layer several at once.'),
              tr('Sleep — calming soundscapes with an optional binaural bed and a gentle timer that fades to silence.'),
              tr('Voice — record your own voice or narration, clean it up, add ambience and tones, and save it.'),
              tr('Meditation Composer — place sounds in 3D around your head, layer voice, music, tones and your own audio, then export the result.'),
            ],
          ),

          _GuideCard(
            icon: Icons.lightbulb_outline,
            title: tr('Creative ways to use it'),
            points: [
              tr('Build your own guided meditation or relaxation session.'),
              tr('Wind down at night with a custom sleep mix and timer.'),
              tr('Make focus or study soundscapes.'),
              tr('Record affirmations or notes in your own voice.'),
              tr("Sound-design a children's story or an audiobook — add ambience, effects, and 3D placement."),
              tr('Tune your music to 432 Hz, or shape it with EQ and room space.'),
              tr('Design custom binaural or tone sessions for relaxation or focus.'),
            ],
          ),

          _GuideCard(
            icon: Icons.verified_outlined,
            title: tr('Why Sounds Good'),
            points: [
              tr('No subscription, ever — unlock everything once and it is yours.'),
              tr('Works fully offline — no internet connection needed.'),
              tr('Your privacy is built in — nothing is uploaded and nothing is shared.'),
              tr('Everything you create stays on your device — and is yours to keep, share, or sell.'),
              tr('Real 3D spatial audio places sound all around you on any headphones.'),
              tr('Volume goes to 11 with a built-in limiter, so louder still sounds clean.'),
            ],
          ),

          // Safety & disclaimers — the per-page footers moved here so they all
          // live in one place (collapsed by default; it's reference text).
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.shield_outlined, color: _accent),
              title: Text(tr('Safety & disclaimers'), style: const TextStyle(fontWeight: FontWeight.w600)),
              childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              children: [
                _Disclaimer(tr('Frequency Playground'), tr(_kPlaygroundDisclaimer)),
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
          const Divider(),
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

class _GuideCard extends StatelessWidget {
  const _GuideCard({required this.icon, required this.title, required this.points});
  final IconData icon;
  final String title;
  final List<String> points;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ExpansionTile(
        initiallyExpanded: true,
        leading: Icon(icon, color: _accent),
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
