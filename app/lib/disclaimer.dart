// First-launch + always-available safety/compliance disclaimer (spec §9).
// Original wording (not copied from another app). Shown once on first launch
// (must be acknowledged) and any time via the app-bar info button.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'brand.dart';
import 'entitlements.dart';
import 'license.dart';
import 'l10n/l10n.dart';

const Color _accent = kBrandPurple;
const String _kAckKey = 'disclaimer_ack_v1';

const String kDisclaimerText =
    'Sounds Great is for entertainment and personal experimentation only.\n\n'
    'The app produces sounds, tones, and frequencies. It is NOT a medical device and does '
    'not diagnose, treat, cure, or prevent any condition. Tone names and any traditional '
    'associations (for example Solfeggio or chakra references) describe the sound or its '
    'heritage — they are not claims that any sound produces a physical, psychological, or '
    'medical effect. Nothing in the app is medical advice.\n\n'
    'For your comfort and safety:\n'
    '•  Keep the volume at a comfortable level.\n'
    '•  Binaural tones are made for stereo headphones.\n'
    '•  If you have epilepsy or a seizure disorder, are pregnant, or use a pacemaker or '
    'another implanted device, please talk with a health professional before use.\n\n'
    'Any historical frequency information is offered as reference only, not medical advice. '
    'If you have a health concern, consult a qualified professional.';

/// Shows the disclaimer once on first launch (blocking until acknowledged).
Future<void> maybeShowFirstLaunchDisclaimer(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_kAckKey) ?? false) return;
  if (!context.mounted) return;
  await showDisclaimerDialog(context, firstLaunch: true);
  await prefs.setBool(_kAckKey, true);
}

/// Shows the disclaimer. On first launch it must be acknowledged (no dismiss).
Future<void> showDisclaimerDialog(BuildContext context, {bool firstLaunch = false}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: !firstLaunch,
    builder: (ctx) => AlertDialog(
      title: Row(children: [
        const Icon(Icons.health_and_safety_outlined, color: _accent),
        const SizedBox(width: 10),
        Expanded(child: Text(tr('Before you begin'))),
      ]),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              brandedText(tr(kDisclaimerText), style: const TextStyle(fontSize: 13, height: 1.45)),
              const SizedBox(height: 16),
              // Dev-only toggle to flip the Full Unlock flag for testing both
              // tiers. TODO: remove before store submission.
              StatefulBuilder(
                builder: (c, setLocal) => Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Sounds Great · v1.0.0',
                        style: TextStyle(fontSize: 11, color: Colors.white38)),
                    if (Entitlements.isDesktop)
                      // Desktop: free this machine's activation (e.g. moving computers),
                      // then return to the activation screen.
                      OutlinedButton.icon(
                        onPressed: () async {
                          await LicenseService.deactivateThisDevice();
                          if (c.mounted) Navigator.of(c).pop();
                        },
                        icon: const Icon(Icons.logout, size: 14),
                        label: Text(tr('Deactivate this device'), style: const TextStyle(fontSize: 11)),
                      )
                    else
                      // Mobile: cycle TRIAL -> FULL -> FREE for on-device testing.
                      // TODO: remove before store submission.
                      OutlinedButton.icon(
                        onPressed: () async {
                          final e = Entitlements.instance;
                          if (e.inTrial) {
                            await e.devSet(full: true, trialActive: false);
                          } else if (e.isFull) {
                            await e.devSet(full: false, trialActive: false);
                          } else {
                            await e.devSet(full: false, trialActive: true);
                          }
                          setLocal(() {});
                        },
                        icon: Icon(Entitlements.instance.isFull ? Icons.lock_open : Icons.lock, size: 14),
                        label: Text('dev: ${Entitlements.instance.devState}',
                            style: const TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _accent, foregroundColor: const Color(0xFF0B0D18)),
          onPressed: () => Navigator.pop(ctx),
          child: Text(firstLaunch ? tr('I understand') : tr('Close')),
        ),
      ],
    ),
  );
}
