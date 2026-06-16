import 'package:flutter/material.dart';
import '../tones/tone_player.dart';
import '../../entitlements.dart';
import '../../l10n/l10n.dart';
import '../../widgets/brand_footer.dart';
import 'chakra_tone.dart';

class ChakraPage extends StatefulWidget {
  const ChakraPage({super.key});
  @override
  State<ChakraPage> createState() => _ChakraPageState();
}

class _ChakraPageState extends State<ChakraPage> {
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

  void _info(ChakraTone t) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(width: 14, height: 14, decoration: BoxDecoration(color: t.color, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Text('${tr(t.chakra)} · ${t.sanskrit}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 2),
            Text('${t.hz} Hz · ${tr(t.label)}', style: const TextStyle(fontSize: 13, color: Colors.white70)),
            const SizedBox(height: 12),
            Text(tr(t.note), style: const TextStyle(height: 1.4)),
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
          child: Text('${tr(kChakraAbout)}\n\n${tr(kChakraDisclaimer)}', style: const TextStyle(height: 1.4)),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Close')))],
      ),
    );
  }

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
          Row(children: [
            Expanded(child: Text(
                tr(Entitlements.instance.isFull
                    ? 'Tap chakras to layer their tones (Crown at top, Root at base).'
                    : 'Tap a chakra to play its tone. Unlock to layer several at once.'),
                style: const TextStyle(color: Colors.white70))),
            TextButton.icon(onPressed: _about, icon: const Icon(Icons.info_outline, size: 18), label: Text(tr('About'))),
          ]),
          const SizedBox(height: 8),
          // Body order: Crown (top) down to Root (bottom).
          for (final t in kChakraTones.reversed)
            _ChakraCard(
              tone: t,
              playing: _c.isPlaying(t.hz),
              onTap: () => _c.toggle(t.hz),
              onInfo: () => _info(t),
            ),
          const SizedBox(height: 16),
          ToneControls(_c),
          const SizedBox(height: 20),
          const Divider(),
          const BrandFooter(),
        ],
      ),
    );
  }
}

class _ChakraCard extends StatelessWidget {
  const _ChakraCard({required this.tone, required this.playing, required this.onTap, required this.onInfo});
  final ChakraTone tone;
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
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.centerLeft, end: Alignment.centerRight,
              colors: [tone.color.withValues(alpha: playing ? 0.45 : 0.20), tone.color.withValues(alpha: 0.04)],
            ),
            border: Border.all(color: playing ? toneAccent : Colors.white.withValues(alpha: 0.10), width: playing ? 2 : 1),
          ),
          child: Row(
            children: [
              Container(
                width: 6, height: 64,
                decoration: BoxDecoration(
                  color: tone.color,
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(13)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Text(tr(tone.chakra), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(width: 6),
                        Text(tone.sanskrit, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                      ]),
                      const SizedBox(height: 2),
                      Text('${tone.hz} Hz · ${tr(tone.label)}', style: const TextStyle(fontSize: 13, color: Colors.white70)),
                    ],
                  ),
                ),
              ),
              if (playing) const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.graphic_eq, size: 18, color: toneAccent),
              ),
              IconButton(
                visualDensity: VisualDensity.compact, iconSize: 18, color: Colors.white38,
                icon: const Icon(Icons.info_outline), onPressed: onInfo,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
