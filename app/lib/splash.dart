import 'package:flutter/material.dart';
import 'brand.dart';
import 'l10n/l10n.dart';

const _bg = Color(0xFF0B0D18); // brand dark background (matches native splash)

/// Animated opening screen: the lotus rises and breathes inside expanding sound
/// ripples, then the "Sounds Good" wordmark and tagline fade up. Calls [onDone]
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
                  width: 280,
                  height: 280,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // radiating sound ripples
                      CustomPaint(
                        size: const Size(280, 280),
                        painter: _RipplePainter(_ripple.value, _glow.value),
                      ),
                      // soft glow behind the lotus
                      Container(
                        width: 200,
                        height: 200,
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
                          child: Image.asset('assets/branding/app_glyph.png', width: 132, height: 132),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                // "Sounds Good" wordmark in brand purple
                Opacity(
                  opacity: _wordFade.value.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, _wordRise.value),
                    child: const Text('Sounds Good',
                        style: TextStyle(
                          color: kBrandPurple,
                          fontSize: 36,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        )),
                  ),
                ),
                const SizedBox(height: 8),
                // tagline
                Opacity(
                  opacity: _tagFade.value.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, _tagRise.value),
                    child: Text(tr('Customize your vibe'),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 15,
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
    final minR = size.width * 0.20;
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
