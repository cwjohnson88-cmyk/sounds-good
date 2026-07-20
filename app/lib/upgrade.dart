import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'billing.dart';
import 'brand.dart';
import 'entitlements.dart';
import 'l10n/l10n.dart';

/// Displayed price of the one-time Full Unlock. Keep in sync with the store
/// product price when billing is wired.
const String kFullPrice = '\$19.99';

/// Convenience getter used by gated screens.
bool get isFull => Entitlements.instance.isFull;

/// The volume level actually sent to the engine: the free tier is capped at 5 so
/// a higher value set during the trial can't leak through after it ends. (The
/// VolumeBar UI caps the slider too; this guards the programmatic push paths.)
int volumeForEngine(int level) => isFull ? level : (level > 5 ? 5 : level);

/// Launch the real Google Play purchase for the full unlock. (Debug builds still
/// unlock instantly so the two tiers stay testable without the store.) Success is
/// delivered asynchronously by BillingService via the purchase stream, which flips
/// Entitlements and refreshes every gated screen live.
Future<void> purchaseFullUnlock(BuildContext context) async {
  if (kDebugMode) {
    await Entitlements.instance.setFull(true);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unlocked (debug build)')));
    }
    return;
  }
  final err = await BillingService.instance.buy();
  if (err != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
  }
}

/// Restore a previous purchase (re-delivers it via the purchase stream).
Future<void> restorePurchase(BuildContext context) async {
  await BillingService.instance.restore();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('Checking for a previous purchase…'))));
  }
}

/// What the unlock includes — shown in the sheet.
const List<String> _unlockPoints = [
  'Tune your music to 432 Hz (Corrected)',
  'Open the room with real 3D Space',
  'Volume all the way to 11 — the full supercharge',
  'Manual EQ, saved settings & the creator one-tap',
  'The full Meditation Composer — record, layer, 3D, export',
  'All Sleep soundscapes, binaural beds & tone layering',
  'Layer multiple tones · MP3 export everywhere',
];

/// The upgrade bottom sheet. Open from any locked control.
Future<void> showUpgradeSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.auto_awesome, color: kBrandPurple),
            const SizedBox(width: 10),
            Text(tr('Unlock everything'),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 2),
          Builder(builder: (_) {
            final ent = Entitlements.instance;
            final String sub;
            if (ent.inTrial) {
              final d = ent.trialDaysLeft;
              sub = '${tr('Free trial')} · $d ${tr(d == 1 ? 'day left' : 'days left')}';
            } else if (ent.trialEnded) {
              sub = tr('Your free trial has ended');
            } else {
              sub = tr('One-time purchase · no subscription, ever');
            }
            return Text(sub, style: const TextStyle(fontSize: 13, color: Colors.white70));
          }),
          const SizedBox(height: 16),
          for (final p in _unlockPoints)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.check, size: 18, color: kBrandPurple),
                const SizedBox(width: 8),
                Expanded(child: Text(tr(p), style: const TextStyle(fontSize: 13))),
              ]),
            ),
          const SizedBox(height: 8),
          SizedBox(
            height: 50,
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kBrandPurple, foregroundColor: const Color(0xFF0B0D18)),
              onPressed: () async {
                Navigator.pop(ctx);
                await purchaseFullUnlock(context);
              },
              child: Text(tr('Unlock — $kFullPrice'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
          Center(
            child: TextButton(
              onPressed: () { Navigator.pop(ctx); restorePurchase(context); },
              child: Text(tr('Restore purchase')),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Wraps a control subtree. When [locked], dims it, blocks interaction, stamps
/// a small lock chip, and routes taps to the upgrade sheet.
class Gated extends StatelessWidget {
  const Gated({super.key, required this.locked, required this.child});
  final bool locked;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!locked) return child;
    return Stack(
      children: [
        IgnorePointer(child: Opacity(opacity: 0.38, child: child)), // spec #41
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => showUpgradeSheet(context),
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: _lockChip(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// Spec #41: 24dp chip, radius 12, purple-16% container, C9B6FF icon + label.
Widget _lockChip() => Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: kBrandPurple.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.lock, size: 14, color: Color(0xFFC9B6FF)),
        const SizedBox(width: 5),
        Text(tr('Full version'), style: const TextStyle(fontSize: 11, color: Color(0xFFC9B6FF), fontWeight: FontWeight.w600)),
      ]),
    );

/// Full-screen "preview" shown in place of a locked module (e.g. the Composer).
class LockedModule extends StatelessWidget {
  const LockedModule({super.key, required this.icon, required this.title, required this.blurb});
  final IconData icon;
  final String title;
  final String blurb;

  @override
  Widget build(BuildContext context) {
    // Spec #42: unified locked-preview layout — lock glyph, "<Page> is part of
    // the full version" title line, capability blurb, primary unlock CTA and a
    // "See what's included" text link (both open the upgrade sheet).
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock, size: 48, color: Colors.white38),
            const SizedBox(height: 16),
            Text('${tr(title)} — ${tr('part of the full version')}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.95))),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Text(tr(blurb), textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.white70, height: 1.45)),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: kBrandPurple, foregroundColor: const Color(0xFF0B0D18),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                onPressed: () => showUpgradeSheet(context),
                icon: const Icon(Icons.lock_open, size: 22),
                label: Text(tr('Unlock everything')),
              ),
            ),
            TextButton(
              onPressed: () => showUpgradeSheet(context),
              child: Text(tr("See what's included"),
                  style: const TextStyle(fontSize: 13, color: Color(0xFFC9B6FF))),
            ),
          ],
        ),
      ),
    );
  }
}
