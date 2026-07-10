import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// CD+G (`.cdg`) karaoke graphics decoder — the standard karaoke format (paired
/// with an `.mp3`). The stream is 24-byte packets at 300 packets/sec; each CD+G
/// packet paints 6x12 pixel tiles / sets the 16-colour palette / clears or scrolls
/// the 300x216 screen. We keep a palette-indexed framebuffer and, on demand,
/// render it to a `ui.Image` synced to the audio playhead.
///
/// Verified against real karaoke `.cdg` files (renders lyrics + the sung/upcoming
/// colour wipe correctly).
class CdgRenderer {
  static const int w = 300, h = 216;
  static const int packetsPerSecond = 300;

  final Uint8List _screen = Uint8List(w * h); // palette indices 0..15
  final List<int> _pal = List<int>.filled(16, 0xFF000000); // ARGB
  Uint8List? _cdg;
  int _processed = 0;

  void load(Uint8List cdg) {
    _cdg = cdg;
    reset();
  }

  int get packetCount => (_cdg?.length ?? 0) ~/ 24;
  int get processedPackets => _processed;

  void reset() {
    _screen.fillRange(0, _screen.length, 0);
    for (var i = 0; i < 16; i++) {
      _pal[i] = 0xFF000000;
    }
    _processed = 0;
  }

  /// Process packets forward up to [targetPacket]. CD+G is stateful, so to seek
  /// backwards the caller must [reset] first (see [seekTo]).
  void processTo(int targetPacket) {
    final cdg = _cdg;
    if (cdg == null) return;
    var end = targetPacket;
    if (end > packetCount) end = packetCount;
    for (; _processed < end; _processed++) {
      final o = _processed * 24;
      if ((cdg[o] & 0x3F) != 0x09) continue; // not a CD+G command packet
      _apply(cdg[o + 1] & 0x3F, cdg, o + 4);
    }
  }

  /// Convenience that handles both forward play and backward seeks.
  void seekTo(int targetPacket) {
    if (targetPacket < _processed) reset();
    processTo(targetPacket);
  }

  void _apply(int inst, Uint8List b, int d) {
    switch (inst) {
      case 1: // memory preset — clear screen to a colour
        _screen.fillRange(0, _screen.length, b[d] & 0x0F);
        break;
      case 6: // tile block (normal)
      case 38: // tile block (XOR)
        final c0 = b[d] & 0x0F, c1 = b[d + 1] & 0x0F;
        final row = b[d + 2] & 0x1F, col = b[d + 3] & 0x3F;
        for (var ry = 0; ry < 12; ry++) {
          final py = row * 12 + ry;
          if (py < 0 || py >= h) continue;
          final bits = b[d + 4 + ry] & 0x3F;
          for (var cx = 0; cx < 6; cx++) {
            final px = col * 6 + cx;
            if (px < 0 || px >= w) continue;
            final ci = ((bits >> (5 - cx)) & 1) == 1 ? c1 : c0;
            final idx = py * w + px;
            _screen[idx] = inst == 38 ? (_screen[idx] ^ ci) : ci;
          }
        }
        break;
      case 30: // load colour table, colours 0..7
      case 31: // load colour table, colours 8..15
        final base = inst == 30 ? 0 : 8;
        for (var i = 0; i < 8; i++) {
          final hi = b[d + 2 * i] & 0x3F, lo = b[d + 2 * i + 1] & 0x3F;
          final r = (hi >> 2) & 0x0F;
          final g = ((hi & 0x03) << 2) | ((lo >> 4) & 0x03);
          final bl = lo & 0x0F;
          _pal[base + i] = 0xFF000000 | (r * 17 << 16) | (g * 17 << 8) | (bl * 17);
        }
        break;
      case 20: // scroll preset
      case 24: // scroll copy
        _scroll(inst == 24, b, d);
        break;
      // 2 border preset, 28 transparent colour: ignored (opaque render)
    }
  }

  void _scroll(bool copy, Uint8List b, int d) {
    final fill = b[d] & 0x0F;
    final hs = b[d + 1] & 0x3F, vs = b[d + 2] & 0x3F;
    final hcmd = (hs >> 4) & 0x03, vcmd = (vs >> 4) & 0x03;
    var dx = 0, dy = 0;
    if (hcmd == 1) { dx = 6; } else if (hcmd == 2) { dx = -6; }
    if (vcmd == 1) { dy = 12; } else if (vcmd == 2) { dy = -12; }
    if (dx == 0 && dy == 0) return;
    final src = Uint8List.fromList(_screen);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final sxr = x - dx, syr = y - dy;
        int val;
        if (copy) {
          final sx = ((sxr % w) + w) % w, sy = ((syr % h) + h) % h;
          val = src[sy * w + sx];
        } else {
          val = (sxr < 0 || sxr >= w || syr < 0 || syr >= h) ? fill : src[syr * w + sxr];
        }
        _screen[y * w + x] = val;
      }
    }
  }

  /// Render the current framebuffer to an image.
  Future<ui.Image> toImage() {
    final rgba = Uint8List(w * h * 4);
    var di = 0;
    for (var i = 0; i < w * h; i++) {
      final argb = _pal[_screen[i]];
      rgba[di++] = (argb >> 16) & 0xFF;
      rgba[di++] = (argb >> 8) & 0xFF;
      rgba[di++] = argb & 0xFF;
      rgba[di++] = 0xFF;
    }
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }
}
