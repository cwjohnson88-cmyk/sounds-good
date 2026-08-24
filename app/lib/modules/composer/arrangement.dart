// The Composer's arrangement view: track headers down the left, a scrolling
// timeline of clips to the right, one lane per track.
//
// A clip is one placement of a track's sound on the timeline. Because a track
// holds a LIST of them, the same sound can enter and leave at several points -
// which is the whole reason this view exists rather than the old one-row-per-
// track cards.
//
// Layout is shared between desktop and phone; only the header width, lane
// height and default zoom differ, so there is one implementation to maintain.
import 'dart:math' as math;
import 'package:flutter/material.dart';

/// One placement of a track's source on the timeline.
class ClipModel {
  ClipModel({
    required this.start,
    required this.len,
    this.srcOffset = 0,
    this.fadeIn = 0,
    this.fadeOut = 0,
    this.gain = 1.0,
  });
  double start;      // session seconds where it begins
  double len;        // seconds; <= 0 means "runs to the end of the session"
  double srcOffset;  // file tracks: where in the audio this clip starts
  double fadeIn, fadeOut;
  double gain;

  double get end => len <= 0 ? double.infinity : start + len;

  ClipModel copy() => ClipModel(
      start: start, len: len, srcOffset: srcOffset,
      fadeIn: fadeIn, fadeOut: fadeOut, gain: gain);

  Map<String, dynamic> toJson() => {
        'start': start, 'len': len, 'srcOffset': srcOffset,
        'fadeIn': fadeIn, 'fadeOut': fadeOut, 'gain': gain,
      };

  factory ClipModel.fromJson(Map<String, dynamic> j) => ClipModel(
        start: (j['start'] as num?)?.toDouble() ?? 0,
        len: (j['len'] as num?)?.toDouble() ?? 0,
        srcOffset: (j['srcOffset'] as num?)?.toDouble() ?? 0,
        fadeIn: (j['fadeIn'] as num?)?.toDouble() ?? 0,
        fadeOut: (j['fadeOut'] as num?)?.toDouble() ?? 0,
        gain: (j['gain'] as num?)?.toDouble() ?? 1.0,
      );
}

/// What the view needs to know about a track to draw its lane.
class TrackView {
  const TrackView({
    required this.id,
    required this.name,
    required this.color,
    required this.clips,
    this.icon,
  });
  final int id;
  final String name;
  final Color color;
  final List<ClipModel> clips;
  final IconData? icon;
}

/// Lane colours, in the order tracks are added — the same idea as the reference
/// screenshot, where every instrument reads as its own colour at a glance.
const List<Color> kLaneColors = [
  Color(0xFFE5484D), // red
  Color(0xFFF5A524), // amber
  Color(0xFFE8C547), // yellow
  Color(0xFF46A758), // green
  Color(0xFF29A3A3), // teal
  Color(0xFF3E7BFA), // blue
  Color(0xFF9D7BFF), // violet (brand)
  Color(0xFFD6409F), // magenta
];
Color laneColorFor(int index) => kLaneColors[index % kLaneColors.length];

class Arrangement extends StatefulWidget {
  const Arrangement({
    super.key,
    required this.tracks,
    required this.sessionLength,
    required this.position,
    required this.pixelsPerSecond,
    required this.compact,
    this.selected,
    this.onClipChanged,
    this.onClipTap,
    this.onClipDoubleTap,
    this.onLaneTap,
    this.onScrub,
    this.onTrackTap,
  });

  final List<TrackView> tracks;
  final double sessionLength;   // seconds
  final double position;        // playhead, seconds
  final double pixelsPerSecond; // zoom
  final bool compact;           // phone layout
  final (int, int)? selected;   // (trackIndex, clipIndex)

