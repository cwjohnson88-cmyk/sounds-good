import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../brand.dart';

/// Shared building blocks from the design polish spec (Round 1).
/// Numbers in comments cite the spec's numbered changes.

/// #1 — unified ALL-CAPS section micro-label: 11sp w500, ls 1.2, white54;
/// 24dp above the section, 12dp between label and content.
class MicroLabel extends StatelessWidget {
  const MicroLabel(this.text, {super.key, this.top = 24});
  final String text;
  final double top;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                letterSpacing: 1.2,
                color: Colors.white54)),
      ),
    );
  }
}

/// #2 — the standardized primary action button: 52dp (56 for listen), stadium,
/// #9D7BFF container, dark label/icon, 16sp w600, 22dp icon.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.height = 52,
    this.fullWidth = true,
    this.background,
    this.foreground,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final double height;
  final bool fullWidth;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final btn = FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: background ?? kBrandPurple,
        foregroundColor: foreground ?? const Color(0xFF0B0D18),
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.08),
        disabledForegroundColor: Colors.white38,
        minimumSize: Size(fullWidth ? double.infinity : 0, height),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      onPressed: onPressed,
      icon: icon != null ? Icon(icon, size: 22) : const SizedBox.shrink(),
      label: Padding(padding: EdgeInsets.only(left: icon != null ? 0 : 0), child: Text(label)),
    );
    return fullWidth ? SizedBox(width: double.infinity, height: height, child: btn) : SizedBox(height: height, child: btn);
  }
}

/// #3 — slider header row: label left (13sp white70), live value right
/// (13sp w600 purple); 10dp below to the slider (caller places the slider).
class SliderHeader extends StatelessWidget {
  const SliderHeader({super.key, required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Expanded(
            child: Text(label,
                style: const TextStyle(fontSize: 13, color: Colors.white70))),
        Text(value,
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600, color: kBrandPurple)),
      ]),
    );
  }
}

/// #4 — one cell of a uniform selectable grid. Selected: purple 16% container
/// + check; unselected: 1dp white16 outline.
class SelectCell extends StatelessWidget {
  const SelectCell({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.dashed = false,
    this.labelColor,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool dashed; // "None" style cell (#26)
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final border = selected
        ? Border.all(color: kBrandPurple, width: 1)
        : Border.all(color: kWhite16, width: 1);
    return Material(
      color: selected ? kBrandPurple.withValues(alpha: 0.16) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: border,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          // No check icon: it made labels jump sideways on selection. The
          // fill + border + label color carry the selected state.
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: selected ? kBrandPurple : Colors.white54),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: labelColor ?? (selected ? kBrandPurple : Colors.white70))),
            ),
          ]),
        ),
      ),
    );
  }
}

/// #4 — equal-width selectable grid with fixed cell height and 8dp gaps.
class SelectGrid extends StatelessWidget {
  const SelectGrid({
    super.key,
    required this.columns,
    required this.cellHeight,
    required this.children,
  });
  final int columns;
  final double cellHeight;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      final cells = <Widget>[];
      for (var j = 0; j < columns; j++) {
        final k = i + j;
        if (j > 0) cells.add(const SizedBox(width: 8));
        cells.add(Expanded(
            child: k < children.length
                ? SizedBox(height: cellHeight, child: children[k])
                : const SizedBox.shrink()));
      }
      if (i > 0) rows.add(const SizedBox(height: 8));
      rows.add(Row(children: cells));
    }
    return Column(children: rows);
  }
}

/// #46 — press scale to 0.96 and back (play/pause style buttons).
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child});
  final Widget child;
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 150),
        child: widget.child,
      ),
    );
  }
}

/// #48 — light haptic tick per detent on 0-11 sliders (Android only).
void detentTick(int previous, int current) {
  if (previous != current && Platform.isAndroid) {
    HapticFeedback.selectionClick();
  }
}

/// White at 16% — the spec's outline color for unselected cells.
const Color kWhite16 = Color(0x29FFFFFF);

/// #12 — horizontal scroller with a right-edge fade that signals overflow and
/// hides once scrolled to the end.
class EdgeFadeScroller extends StatefulWidget {
  const EdgeFadeScroller({super.key, required this.child, this.fadeWidth = 28});
  final Widget child;
  final double fadeWidth;
  @override
  State<EdgeFadeScroller> createState() => _EdgeFadeScrollerState();
}

class _EdgeFadeScrollerState extends State<EdgeFadeScroller> {
  final _ctrl = ScrollController();
  bool _atEnd = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (!_ctrl.hasClients) return;
    final end = _ctrl.position.maxScrollExtent <= 0 ||
        _ctrl.offset >= _ctrl.position.maxScrollExtent - 4;
    if (end != _atEnd && mounted) setState(() => _atEnd = end);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      SingleChildScrollView(
          controller: _ctrl, scrollDirection: Axis.horizontal, child: widget.child),
      Positioned(
        right: 0, top: 0, bottom: 0,
        child: IgnorePointer(
          child: AnimatedOpacity(
            opacity: _atEnd ? 0 : 1,
            duration: const Duration(milliseconds: 150),
            child: Container(
              width: widget.fadeWidth,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0),
                    Theme.of(context).scaffoldBackgroundColor,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// #13/#30 — the light-purple tonal button color pair from the spec.
const Color kTonalContainer = Color(0x299D7BFF); // #9D7BFF at 16%
const Color kTonalLabel = Color(0xFFC9B6FF);

/// #26/#33 — 1dp dashed rounded-rect border (the "None" cell / drop-zone).
class DashedRectPainter extends CustomPainter {
  const DashedRectPainter({this.color = kWhite16, this.radius = 12});
  final Color color;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rrect = RRect.fromRectAndRadius(
        Offset.zero & size, Radius.circular(radius));
    final path = Path()..addRRect(rrect);
    const dash = 5.0, gapLen = 4.0;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
        d += dash + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(covariant DashedRectPainter old) =>
      old.color != color || old.radius != radius;
}

/// #26 — column-style selectable tile: icon above a 13sp label, 92dp tall,
/// radius 12; selected = purple 16% + purple border; optional dashed variant.
class SelectTile extends StatelessWidget {
  const SelectTile({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.dashed = false,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final inner = Container(
      decoration: BoxDecoration(
        color: selected ? kBrandPurple.withValues(alpha: 0.16) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: dashed
            ? null
            : Border.all(color: selected ? kBrandPurple : kWhite16, width: 1),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, size: 24, color: selected ? kBrandPurple : Colors.white70),
        const SizedBox(height: 6),
        Text(label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 13,
                height: 1.15,
                color: selected ? kBrandPurple : Colors.white70)),
      ]),
    );
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: dashed && !selected
            ? CustomPaint(painter: const DashedRectPainter(), child: inner)
            : inner,
      ),
    );
  }
}
