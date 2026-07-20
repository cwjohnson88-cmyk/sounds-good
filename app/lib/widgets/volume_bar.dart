import 'package:flutter/material.dart';
import 'polish.dart';
import '../l10n/l10n.dart';
import '../entitlements.dart';
import '../upgrade.dart';

const _accent = Color(0xFF9D7BFF);

/// The one standard volume control used on every page: a "VOLUME" label and a
/// slider with a number under each notch (current one highlighted). The full
/// version goes to 11; the free tier is capped at 5 (with an unlock hint) — the
/// phone's own volume buttons still add loudness on top either way.
class VolumeBar extends StatelessWidget {
  const VolumeBar({super.key, required this.value, required this.onChanged});
  final int value; // 0..11
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Entitlements.instance,
      builder: (context, _) {
        final full = Entitlements.instance.isFull;
        final maxV = full ? 11 : 5;
        final shown = value.clamp(0, maxV);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6, top: 4),
            child: Row(children: [
              Text(tr('Volume').toUpperCase(),
                  style: const TextStyle(fontSize: 11, letterSpacing: 1.5, color: Colors.white54, fontWeight: FontWeight.w600)),
              const Spacer(),
              if (!full)
                InkWell(
                  onTap: () => showUpgradeSheet(context),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.lock, size: 12, color: _accent),
                    const SizedBox(width: 4),
                    Text(tr('Unlock 6–11'), style: const TextStyle(fontSize: 11, color: _accent, fontWeight: FontWeight.w600)),
                  ]),
                ),
            ]),
          ),
          Slider(
            value: shown.toDouble(), min: 0, max: maxV.toDouble(), divisions: maxV,
            onChanged: (v) {
              final nv = v.round();
              detentTick(value, nv); // spec #48: haptic tick per detent
              onChanged(nv);
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (var n = 0; n <= maxV; n++)
                Text('$n', style: TextStyle(
                    fontSize: 11,
                    color: n == shown ? _accent : Colors.white38,
                    fontWeight: n == shown ? FontWeight.bold : FontWeight.normal)),
            ]),
          ),
        ]);
      },
    );
  }
}
