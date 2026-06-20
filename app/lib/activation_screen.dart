import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'brand.dart';
import 'entitlements.dart';
import 'license.dart';
import 'l10n/l10n.dart';

const _buyUrl = 'https://practicalpathpdfs.com/apps/sounds-great/';

/// Desktop-only gate. The Windows app is a paid product (Lemon Squeezy) with no
/// free tier, so it stays on this screen until a valid license key is activated.
/// On success Entitlements unlocks and the app's root rebuilds into HomePage.
class ActivationScreen extends StatefulWidget {
  const ActivationScreen({super.key});
  @override
  State<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends State<ActivationScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _activate() async {
    setState(() { _busy = true; _error = null; });
    final res = await LicenseService.activate(_controller.text);
    if (!mounted) return;
    if (res.ok) return; // Entitlements notified -> root rebuilds to HomePage
    setState(() { _busy = false; _error = res.error; });
  }

  Future<void> _buy() async {
    final uri = Uri.parse(_buyUrl);
    if (await canLaunchUrl(uri)) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Image.asset('assets/branding/app_glyph.png', width: 88, height: 88),
                const SizedBox(height: 16),
                Text('Sounds Great',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: kBrandPurple)),
                const SizedBox(height: 4),
                Text(tr('Desktop edition'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, color: Colors.white60)),
                const SizedBox(height: 28),
                Text(tr('Activate your copy'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(tr('Enter the license key from your purchase email. It works on up to 3 of your computers.'),
                    style: const TextStyle(fontSize: 13, color: Colors.white70, height: 1.4)),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  enabled: !_busy,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _busy ? null : _activate(),
                  decoration: InputDecoration(
                    hintText: 'XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX',
                    labelText: tr('License key'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: const TextStyle(fontSize: 13, color: Color(0xFFE24B4A))),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: kBrandPurple, foregroundColor: const Color(0xFF0B0D18),
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: _busy ? null : _activate,
                  child: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(tr('Activate'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: _buy,
                  child: Text(tr("Don't have a key? Buy Sounds Great Desktop")),
                ),
                if (kDebugMode)
                  TextButton(
                    onPressed: () => Entitlements.instance.setLicense('dev', 'dev'),
                    child: const Text('dev: skip activation', style: TextStyle(fontSize: 11, color: Colors.white38)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
