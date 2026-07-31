// First-launch + always-available safety/compliance disclaimer (spec §9).
// Original wording (not copied from another app). Shown once on first launch
// (must be acknowledged) and any time via the app-bar info button.
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'brand.dart';
import 'entitlements.dart';
import 'license.dart';
import 'l10n/l10n.dart';

const Color _accent = kBrandPurple;
const String _kAckKey = 'disclaimer_ack_v1';

// Hidden reviewer / support unlock. Google Play reviewers can't use the free trial
// or make purchases, so paywalled content needs a no-purchase way in. In the About
// dialog, tapping the version line 5 times opens a code prompt; entering this code
// unlocks the full version. It's not discoverable by normal users (hidden gesture +
// secret code), so it isn't a public bypass. Given to Google in the App access form.
const String kReviewerUnlockCode = 'SG-REVIEW-2026';

Future<void> _promptReviewerCode(BuildContext pageContext) async {
  final ctrl = TextEditingController();
  try {
    await showDialog<void>(
    context: pageContext,
    builder: (ctx) => AlertDialog(
      title: const Text('Access code'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        autocorrect: false,
        decoration: const InputDecoration(hintText: 'Enter access code', border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          onPressed: () async {
            final ok = ctrl.text.trim().toUpperCase() == kReviewerUnlockCode;
            if (ok) await Entitlements.instance.setFull(true);
            if (ctx.mounted) Navigator.pop(ctx);
            if (pageContext.mounted) {
              // A wrong code used to close silently — a reviewer who typos the
              // documented code would conclude it doesn't work.
              ScaffoldMessenger.of(pageContext).showSnackBar(SnackBar(
                  content: Text(ok ? 'Full version unlocked.' : 'That code was not recognized.')));
            }
          },
          child: const Text('Unlock'),
        ),
      ],
    ),
    );
  } finally {
    ctrl.dispose(); // was leaked on every open
  }
}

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
    // First launch is a COMPLIANCE gate: the system back gesture must not
    // dismiss it (barrierDismissible alone doesn't stop back).
    builder: (ctx) => PopScope(
      canPop: !firstLaunch,
      child: AlertDialog(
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
              StatefulBuilder(
                builder: (c, setLocal) {
                  var taps = 0;
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Tap the version line 5x to open the hidden reviewer/support
                      // unlock code prompt (see kReviewerUnlockCode).
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () async {
                          taps++;
                          if (taps >= 5) { taps = 0; await _promptReviewerCode(context); }
                        },
                        child: const Text('Sounds Great · v1.0.0',
                            style: TextStyle(fontSize: 11, color: Colors.white38)),
                      ),
                      if (Entitlements.isDesktop)
                        // Desktop: free this machine's activation (e.g. moving computers).
                        OutlinedButton.icon(
                          onPressed: () async {
                            await LicenseService.deactivateThisDevice();
                            if (c.mounted) Navigator.of(c).pop();
                          },
                          icon: const Icon(Icons.logout, size: 14),
                          label: Text(tr('Deactivate this device'), style: const TextStyle(fontSize: 11)),
                        )
                      else if (kDebugMode)
                        // Debug builds only: quick tier cycle for our own testing.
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
                  );
                },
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
    )),
  );
}
