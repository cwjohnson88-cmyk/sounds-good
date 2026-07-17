import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../brand.dart';
import '../../l10n/l10n.dart';
import '../../widgets/brand_footer.dart';
import '../tune/eq_preset.dart' show kBuiltInEqPresets;
import 'system432_service.dart';

const Color _accent = kBrandPurple;
const _eqLabels = ['60', '200', '600', '2k', '6k', '12k'];

/// Same named rooms as Pocket Karaoke — mapped to the plugin's space amount.
const List<(String, double)> _rooms = [
  ('Dry', 0.0),
  ('Studio', 0.22),
  ('Room', 0.45),
  ('Hall', 0.7),
  ('Cathedral', 1.0),
];

/// System 432 (Windows desktop): retune EVERYTHING the computer plays —
/// Spotify, YouTube, browsers, games — to 432 Hz, at the audio-driver level,
/// powered by Equalizer APO hosting our sg432 plugin.
class System432Page extends StatefulWidget {
  const System432Page({super.key});
  @override
  State<System432Page> createState() => _System432PageState();
}

class _System432PageState extends State<System432Page> {
  final _svc = System432Service.instance;
  bool _checking = true;
  bool _installed = false;
  bool _on = false;
  bool _busy = false;

  // Sound shaping (persisted; written to the plugin's live-settings file).
  static const _kEq = 'sys432_eq_v1';
  static const _kSpace = 'sys432_space_v1';
  final List<double> _eq = List.filled(6, 0);
  double _space = 0;
  Timer? _writeDebounce;

  @override
  void initState() {
    super.initState();
    LocaleController.instance.addListener(_onLocale);
    _loadShaping().then((_) => _refresh());
  }

