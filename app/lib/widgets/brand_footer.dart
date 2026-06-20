import 'dart:io' show Platform;
import 'package:flutter/material.dart';

/// The "Sounds Great" feature-graphic banner, shown at the bottom of each page
/// (under the divider) in place of the old per-page disclaimer text — those
/// safety notes now live in the menu's "About & safety" section. Full-width,
/// rounded, keeps the artwork's 1024×500 aspect ratio at any screen size.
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
    return Column(
      children: [
        const Divider(),
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 1024 / 500,
              child: Image.asset(
                'assets/branding/feature_graphic.png',
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
