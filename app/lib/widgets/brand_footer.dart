import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import '../brand.dart';
import '../l10n/l10n.dart';

/// The "Sounds Great" brand banner at the bottom of each page (under the
/// divider), in place of the old per-page disclaimer text — those safety notes
/// live in the menu's "About & safety" section.
///
/// Built from WIDGETS, not the baked feature-graphic image, so:
///  - the name + tagline translate INSTANTLY with the language switch, and
///  - it runs full-bleed edge-to-edge (an OverflowBox escapes the page's
///    horizontal padding), square corners, straight across the screen.
///
/// Mobile only — on desktop (Windows/macOS/Linux) it renders nothing, since the
/// big banner eats too much vertical space on a larger window.
class BrandFooter extends StatelessWidget {
  const BrandFooter({super.key});

  @override
  Widget build(BuildContext context) {
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      return const SizedBox.shrink();
    }
    final w = MediaQuery.sizeOf(context).width;
    const h = 120.0;
    return Column(
      children: [
        const Divider(),
        const SizedBox(height: 12),
        SizedBox(
          height: h,
          width: double.infinity,
          // Full-bleed: the page ListViews have symmetric horizontal padding,
          // so forcing the child to the SCREEN width and letting it overflow
          // centers it exactly edge-to-edge.
          child: OverflowBox(
            minWidth: w,
            maxWidth: w,
            child: ListenableBuilder(
              listenable: LocaleController.instance,
              builder: (context, _) => Container(
                width: w,
                height: h,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xFF0B0D18), Color(0xFF231447), Color(0xFF3A2470)],
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset('assets/branding/app_glyph.png', width: 62, height: 62),
                    const SizedBox(width: 16),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Sounds Great'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kBrandPurple,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            tr('Customize your vibe'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              letterSpacing: 1.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