  void _onLocale() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    _writeDebounce?.cancel();
    LocaleController.instance.removeListener(_onLocale);
    super.dispose();
  }

  Future<void> _loadShaping() async {
    final p = await SharedPreferences.getInstance();
    final eq = p.getStringList(_kEq);
    if (eq != null) {
      for (var i = 0; i < 6 && i < eq.length; i++) { _eq[i] = double.tryParse(eq[i]) ?? 0; }
    }
    _space = p.getDouble(_kSpace) ?? 0;
    if (mounted) setState(() {});
  }

  /// Debounced: persists the shaping and pushes it to the plugin's live file.
  void _shapingChanged() {
    setState(() {});
    _writeDebounce?.cancel();
    _writeDebounce = Timer(const Duration(milliseconds: 200), () async {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_kEq, [for (final v in _eq) v.toStringAsFixed(2)]);
      await p.setDouble(_kSpace, _space);
      if (_installed) await _svc.writeSettings(_eq, _space);
    });
  }

  Future<void> _refresh() async {
    setState(() => _checking = true);
    _svc.refresh();
    final inst = await _svc.installed;
    final on = inst && await _svc.enabled;
    if (inst) await _svc.writeSettings(_eq, _space); // keep plugin in sync with UI
    if (mounted) setState(() { _installed = inst; _on = on; _checking = false; });
  }

  void _snack(String m) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m))); }

  Future<void> _toggle(bool v) async {
    setState(() => _busy = true);
    final err = v ? await _svc.enable() : await _svc.disable();
    if (!mounted) return;
    setState(() { _busy = false; if (err == null) _on = v; });
    if (err == null && v) await _svc.writeSettings(_eq, _space); // seed live settings
    switch (err) {
      case null:
        _snack(v ? tr('System 432 is ON — everything your computer plays is now retuned.')
                 : tr('System 432 is off — sound is back to normal.'));
        break;
      case 'no-eapo':
        _snack(tr('Equalizer APO was not found. Do step 1 first.'));
        break;
      case 'no-dll':
        _snack(tr('The 432 engine file is missing next to the app. Reinstall the app.'));
        break;
      default:
        _snack(tr('Could not update the audio settings. Try running the app as administrator once.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(tr('Retune your whole computer'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(
        tr('Everything this computer plays — Spotify, YouTube, browsers, games — gets retuned from the 440 Hz standard to 432 Hz, before it reaches your speakers. Powered by Equalizer APO, a free audio tool, running our precision tuning engine.'),
        style: const TextStyle(color: Colors.white70, height: 1.4),
      ),
      const SizedBox(height: 16),

      // Step 1 — Equalizer APO
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(_installed ? Icons.check_circle : Icons.looks_one_outlined,
              color: _installed ? Colors.greenAccent : _accent, size: 22),
          const SizedBox(width: 8),
          Expanded(child: Text(
            _installed ? tr('Equalizer APO is installed') : tr('Step 1 · Install Equalizer APO (free, one time)'),
            style: const TextStyle(fontWeight: FontWeight.w600))),
          if (_checking) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        if (!_installed && !_checking) ...[
          const SizedBox(height: 8),
          Text(tr('1. Download and run the installer.\n2. In its device list, tick your speakers and headphones, then OK.\n3. Restart the computer, come back here, and press "Check again".'),
              style: const TextStyle(color: Colors.white70, height: 1.5, fontSize: 13)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 4, children: [
            FilledButton.tonalIcon(
              onPressed: () => launchUrl(Uri.parse(System432Service.downloadUrl), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.download, size: 18),
              label: Text(tr('Download Equalizer APO'))),
            OutlinedButton.icon(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(tr('Check again'))),
          ]),
        ],
      ]))),
      const SizedBox(height: 8),

      // Step 2 — the switch
      Card(child: SwitchListTile(
        secondary: Icon(Icons.public, color: _on ? _accent : Colors.white38),
        title: Text(tr('System 432'), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(_on
            ? tr('ON — your whole computer plays at 432 Hz.')
            : tr('Off — sound plays as normal.')),
        value: _on,
        activeThumbColor: _accent,
        onChanged: (!_installed || _busy) ? null : _toggle,
      )),
      const SizedBox(height: 8),

      // Sound shaping — full EQ + room, applied to the whole computer, live.
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.equalizer, size: 20, color: _accent),
          const SizedBox(width: 8),
          Text(tr('Sound shaping'), style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 2),
        Text(tr('Shapes everything the computer plays. Changes apply live.'),
            style: const TextStyle(fontSize: 12, color: Colors.white54)),
        const SizedBox(height: 10),
        Text(tr('EQ presets'), style: const TextStyle(fontSize: 11, color: Colors.white54)),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final p in kBuiltInEqPresets)
            ChoiceChip(label: Text(p.name), selected: _eqMatches(p.gains),
                onSelected: !_installed ? null : (_) {
                  for (var i = 0; i < 6; i++) { _eq[i] = p.gains[i]; }
                  _shapingChanged();
                }),
        ]),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < 6; i++)
            Expanded(child: Column(children: [
              SizedBox(height: 90, child: RotatedBox(quarterTurns: 3, child: Slider(
                  value: _eq[i], min: -12, max: 12,
                  onChanged: !_installed ? null : (v) { _eq[i] = v; _shapingChanged(); }))),
              Text(_eqLabels[i], style: const TextStyle(fontSize: 10, color: Colors.white54)),
            ])),
        ]),
        const SizedBox(height: 6),
        Text(tr('Headspace · room'), style: const TextStyle(fontSize: 11, color: Colors.white54)),
        const SizedBox(height: 2),
        Text(tr('Adds a sense of room to make it sound fuller.'),
            style: const TextStyle(fontSize: 10, color: Colors.white38)),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final r in _rooms)
            ChoiceChip(label: Text(tr(r.$1)), selected: (_space - r.$2).abs() < 0.01,
                onSelected: !_installed ? null : (_) { _space = r.$2; _shapingChanged(); }),
        ]),
      ]))),
      const SizedBox(height: 14),

      // Notes
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Good to know'), style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(
          '• ${tr('It applies to ALL sound, including system sounds and videos.')}\n'
          '• ${tr('Videos may show a barely-noticeable lip-sync offset (about a tenth of a second).')}\n'
          '• ${tr('While System 432 is ON, keep this app\'s own Hertz tuning on 440 · Standard — otherwise music played inside the app gets shifted twice.')}\n'
          '• ${tr('The switch takes effect instantly — no restart needed once set up.')}',
          style: const TextStyle(color: Colors.white70, height: 1.6, fontSize: 13),
        ),
      ]))),
      const SizedBox(height: 16),
      const Divider(),
      const BrandFooter(),
    ]);
  }

  bool _eqMatches(List<double> g) {
    for (var i = 0; i < 6; i++) { if (_eq[i].round() != g[i].round()) return false; }
    return true;
  }
}
