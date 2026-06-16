// Top-down "head" stage for the meditation composer: the listener is at the
// centre, and each 3D-placed sound is a numbered dot you drag around to set its
// direction (angle) and distance (radius). Height (above/below) can't be shown
// on a flat map, so it's a separate slider in the page. (Architecture spec §5.12.)
import 'dart:math' as math;
import 'package:flutter/material.dart';

const _accent = Color(0xFF9D7BFF);
const double kMinDist = 0.2, kMaxDist = 3.0;

class SpatialSource {
  const SpatialSource(this.id, this.label, this.azRad, this.dist);
  final int id;
  final String label;
  final double azRad; // 0 = front, +right
  final double dist;  // kMinDist..kMaxDist
}

class SpatialStage extends StatefulWidget {
  const SpatialStage({
    super.key,
    required this.sources,
    required this.selectedId,
    required this.onSelect,
    required this.onMove,
  });
  final List<SpatialSource> sources;
  final int? selectedId;
  final void Function(int id) onSelect;
  final void Function(int id, double azRad, double dist) onMove;

  @override
  State<SpatialStage> createState() => _SpatialStageState();
}

class _SpatialStageState extends State<SpatialStage> {
  int? _dragId;

  // padding leaves room for the N/E/S/W labels around the ring
  static const double _pad = 22;

  void _handle(Offset local, Size size, {bool down = false}) {
    final c = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(c.dx, c.dy) - _pad;
    if (down) {
      // pick the nearest dot to start dragging
      int? best;
      double bestD = 1e9;
      for (final s in widget.sources) {
        final p = _dotPos(s, c, maxR);
        final d = (p - local).distance;
        if (d < bestD) { bestD = d; best = s.id; }
      }
      if (best != null && bestD < maxR * 0.9) {
        _dragId = best;
        widget.onSelect(best);
      } else {
        _dragId = null;
        return;
      }
    }
    final id = _dragId;
    if (id == null) return;
    final v = local - c;
    final az = math.atan2(v.dx, -v.dy); // up = front, +x = right
    final r = math.min(v.distance, maxR);
    final dist = kMinDist + (r / maxR) * (kMaxDist - kMinDist);
    widget.onMove(id, az, dist);
  }

  Offset _dotPos(SpatialSource s, Offset c, double maxR) {
    final rNorm = ((s.dist - kMinDist) / (kMaxDist - kMinDist)).clamp(0.0, 1.0);
    final r = rNorm * maxR;
    return Offset(c.dx + r * math.sin(s.azRad), c.dy - r * math.cos(s.azRad));
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          onPanDown: (d) => _handle(d.localPosition, size, down: true),
          onPanUpdate: (d) => _handle(d.localPosition, size),
          onPanEnd: (_) => _dragId = null,
          child: CustomPaint(
            painter: _StagePainter(
              sources: widget.sources,
              selectedId: widget.selectedId,
              pad: _pad,
            ),
            size: size,
          ),
        );
      }),
    );
  }
}

class _StagePainter extends CustomPainter {
  _StagePainter({required this.sources, required this.selectedId, required this.pad});
  final List<SpatialSource> sources;
  final int? selectedId;
  final double pad;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(c.dx, c.dy) - pad;

    // soft depth glow toward the centre (closer = warmer/brighter)
    final glow = Paint()
      ..shader = RadialGradient(colors: [
        _accent.withValues(alpha: 0.16), _accent.withValues(alpha: 0.0),
      ]).createShader(Rect.fromCircle(center: c, radius: maxR));
    canvas.drawCircle(c, maxR, glow);

    final ring = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.white24;
    for (final f in const [1.0, 0.66, 0.33]) {
      canvas.drawCircle(c, maxR * f, ring);
    }
    // cross axes
    final axis = Paint()..color = Colors.white12..strokeWidth = 1;
    canvas.drawLine(Offset(c.dx, c.dy - maxR), Offset(c.dx, c.dy + maxR), axis);
    canvas.drawLine(Offset(c.dx - maxR, c.dy), Offset(c.dx + maxR, c.dy), axis);

    // direction labels
    _label(canvas, 'FRONT', Offset(c.dx, c.dy - maxR - 12));
    _label(canvas, 'BEHIND', Offset(c.dx, c.dy + maxR + 12));
    _label(canvas, 'L', Offset(c.dx - maxR - 12, c.dy));
    _label(canvas, 'R', Offset(c.dx + maxR + 12, c.dy));

    // listener head at centre
    final head = Paint()..color = _accent.withValues(alpha: 0.85);
    canvas.drawCircle(c, 11, head);
    canvas.drawCircle(c, 11, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.white);
    // little "nose" pointing front so orientation is obvious
    final nose = Path()
      ..moveTo(c.dx - 5, c.dy - 9)
      ..lineTo(c.dx, c.dy - 16)
      ..lineTo(c.dx + 5, c.dy - 9)
      ..close();
    canvas.drawPath(nose, head);

    // source dots (numbered). Near sounds draw larger/brighter, far ones smaller
    // and dimmer — so depth reads at a glance.
    for (var i = 0; i < sources.length; i++) {
      final s = sources[i];
      final dn = ((s.dist - kMinDist) / (kMaxDist - kMinDist)).clamp(0.0, 1.0);
      final p = Offset(c.dx + dn * maxR * math.sin(s.azRad), c.dy - dn * maxR * math.cos(s.azRad));
      final selected = s.id == selectedId;
      final radius = (17.0 - dn * 7.0) + (selected ? 3.0 : 0.0); // near ~17 .. far ~10
      final alpha = 0.9 - dn * 0.35; // far = a touch dimmer
      if (selected) {
        canvas.drawCircle(p, radius + 7, Paint()..color = _accent.withValues(alpha: 0.22)); // glow halo
      }
      canvas.drawCircle(p, radius, Paint()..color = (selected ? _accent : _accent.withValues(alpha: 0.5))
          .withValues(alpha: selected ? 1.0 : alpha));
      canvas.drawCircle(p, radius, Paint()..style = PaintingStyle.stroke..strokeWidth = selected ? 2.5 : 1.5
        ..color = selected ? Colors.white : Colors.white54);
      _num(canvas, '${i + 1}', p);
    }
  }

  void _label(Canvas canvas, String t, Offset at) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: const TextStyle(color: Colors.white38, fontSize: 10, letterSpacing: 1)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  void _num(Canvas canvas, String t, Offset at) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: const TextStyle(color: Color(0xFF0B0D18), fontSize: 13, fontWeight: FontWeight.bold)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _StagePainter old) =>
      old.sources != sources || old.selectedId != selectedId;
}
