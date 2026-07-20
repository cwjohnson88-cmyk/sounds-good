import 'package:flutter/material.dart';
import '../tones/tone_player.dart';
import '../../entitlements.dart';
import '../../l10n/l10n.dart';
import '../../widgets/brand_footer.dart';
import 'solfeggio_tone.dart';

class SolfeggioPage extends StatefulWidget {
  const SolfeggioPage({super.key});
  @override
  State<SolfeggioPage> createState() => _SolfeggioPageState();
}

class _SolfeggioPageState extends State<SolfeggioPage> {
  final _c = TonePlayer();

  @override
  void initState() {
    super.initState();
    Entitlements.instance.addListener(_onEnt);
    LocaleController.instance.addListener(_onEnt);
  }

  void _onEnt() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    Entitlements.instance.removeListener(_onEnt);
    LocaleController.instance.removeListener(_onEnt);
    _c.dispose();
    super.dispose();
  }

  void _info(SolfeggioTone t) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${t.hz} Hz${t.solfege != null ? ' · ${t.solfege}' : ''}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: toneAccent)),
            const SizedBox(height: 2),
            Text(tr(t.label), style: const TextStyle(fontSize: 14, color: Colors.white70)),
            const SizedBox(height: 12),
            Text(tr(t.note), style: const TextStyle(height: 1.4)),
            if (t.center != null) ...[
              const SizedBox(height: 10),
              Text("${tr("Tradition's energy-center label:")} ${tr(t.center!)}",
                  style: const TextStyle(fontSize: 12, color: Colors.white54)),
            ],
          ],
        ),
      ),
    );
  }

  void _about() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(tr('About these tones')),
        content: SingleChildScrollView(
          child: Text('${tr(kSolfeggioAbout)}\n\n${tr(kSolfeggioDisclaimer)}', style: const TextStyle(height: 1.4)),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Close')))],
      ),
    );
  }

  Color _tint(int i) =>
      Color.lerp(const Color(0xFF7C4DFF), const Color(0xFF4D8CF6), i / (kSolfeggioTones.length - 1))!;

  @override
  Widget build(BuildContext context) {
    if (_c.loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('Native audio core failed to load:\n\n${_c.loadError}', textAlign: TextAlign.center)));
    }
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(
                tr(Entitlements.instance.isFull
                    ? 'Tap tones to layer as many as you like. Tap again to stop.'
                    : 'Tap a tone to play it. Unlock to layer several at once.'),
                maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, color: Colors.white70))),
            TextButton.icon(
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF9D7BFF),
                    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                onPressed: _about,
                icon: const Icon(Icons.info_outline, size: 20), label: Text(tr('About'))),
          ]),
          const SizedBox(height: 8),
          for (var i = 0; i < kSolfeggioTones.length; i++)
            _SolfeggioRow(
              tone: kSolfeggioTones[i],
              tint: _tint(i),
              playing: _c.isPlaying(kSolfeggioTones[i].hz),
              onTap: () => _c.toggle(kSolfeggioTones[i].hz),
              onInfo: () => _info(kSolfeggioTones[i]),
            ),
          const SizedBox(height: 16),
          ToneControls(_c),
          const SizedBox(height: 20),
          const BrandFooter(),
        ],
      ),
    );
  }
}

class _SolfeggioRow extends StatelessWidget {
  const _SolfeggioRow({required this.tone, required this.tint, required this.playing, required this.onTap, required this.onInfo});
  final SolfeggioTone tone;
  final Color tint;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 72, // spec #23: uniform card height
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.centerLeft, end: Alignment.centerRight,
              colors: [tint.withValues(alpha: playing ? 0.45 : 0.20), tint.withValues(alpha: 0.04)],
            ),
            border: Border.all(color: playing ? toneAccent : Colors.white.withValues(alpha: 0.10), width: playing ? 2 : 1),
          ),
          child: Row(
            children: [
              Container(
                width: 6, height: 70,
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(13)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Text('${tone.hz} Hz', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        if (tone.solfege != null) ...[
                          const SizedBox(width: 8),
                          Text(tone.solfege!, style: const TextStyle(fontSize: 11, color: Colors.white38)),
                        ],
                      ]),
                      const SizedBox(height: 2),
                      Text(tr(tone.label), style: const TextStyle(fontSize: 13, color: Colors.white70)),
                    ],
                  ),
                ),
              ),
              if (playing) const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.graphic_eq, size: 18, color: toneAccent),
              ),
              IconButton(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                iconSize: 18, color: Colors.white38,
                icon: const Icon(Icons.info_outline), onPressed: onInfo,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
