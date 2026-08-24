import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../audio/sg_hear_ffi.dart';
import '../../audio/audio_bus.dart';
import '../../brand.dart';
import '../../l10n/l10n.dart';
import '../../widgets/brand_footer.dart';
import '../../widgets/polish.dart';

const Color _accent = kBrandPurple;

/// Clarity presets: EQ curves aimed at making nearby voices easier to pick out.
/// (60/200/600/2k/6k/12k bands — speech intelligibility lives at 2k-6k.)
const List<(String, List<double>)> _clarity = [
  ('Natural', [0, 0, 0, 0, 0, 0]),
  ('Clear voice', [0, -2, 0, 4, 6, 2]),
  ('Bright', [0, -3, 0, 6, 9, 6]),
];

/// Sound Amplifier — boosts the sounds around you into your earbuds, live.
/// FREE tier by design. Compliance: strictly a sound utility ("hear the TV /
/// lecture / conversation better") — never medical wording.
class HearPage extends StatefulWidget {
  const HearPage({super.key});
  @override
  State<HearPage> createState() => _HearPageState();
}

class _HearPageState extends State<HearPage> {
  SgHearEngine? _engine;
  String? _loadError;
  bool _running = false;

  static const _kBoost = 'hear_boost_v1';
  static const _kClarity = 'hear_clarity_v1';
  static const _kGate = 'hear_gate_v1';
  static const _kBalance = 'hear_balance_v1';
  int _boost = 3;          // gentle default: +9 dB
  int _claritySel = 0;
  bool _gate = false;
  double _balance = 0;

  late final VoidCallback _busStop = _stopForBus;

  @override
  void initState() {
    super.initState();
    try { _engine = SgHearEngine(); } catch (e) { _loadError = '$e'; }
    LocaleController.instance.addListener(_onLocale);
    _loadPrefs();
  }