  /// Fired continuously while dragging and once on release.
  final void Function(int trackIndex, int clipIndex, ClipModel clip, bool done)? onClipChanged;
  final void Function(int trackIndex, int clipIndex)? onClipTap;
  /// Double-tap a block to open everything about it (levels, fades, placement).
  final void Function(int trackIndex, int clipIndex)? onClipDoubleTap;
  final void Function(int trackIndex, double seconds)? onLaneTap;
  final void Function(double seconds)? onScrub;
  final void Function(int trackIndex)? onTrackTap;

  @override
  State<Arrangement> createState() => _ArrangementState();
}

class _ArrangementState extends State<Arrangement> {
  // Ruler and lanes each get their OWN controller, mirrored by listener. A
  // shared ScrollController does NOT link user scrolling between its attached
  // positions (only programmatic jumpTo moves them all), so sharing one left
  // the ruler pinned at offset 0 while the lanes scrolled out from under it.
  final _hCtl = ScrollController();
  final _rulerCtl = ScrollController();
  final _vCtl = ScrollController();
  final _headerVCtl = ScrollController();
  bool _syncing = false;
  // The clip as it was when the current drag STARTED — all drag math runs from
  // this frozen base, never from the live (already-moved) clip. See _laneClips.
  ClipModel? _dragBase;

  double get _hw => widget.compact ? 92 : 150;      // header column width
  double get _lane => widget.compact ? 42 : 54;     // lane height
  static const double _rulerH = 26;

  @override
  void initState() {
    super.initState();
    // Header column and lanes scroll vertically as one.
    _vCtl.addListener(() => _mirror(_vCtl, _headerVCtl));
    _headerVCtl.addListener(() => _mirror(_headerVCtl, _vCtl));
    // Ruler follows the lanes horizontally (one-way: the ruler itself has
    // NeverScrollableScrollPhysics, so it never originates a scroll).
    _hCtl.addListener(() => _mirror(_hCtl, _rulerCtl));
  }

  void _mirror(ScrollController from, ScrollController to) {
    if (_syncing || !to.hasClients || !from.hasClients) return;
    if ((to.offset - from.offset).abs() < 0.5) return;
    _syncing = true;
    to.jumpTo(from.offset.clamp(to.position.minScrollExtent, to.position.maxScrollExtent));
    _syncing = false;
  }

  @override
  void dispose() {
    _hCtl.dispose();
    _rulerCtl.dispose();
    _vCtl.dispose();
    _headerVCtl.dispose();
    super.dispose();
  }

  double get _contentW => math.max(240.0, widget.sessionLength * widget.pixelsPerSecond);
  double _xOf(double sec) => sec * widget.pixelsPerSecond;
  double _secOf(double x) => x / widget.pixelsPerSecond;

  /// The snap grid gets finer as you zoom in, so dragging lands on round
  /// numbers instead of 4.37 seconds.
  double _snapStep() {
    final pps = widget.pixelsPerSecond;
    return pps > 60 ? 0.25 : pps > 25 ? 0.5 : pps > 10 ? 1.0 : pps > 4 ? 5.0 : 10.0;
  }

  double _snap(double sec) {
    final step = _snapStep();
    final s = (sec / step).round() * step;
    return s < 0 ? 0 : s;
  }

