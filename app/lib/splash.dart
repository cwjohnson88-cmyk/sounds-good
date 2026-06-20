import 'package:flutter/material.dart';
import 'brand.dart';
import 'l10n/l10n.dart';

const _bg = Color(0xFF0B0D18); // brand dark background (matches native splash)

/// Animated opening screen: the lotus rises and breathes inside expanding sound
/// ripples, then the "Sounds Great" wordmark and tagline fade up. Calls [onDone]
/// after a brief hold so the host can cross-fade into the app.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _intro;  // one-shot entrance
  late final AnimationController _ripple; // continuous radiating rings
  late final AnimationController _pulse;  // gentle lotus "breathing"
  bool _done = false;

  late final Animation<double> _lotusScale = Tween(begin: 0.55, end: 1.0)
      .animate(_seg(0.05, 0.50, Curves.easeOutBack));
  late final Animation<double> _lotusFade = _seg(0.05, 0.40);
  late final Animation<double> _wordFade = _seg(0.34, 0.62);
  late final Animation<double> _wordRise = Tween(begin: 20.0, end: 0.0).animate(_seg(0.34, 0.64, Curves.easeOut));
  late final Animation<double> _tagFade = _seg(0.56, 0.85);
  late final Animation<double> _tagRise = Tween(begin: 12.0, end: 0.0).animate(_seg(0.56, 0.88, Curves.easeOut));
  late final Animation<double> _glow = _seg(0.0, 0.6);

  Animation<double> _seg(double a, double b, [Curve c = Curves.easeOut]) =>
      CurvedAnimation(parent: _intro, curve: Interval(a, b, curve: c));

  @override
  void initState() {
    super.initState();
    _ripple = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000))..repeat();
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat(reverse: true);
    _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed && !_done) {
          _done = true;
          // Longer hold so the lotus + wordmark linger before the app opens.
          Future.delayed(const Duration(milliseconds: 1600), () { if (mounted) widget.onDone(); });
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _intro.dispose();
    _ripple.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Scale the whole splash to the screen so it fills a big desktop window the
    // way it fills a phone. Phones stay at the original 280 box (k≈1); desktop
    // windows scale up. Baseline 280 = the original phone size.
    final shortest = MediaQuery.sizeOf(context).shortestSide;
    final box = (shortest * 0.62).clamp(280.0, 520.0);
    final k = box / 280.0;
    return Scaffold(
      backgroundColor: _bg,
      body: Center(
        child: AnimatedBuilder(
          animation: Listenable.merge([_intro, _ripple, _pulse]),
          builder: (context, _) {
            final breathe = 1.0 + 0.045 * _pulse.value; // subtle in/out
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 280 * k,
                  height: 280 * k,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // radiating sound ripples
                      CustomPaint(
                        size: Size(280 * k, 280 * k),
                        painter: _RipplePainter(_ripple.value, _glow.value),
                      ),
                      // soft glow behind the lotus
                      Container(
                        width: 200 * k,
                        height: 200 * k,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(colors: [
                            kBrandPurple.withValues(alpha: 0.22 * _glow.value * breathe),
                            kBrandPurple.withValues(alpha: 0.0),
                          ]),
                        ),
                      ),
                      // the lotus mark
                      Transform.scale(
                        scale: _lotusScale.value * breathe,
                        child: Opacity(
                          opacity: _lotusFade.value.clamp(0.0, 1.0),
                          child: Image.asset('assets/branding/app_glyph.png', width: 132 * k, height: 132 * k),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 6 * k),
                // "Sounds Great" wordmark in brand purple
                Opacity(
                  opacity: _wordFade.value.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, _wordRise.value),
                    child: Text(tr('Sounds Great'),
                        style: TextStyle(
                          color: kBrandPurple,
                          fontSize: 36 * k,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        )),
                  ),
                ),
                SizedBox(height: 8 * k),
                // tagline
                Opacity(
                  opacity: _tagFade.value.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, _tagRise.value),
                    child: Text(tr('Customize your vibe'),
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 15 * k,
                          letterSpacing: 1.5,
                        )),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Concentric rings expanding outward from the centre — the "sound" radiating
/// from the lotus. [t] is a repeating 0..1 phase; [intensity] fades them in.
class _RipplePainter extends CustomPainter {
  _RipplePainter(this.t, this.intensity);
  final double t;
  final double intensity;

  static const _rings = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    // Start the innermost ring just OUTSIDE the lotus (the glyph is ~0.47 of this
    // box wide, i.e. ~0.235 radius) so the first ring clears the mark cleanly
    // instead of cutting through it. Outer rings stay equidistant out to the edge.
    final minR = size.width * 0.28;
    final maxR = size.width * 0.50;
    for (var i = 0; i < _rings; i++) {
      final phase = (t + i / _rings) % 1.0;
      final r = minR + (maxR - minR) * phase;
      final op = (1.0 - phase) * 0.45 * intensity;
      if (op <= 0) continue;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 + 1.4 * (1.0 - phase)
        ..color = kBrandPurple.withValues(alpha: op);
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RipplePainter old) =>
      old.t != t || old.intensity != intensity;
}
