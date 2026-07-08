/// Minimal LRC (timed-lyrics) parser for Pocket Karaoke.
///
/// LRC lines look like `[mm:ss.xx]text` (one or more time tags per line). We also
/// honour the `[offset:ms]` metadata tag and skip the other id tags ([ti:], [ar:]…).
/// Returns lines sorted by time, so the player can binary-scan the active line.
class LyricLine {
  const LyricLine(this.timeMs, this.text);
  final int timeMs;
  final String text;
}

final _timeTag = RegExp(r'\[(\d{1,2}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final _offsetTag = RegExp(r'\[offset:\s*(-?\d+)\s*\]', caseSensitive: false);

/// Parse LRC text into time-ordered lines. Returns an empty list if there are no
/// time tags (e.g. plain lyrics with no timing).
List<LyricLine> parseLrc(String src) {
  var offset = 0;
  final off = _offsetTag.firstMatch(src);
  if (off != null) offset = int.tryParse(off.group(1)!) ?? 0;

  final out = <LyricLine>[];
  for (final raw in src.split('\n')) {
    final line = raw.trimRight();
    final tags = _timeTag.allMatches(line).toList();
    if (tags.isEmpty) continue;
    final text = line.substring(tags.last.end).trim();
    for (final m in tags) {
      final mm = int.parse(m.group(1)!);
      final ss = int.parse(m.group(2)!);
      final fracStr = m.group(3) ?? '0';
      // 2-digit frac = centiseconds, 3-digit = milliseconds.
      final frac = int.parse(fracStr);
      final fracMs = fracStr.length >= 3 ? frac : frac * 10;
      final t = (mm * 60 + ss) * 1000 + fracMs + offset;
      out.add(LyricLine(t < 0 ? 0 : t, text));
    }
  }
  out.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  return out;
}

/// Index of the line that should be highlighted at [positionMs] (the last line
/// whose time has passed), or -1 before the first line.
int activeLineIndex(List<LyricLine> lines, int positionMs) {
  var lo = 0, hi = lines.length - 1, ans = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (lines[mid].timeMs <= positionMs) {
      ans = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return ans;
}