  @override
  Widget build(BuildContext context) {
    final tracks = widget.tracks;
    final bodyH = math.max(_lane, tracks.length * _lane);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Ruler row: a blank corner over the headers, then the time scale.
        SizedBox(
          height: _rulerH,
          child: Row(children: [
            SizedBox(width: _hw, child: _corner()),
            Expanded(
              child: ScrollConfiguration(
                behavior: const _NoGlow(),
                child: SingleChildScrollView(
                  controller: _rulerCtl,
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => widget.onScrub?.call(_secOf(d.localPosition.dx)),
                    onHorizontalDragUpdate: (d) =>
                        widget.onScrub?.call(_secOf(d.localPosition.dx)),
                    child: CustomPaint(
                      size: Size(_contentW, _rulerH),
                      painter: _RulerPainter(
                          pps: widget.pixelsPerSecond, length: widget.sessionLength),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
        Expanded(
          child: Row(children: [
            // ---- track headers -------------------------------------------
            SizedBox(
              width: _hw,
              child: ListView.builder(
                controller: _headerVCtl,
                padding: EdgeInsets.zero,
                itemCount: tracks.length,
                itemExtent: _lane,
                itemBuilder: (_, i) => _header(tracks[i], i),
              ),
            ),
            // ---- lanes ----------------------------------------------------
            Expanded(
              child: ScrollConfiguration(
                behavior: const _NoGlow(),
                child: SingleChildScrollView(
                  controller: _hCtl,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: _contentW,
                    child: SingleChildScrollView(
                      controller: _vCtl,
                      child: SizedBox(
                        height: bodyH,
                        child: Stack(children: [
                          // grid + lane separators
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _GridPainter(
                                  pps: widget.pixelsPerSecond,
                                  length: widget.sessionLength,
                                  lane: _lane,
                                  rows: tracks.length),
                            ),
                          ),
                          for (int t = 0; t < tracks.length; t++) ..._laneClips(tracks[t], t),
                          // playhead on top of everything
                          Positioned(
                            left: _xOf(widget.position) - 1,
                            top: 0,
                            bottom: 0,
                            width: 2,
                            child: const IgnorePointer(
                              child: DecoratedBox(
                                  decoration: BoxDecoration(color: Color(0xFFFFFFFF))),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _corner() => DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0x22FFFFFF))),
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text('TRACKS',
                style: TextStyle(
                    fontSize: widget.compact ? 8 : 9,
                    letterSpacing: 1.2,
                    color: Colors.white38,
                    fontWeight: FontWeight.w600)),
          ),
        ),
      );

  Widget _header(TrackView t, int i) {
    final sel = widget.selected?.$1 == i;
    return InkWell(
      // Clicking the name drops another block of this sound onto its line.
      onTap: () => widget.onTrackTap?.call(i),
      mouseCursor: SystemMouseCursors.click,
      child: Container(
        decoration: BoxDecoration(
          color: sel ? Colors.white.withValues(alpha: 0.06) : null,
          border: const Border(bottom: BorderSide(color: Color(0x14FFFFFF))),
        ),
        child: Row(children: [
          Container(width: 4, height: double.infinity, color: t.color),
          const SizedBox(width: 6),
          if (t.icon != null && !widget.compact) ...[
            Icon(t.icon, size: 14, color: Colors.white54),
            const SizedBox(width: 5),
          ],
          Expanded(
            child: Text(t.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: widget.compact ? 10 : 12,
                    color: Colors.white,
                    fontWeight: FontWeight.w500)),
          ),
          const SizedBox(width: 4),
        ]),
      ),
    );
  }

  /// Clip rectangles for one lane, plus the two edge grab handles.
  List<Widget> _laneClips(TrackView t, int trackIndex) {
    final out = <Widget>[];
    for (int c = 0; c < t.clips.length; c++) {
      final clip = t.clips[c];
      final effLen = clip.len <= 0 ? math.max(0.0, widget.sessionLength - clip.start) : clip.len;
      final left = _xOf(clip.start);
      final w = math.max(6.0, _xOf(effLen));
      final sel = widget.selected?.$1 == trackIndex && widget.selected?.$2 == c;
      out.add(Positioned(
        left: left,
        top: trackIndex * _lane + 3,
        width: w,
        height: _lane - 6,
        child: _ClipBox(
          clip: clip,
          color: t.color,
          label: t.name,
          selected: sel,
          open: clip.len <= 0,
          compact: widget.compact,
          pixelsPerSecond: widget.pixelsPerSecond,
          onTap: () => widget.onClipTap?.call(trackIndex, c),
          onDoubleTap: () => widget.onClipDoubleTap?.call(trackIndex, c),
          onDragStart: () => _dragBase = clip.copy(),
          onDrag: (dx, edge, done) {
            // All math runs from the clip as it was when the gesture STARTED.
            // The parent commits each frame (so the block tracks the finger),
            // which rebuilds this closure around the already-moved clip — using
            // the live clip here would re-apply the whole accumulated distance
            // on top of itself every frame and send the block sprinting away.
            final base = _dragBase ?? clip;
            final baseEff = base.len <= 0
                ? math.max(0.0, widget.sessionLength - base.start)
                : base.len;
            final next = base.copy();
            final ds = _secOf(dx);
            if (edge == _Edge.body) {
              next.start = _snap(math.max(0.0, base.start + ds));
            } else if (edge == _Edge.left) {
              // Trimming the front also moves where we read from in the source,
              // so the audio under the clip stays put instead of sliding.
              final ns = _snap(math.max(0.0, base.start + ds));
              final delta = ns - base.start;
              if (baseEff - delta > 0.05) {
                next.start = ns;
                next.srcOffset = math.max(0.0, base.srcOffset + delta);
                if (base.len > 0) next.len = base.len - delta;
              }
            } else {
              // Snap FIRST, then floor to one grid step: snapping a small
              // positive floor rounds it to 0, and len 0 means "runs to the
              // end" — a full shrink must never flip the clip to open-ended.
              next.len = math.max(_snapStep(), _snap(baseEff + ds));
            }
            if (done) _dragBase = null;
            widget.onClipChanged?.call(trackIndex, c, next, done);
          },
        ),
      ));
    }
    // Empty lane area: tap to drop a new clip at that point.
    out.add(Positioned(
      left: 0,
      top: trackIndex * _lane,
      width: _contentW,
      height: _lane,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapUp: (d) => widget.onLaneTap?.call(trackIndex, _snap(_secOf(d.localPosition.dx))),
      ),
    ));
    // Clips must sit ABOVE the tap-catcher, so re-add them on top.
    final catcher = out.removeLast();
    out.insert(0, catcher);
    return out;
  }
}

enum _Edge { left, body, right }

class _ClipBox extends StatefulWidget {
  const _ClipBox({
    required this.clip,
    required this.color,
    required this.label,
    required this.selected,
    required this.open,
    required this.compact,
    required this.pixelsPerSecond,
    required this.onTap,
    required this.onDoubleTap,
    required this.onDragStart,
    required this.onDrag,
  });
  final ClipModel clip;
  final Color color;
  final String label;
  final bool selected, open, compact;
  final double pixelsPerSecond;
  final VoidCallback onTap, onDoubleTap, onDragStart;
  final void Function(double dx, _Edge edge, bool done) onDrag;

  @override
  State<_ClipBox> createState() => _ClipBoxState();
}

class _ClipBoxState extends State<_ClipBox> {
  double _acc = 0; // pixels dragged since the gesture started

  Widget _handle(_Edge edge) => MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) { _acc = 0; widget.onDragStart(); },
          onHorizontalDragUpdate: (d) {
            _acc += d.delta.dx;
            widget.onDrag(_acc, edge, false);
          },
          onHorizontalDragEnd: (_) => widget.onDrag(_acc, edge, true),
          child: SizedBox(width: widget.compact ? 14 : 10, height: double.infinity),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.color;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onDoubleTap: widget.onDoubleTap,
      onHorizontalDragStart: (_) { _acc = 0; widget.onDragStart(); widget.onTap(); },
      onHorizontalDragUpdate: (d) {
        _acc += d.delta.dx;
        widget.onDrag(_acc, _Edge.body, false);
      },
      onHorizontalDragEnd: (_) => widget.onDrag(_acc, _Edge.body, true),
      child: Container(
        decoration: BoxDecoration(
          color: c.withValues(alpha: widget.selected ? 0.92 : 0.72),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
              color: widget.selected ? Colors.white : c.withValues(alpha: 0.9),
              width: widget.selected ? 1.6 : 1),
        ),
        child: Stack(children: [
          // fade ramps drawn on the clip, the way a DAW shows them
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _FadePainter(
                    fadeIn: widget.clip.fadeIn,
                    fadeOut: widget.clip.fadeOut,
                    pps: widget.pixelsPerSecond),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.open ? '${widget.label}  (to end)' : widget.label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                    fontSize: widget.compact ? 9 : 10,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF0B0D18)),
              ),
            ),
          ),
          Align(alignment: Alignment.centerLeft, child: _handle(_Edge.left)),
          Align(alignment: Alignment.centerRight, child: _handle(_Edge.right)),
        ]),
      ),
    );
  }
}

class _FadePainter extends CustomPainter {
  _FadePainter({required this.fadeIn, required this.fadeOut, required this.pps});
  final double fadeIn, fadeOut, pps;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0x33000000);
    if (fadeIn > 0) {
      final w = math.min(size.width, fadeIn * pps);
      canvas.drawPath(
          Path()..moveTo(0, 0)..lineTo(w, 0)..lineTo(0, size.height)..close(), p);
    }
    if (fadeOut > 0) {
      final w = math.min(size.width, fadeOut * pps);
      canvas.drawPath(
          Path()
            ..moveTo(size.width, 0)
            ..lineTo(size.width - w, 0)
            ..lineTo(size.width, size.height)
            ..close(),
          p);
    }
  }

  @override
  bool shouldRepaint(_FadePainter o) =>
      o.fadeIn != fadeIn || o.fadeOut != fadeOut || o.pps != pps;
}