  void _onLocale() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    LocaleController.instance.removeListener(_onLocale);
    AudioBus.instance.release(_busStop);
    _engine?.dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    _boost = p.getInt(_kBoost) ?? 3;
    _claritySel = p.getInt(_kClarity) ?? 0;
    _gate = p.getBool(_kGate) ?? false;
    _balance = p.getDouble(_kBalance) ?? 0;
    if (mounted) setState(() {});
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(_kBoost, _boost);
    await p.setInt(_kClarity, _claritySel);
    await p.setBool(_kGate, _gate);
    await p.setDouble(_kBalance, _balance);
  }

  void _pushAll() {
    final e = _engine; if (e == null) return;
    e.boost = _boost;
    e.balance = _balance;
    e.gate = _gate;
    final g = _clarity[_claritySel].$2;
    for (var i = 0; i < 6; i++) { e.setEqBand(i, g[i]); }
  }

  void _stopForBus() {
    _engine?.stop();
    if (mounted) setState(() => _running = false);
  }

  Future<bool> _ensureMic() async {
    if (!Platform.isAndroid && !Platform.isIOS) return true;
    return (await Permission.microphone.request()).isGranted;
  }

  void _snack(String m) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m))); }

  Future<void> _toggle() async {
    final e = _engine; if (e == null) return;
    if (_running) {
      e.stop();
      AudioBus.instance.release(_busStop);
      setState(() => _running = false);
      return;
    }
    if (!await _ensureMic()) { _snack(tr('Microphone permission is needed to listen.')); return; }
    AudioBus.instance.claim(_busStop);
    _pushAll();
    if (!e.start()) {
      AudioBus.instance.release(_busStop);
      _snack(tr('Could not open the microphone.'));
      return;
    }
    if (!mounted) return;
    setState(() => _running = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('${tr('Audio engine unavailable')}\n$_loadError', textAlign: TextAlign.center)));
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(tr('Hear more of what\'s around you'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(tr('Boosts the sound around you straight into your earbuds — a quiet talk, a lecture, the TV at low volume. With ordinary earbuds in, you just look like you\'re listening to music.'),
          style: const TextStyle(color: Colors.white70, height: 1.4)),
      const SizedBox(height: 12),

      // Earbuds-required warning (feedback!) — must stay prominent.
      Card(color: const Color(0x24E5484D), child: Padding(padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.headphones, size: 22, color: Color(0xFFE5484D)),
        const SizedBox(width: 10),
        Expanded(child: Text(tr('Earbuds or headphones required — through the phone\'s speaker the sound would loop into a squeal. Start low and raise the boost to a comfortable level.'),
            style: TextStyle(fontSize: 13, height: 1.45, color: Colors.white.withValues(alpha: 0.8)))),
      ]))),
      const SizedBox(height: 12),

      PrimaryButton(
        label: _running ? tr('Stop listening') : tr('Start listening'),
        icon: _running ? Icons.hearing_disabled : Icons.hearing,
        height: 56,
        background: _running ? const Color(0xFFE5484D) : _accent,
        foreground: _running ? Colors.white : const Color(0xFF0B0D18),
        onPressed: _toggle,
      ),
      const SizedBox(height: 16),

      // Boost 0..11 (free — no cap; this page is a free feature).
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        MicroLabel(tr('BOOST'), top: 0),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10)),
          child: Slider(value: _boost.toDouble(), min: 0, max: 11, divisions: 11,
              onChanged: (v) {
                final nv = v.round();
                detentTick(_boost, nv); // spec #48
                setState(() => _boost = nv); _engine?.boost = _boost; _savePrefs();
              }),
        ),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (var i = 0; i <= 11; i++)
            Text('$i', style: TextStyle(
                fontSize: i == _boost ? 14 : 11,
                color: i == _boost ? _accent : Colors.white38,
                fontWeight: i == _boost ? FontWeight.w700 : FontWeight.normal)),
        ]),
      ]))),
      const SizedBox(height: 8),

      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        MicroLabel(tr('Clarity'), top: 0),
        SelectGrid(columns: 3, cellHeight: 38, children: [
          for (var i = 0; i < _clarity.length; i++)
            SelectCell(label: tr(_clarity[i].$1), selected: _claritySel == i,
                onTap: () {
                  setState(() => _claritySel = i);
                  final g = _clarity[i].$2;
                  for (var b = 0; b < 6; b++) { _engine?.setEqBand(b, g[b]); }
                  _savePrefs();
                }),
        ]),
        const SizedBox(height: 8),
        SwitchListTile(contentPadding: EdgeInsets.zero,
            title: Text(tr('Reduce background noise')),
            subtitle: Text(tr('Softens steady hiss and hum between sounds.'), style: const TextStyle(fontSize: 11)),
            value: _gate, activeThumbColor: _accent,
            onChanged: (v) { setState(() => _gate = v); _engine?.gate = v; _savePrefs(); }),
        const SizedBox(height: 4),
        SliderHeader(
          label: tr('Left · Right balance'),
          value: _balance.abs() <= 0.02
              ? tr('Center')
              : '${_balance < 0 ? 'L' : 'R'} ${(_balance.abs() * 100).round()}%',
        ),
        Row(children: [
          const Text('L', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white54)),
          Expanded(child: Slider(value: _balance, min: -1, max: 1,
              onChanged: (v) { setState(() => _balance = v); _engine?.balance = v; _savePrefs(); })),
          const Text('R', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white54)),
        ]),
        if (_balance.abs() > 0.02)
          Center(child: TextButton(
              onPressed: () { setState(() => _balance = 0); _engine?.balance = 0; _savePrefs(); },
              child: Text(tr('Center balance')))),
      ]))),
      const SizedBox(height: 12),

      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Good to know'), style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(
          '• ${tr('Bluetooth earbuds add a small delay — wired earbuds feel the most natural.')}\n'
          '• ${tr('A loud-sound safety limiter is always on.')}\n'
          '• ${tr('Keep the volume comfortable — this is a listening tool, for fun and convenience.')}',
          style: const TextStyle(color: Colors.white70, height: 1.6, fontSize: 13),
        ),
      ]))),
      const SizedBox(height: 16),
      const BrandFooter(),
    ]);
  }
}
