import 'package:flutter/material.dart';
import '../l10n/l10n.dart';

const _accent = Color(0xFF9D7BFF);

/// The one standard volume control used on every page: a "VOLUME" label, a
/// 0–11 slider (11 divisions), and a number under each notch with the current
/// one highlighted in purple. Matches the My Music page exactly.
class VolumeBar extends StatelessWidget {
  const VolumeBar({super.key, required this.value, required this.onChanged});
  final int value; // 0..11
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 6, top: 4),
        child: Text(tr('Volume').toUpperCase(),
            style: const TextStyle(fontSize: 11, letterSpacing: 1.5, color: Colors.white54, fontWeight: FontWeight.w600)),
      ),
      Slider(
        value: value.clamp(0, 11).toDouble(), min: 0, max: 11, divisions: 11,
        onChanged: (v) => onChanged(v.round()),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (var n = 0; n <= 11; n++)
            Text('$n', style: TextStyle(
                fontSize: 11,
                color: n == value ? _accent : Colors.white38,
                fontWeight: n == value ? FontWeight.bold : FontWeight.normal)),
        ]),
      ),
    ]);
  }
}