String fmtClock(double s) {
  if (s.isNaN || s.isInfinite || s < 0) s = 0;
  final m = s ~/ 60;
  final sec = (s % 60).floor();
  return '$m:${sec.toString().padLeft(2, '0')}';
}

/// Chooses a tick spacing that stays readable at any zoom.
double _tickStep(double pps) {
  for (final s in [1.0, 2.0, 5.0, 10.0, 15.0, 30.0, 60.0, 120.0, 300.0, 600.0]) {
    if (s * pps >= 56) return s;
  }
  return 600.0;
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({required this.pps, required this.length});
  final double pps, length;
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()..color = const Color(0x22FFFFFF)..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), line);
    final step = _tickStep(pps);
    for (double t = 0; t <= length + 0.001; t += step) {
      final x = t * pps;
      canvas.drawLine(Offset(x, size.height - 7), Offset(x, size.height), line);
      final tp = TextPainter(
        text: TextSpan(
            text: fmtClock(t),
            style: const TextStyle(fontSize: 9, color: Colors.white38)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x + 3, 3));
    }
  }

  @override
  bool shouldRepaint(_RulerPainter o) => o.pps != pps || o.length != length;
}

class _GridPainter extends CustomPainter {
  _GridPainter({required this.pps, required this.length, required this.lane, required this.rows});
  final double pps, length, lane;
  final int rows;
  @override
  void paint(Canvas canvas, Size size) {
    final v = Paint()..color = const Color(0x14FFFFFF)..strokeWidth = 1;
    final h = Paint()..color = const Color(0x14FFFFFF)..strokeWidth = 1;
    final step = _tickStep(pps);
    for (double t = 0; t <= length + 0.001; t += step) {
      final x = t * pps;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), v);
    }
    for (int r = 1; r <= rows; r++) {
      final y = r * lane;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), h);
    }
  }

  @override
  bool shouldRepaint(_GridPainter o) =>
      o.pps != pps || o.length != length || o.lane != lane || o.rows != rows;
}

/// Kills the overscroll glow — it looks wrong on a timeline that scrolls both ways.
class _NoGlow extends ScrollBehavior {
  const _NoGlow();
  @override
  Widget buildOverscrollIndicator(BuildContext c, Widget child, ScrollableDetails d) => child;
}
