import 'dart:async';
import 'dart:io' show Platform;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../audio/sg_scene_ffi.dart';
import '../../audio/sg_voice_ffi.dart';
import '../../audio/audio_bus.dart';
import '../voice/voice_take.dart' show saveVoiceWav;
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import '../../widgets/polish.dart';
import '../../export/export_flow.dart';
import '../../util/num_format.dart';
import '../../widgets/volume_bar.dart';
import '../../widgets/brand_footer.dart';
import '../solfeggio/solfeggio_tone.dart';
import '../chakra/chakra_tone.dart';
import 'spatial_stage.dart';
import 'composer_scene.dart';

const _accent = Color(0xFF9D7BFF);

// One entry in the composer's instrument palette: either a built-in synth
// element (kind 0..7) or the user's own dropped-in sound.
class _PaletteItem {
  _PaletteItem({required this.name, required this.icon, this.element = -1, this.path = ''});
  final String name;
  final IconData icon;
  final int element; // >=0 = built-in Element::Kind; -1 = a user file
  final String path;
  bool get isElement => element >= 0;
}

List<_PaletteItem> _defaultPalette() => [
      _PaletteItem(name: 'Heartbeat', icon: Icons.favorite_border, element: 0),
      _PaletteItem(name: 'Soft drum', icon: Icons.album_outlined, element: 1),
      _PaletteItem(name: 'Flute', icon: Icons.air, element: 2),
      _PaletteItem(name: 'Bell', icon: Icons.notifications_none, element: 3),
      _PaletteItem(name: 'Wind chimes', icon: Icons.toys_outlined, element: 4),
      _PaletteItem(name: 'Singing bowl', icon: Icons.spa_outlined, element: 5),
      _PaletteItem(name: 'Harp', icon: Icons.music_note, element: 6),
      _PaletteItem(name: 'Wood block', icon: Icons.crop_square, element: 7),
    ];

IconData _elementIcon(int kind) =>
    _defaultPalette().firstWhere((p) => p.element == kind, orElse: () => _defaultPalette().first).icon;

class _Layer {
  _Layer(this.id, this.label, this.icon, this.level,
      {this.canSpatialize = true, this.kind = 'tone', this.params = const {}});
  final int id;
  final String label;
  final IconData icon;
  double level;
  final bool canSpatialize; // binaural beats are already a two-ear effect -> no 3D
  final String kind;        // tone | binaural | ambience | file (to recreate on load)
  final Map<String, dynamic> params; // kind-specific (hz / carrier+beat / scape / path)
  // 3D placement (basic controls; full drag-the-head UI comes later).
  bool spatial = false;
  double azDeg = 0; // 0 = front, +90 right, ±180 behind, -90 left
  double elDeg = 0; // +90 above, -90 below
  double dist = 1.0; // 1 = reference; <1 nearer, >1 farther
  bool orbit = false; // auto-circle around the head (orbital sound)
  double orbitSpeed = 0.1; // revolutions per second
  // Timeline (shared playhead). stopSec 0 = plays until you stop.
  double startSec = 0, fadeInSec = 0, fadeOutSec = 0, stopSec = 0;
  bool loop = true; // file tracks: loop vs one-shot
}

class ComposerPage extends StatefulWidget {
  const ComposerPage({super.key});
  @override
  State<ComposerPage> createState() => _ComposerPageState();
}

class _ComposerPageState extends State<ComposerPage> {
  SgSceneEngine? _engine;
  SgVoiceEngine? _voice; // mic capture for the in-composer voice recorder
  String? _loadError;
  final List<_Layer> _layers = [];
  bool _playing = false;
  int _volume = 8;
  int? _selectedId; // currently selected dot on the 3D stage
  double _space = 1.0; // room/reverb amount for 3D-placed sounds
  final _sceneStore = ComposerSceneStore();
  List<ComposerScene> _scenes = [];
  List<_PaletteItem> _palette = _defaultPalette(); // resets to generics on a new page

  static const double _d2r = 3.141592653589793 / 180.0;
  List<_Layer> get _spatialLayers => [for (final l in _layers) if (l.spatial) l];
  _Layer? _byId(int id) { for (final l in _layers) { if (l.id == id) return l; } return null; }

  Timer? _orbitTimer;
  double _pos = 0;        // shared playhead (seconds), polled from the engine
  bool _scrubbing = false;
  double _trackLen = 300; // user-set track length in seconds (default 5 min)

  @override
  void initState() {
    super.initState();
    try { _engine = SgSceneEngine(); } catch (e) { _loadError = '$e'; }
    try { _voice = SgVoiceEngine(); } catch (_) {/* recording just won't be available */}
    // ~20 fps tick that advances any auto-orbiting sounds around the head.
    _orbitTimer = Timer.periodic(const Duration(milliseconds: 50), (_) => _tickOrbit());
    _sceneStore.load().then((s) { if (mounted) setState(() => _scenes = s); });
    Entitlements.instance.addListener(_onEnt);
    LocaleController.instance.addListener(_onEnt);
  }

  void _onEnt() { if (mounted) setState(() {}); }

  void _tickOrbit() {
    bool moved = false;
    for (final l in _layers) {
      if (l.spatial && l.orbit) {
        l.azDeg -= l.orbitSpeed * 360.0 * 0.05; // 0.05 s per tick — negative = clockwise on the stage
        while (l.azDeg > 180) { l.azDeg -= 360; }
        while (l.azDeg < -180) { l.azDeg += 360; }
        _pushPos(l);
        moved = true;
      }
    }
    // Follow the shared playhead while playing (unless the user is scrubbing), and
    // STOP at the end of the track instead of running on past the set length.
    if (_playing && _engine != null && !_scrubbing) {
      _pos = _engine!.positionSec;
      if (_pos >= _sessionLen) {
        _engine!.stop();
        _engine!.seekSec(0);
        AudioBus.instance.release(_busStop);
        _pos = 0;
        _playing = false;
      }
      moved = true;
    }
    if (moved) setState(() {}); // animate the dots on the stage
  }

  // ---- timeline ----
  void _sched(_Layer l) => _engine?.setLayerSchedule(l.id,
      start: l.startSec, fadeIn: l.fadeInSec, stop: l.stopSec, fadeOut: l.fadeOutSec);

  // The track runs for the length the user picked; never shorter than a layer
  // that's scheduled past it.
  double get _sessionLen {
    double m = _trackLen;
    for (final l in _layers) {
      final end = l.stopSec > 0 ? l.stopSec : l.startSec;
      if (end > m) m = end;
    }
    return m < 5 ? 5 : m;
  }

  String _fmtT(double s) {
    if (s < 0) s = 0;
    final mm = s ~/ 60, ss = (s % 60).floor();
    return '$mm:${ss.toString().padLeft(2, '0')}';
  }

  // Move the playhead by a whole second so you can land on an exact time.
  void _nudge(double delta) {
    final v = (_pos + delta).clamp(0, _sessionLen).toDouble();
    setState(() => _pos = v);
    _engine?.seekSec(v);
  }

  bool get _isPresetLen => const [60, 120, 300, 600, 1200, 1800, 3600].contains(_trackLen.round());

  // Type an exact track length (minutes + seconds).
  void _editTrackLength() {
    final total = _trackLen.round();
    final minC = TextEditingController(text: '${total ~/ 60}');
    final secC = TextEditingController(text: '${total % 60}');
    showDialog(context: context, builder: (_) => AlertDialog(
      title: Text(tr('Track length')),
      content: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 72, child: TextField(controller: minC, keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('min'), isDense: true, border: const OutlineInputBorder()))),
        const SizedBox(width: 10),
        SizedBox(width: 72, child: TextField(controller: secC, keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('sec'), isDense: true, border: const OutlineInputBorder()))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () {
          final m = int.tryParse(minC.text.trim()) ?? 0;
          final s = int.tryParse(secC.text.trim()) ?? 0;
          final len = (m * 60 + s).clamp(5, 36000).toDouble();
          Navigator.pop(context);
          setState(() => _trackLen = len);
        }, child: Text(tr('Set'))),
      ],
    ));
  }

  String _trackSummary(_Layer l) {
    final parts = <String>['${(l.level * 100).round()}%'];
    if (l.startSec > 0) parts.add('${tr('start')} ${_fmtT(l.startSec)}');
    if (l.stopSec > 0) parts.add('${tr('stop')} ${_fmtT(l.stopSec)}');
    if (l.kind == 'file' && !l.loop) parts.add('1×');
    return parts.join(' · ');
  }

  Widget _trackSlider(String label, double value, double min, double max,
      ValueChanged<double> onChanged, {bool sec = false, bool pct = false, String? zeroLabel}) {
    final String disp = pct
        ? '${(value * 100).round()}%'
        : (sec
            ? (value <= 0 && zeroLabel != null ? zeroLabel : _fmtT(value))
            : value.toStringAsFixed(1));
    // Time sliders get a full-width bar + ±1s nudge buttons for precise placement.
    if (sec) {
      void bump(double d) => onChanged((value + d).clamp(min, max).toDouble());
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: Colors.white70))),
            Text(disp, style: const TextStyle(fontSize: 12, color: _accent, fontWeight: FontWeight.w600)),
          ]),
          Row(children: [
            IconButton(visualDensity: VisualDensity.compact, iconSize: 22,
                icon: const Icon(Icons.remove_circle_outline), tooltip: '−1s', onPressed: () => bump(-1)),
            Expanded(child: Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged)),
            IconButton(visualDensity: VisualDensity.compact, iconSize: 22,
                icon: const Icon(Icons.add_circle_outline), tooltip: '+1s', onPressed: () => bump(1)),
          ]),
        ]),
      );
    }
    return Row(children: [
      SizedBox(width: 78, child: Text(label, style: const TextStyle(fontSize: 12, color: Colors.white70))),
      Expanded(child: Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged)),
      SizedBox(width: 46, child: Text(disp, textAlign: TextAlign.end, style: const TextStyle(fontSize: 11))),
    ]);
  }

  Widget _trackCard(_Layer l) => Card(
        child: ExpansionTile(
          leading: Icon(l.icon, color: _accent, size: 20),
          title: Text(l.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
          subtitle: Text(_trackSummary(l), style: const TextStyle(fontSize: 11, color: Colors.white54)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          children: [
            _trackSlider(tr('Volume'), l.level, 0, 1,
                (v) { setState(() => l.level = v); _engine?.setLayerLevel(l.id, v); }, pct: true),
            _trackSlider(tr('Start'), l.startSec, 0, _trackLen,
                (v) { setState(() => l.startSec = v); _sched(l); }, sec: true),
            _trackSlider(tr('Fade in'), l.fadeInSec, 0, 30,
                (v) { setState(() => l.fadeInSec = v); _sched(l); }, sec: true),
            _trackSlider(tr('Fade out'), l.fadeOutSec, 0, 30,
                (v) { setState(() => l.fadeOutSec = v); _sched(l); }, sec: true),
            _trackSlider(tr('Stop at'), l.stopSec, 0, _trackLen,
                (v) { setState(() => l.stopSec = v); _sched(l); }, sec: true, zeroLabel: tr('never')),
            if (l.kind == 'file')
              SwitchListTile(
                contentPadding: EdgeInsets.zero, dense: true,
                title: Text(tr('Loop')),
                value: l.loop, activeThumbColor: _accent,
                onChanged: (v) { setState(() => l.loop = v); _engine?.setLayerLoop(l.id, v); }),
            Row(children: [
              if (l.canSpatialize)
                FilterChip(
                  label: const Text('3D'), selected: l.spatial, showCheckmark: false, selectedColor: _accent,
                  onSelected: (on) => _toggleSpatial(l, on)),
              const Spacer(),
              TextButton.icon(onPressed: () => _remove(l),
                  icon: const Icon(Icons.delete_outline, size: 18), label: Text(tr('Remove'))),
            ]),
          ],
        ),
      );

  @override
  void dispose() {
    Entitlements.instance.removeListener(_onEnt);
    LocaleController.instance.removeListener(_onEnt);
    _orbitTimer?.cancel();
    _engine?.dispose();
    _voice?.dispose();
    super.dispose();
  }

  void _add(int id, String label, IconData icon, double level,
      {bool canSpatialize = true, String kind = 'tone', Map<String, dynamic> params = const {}}) {
    if (id <= 0) return;
    setState(() => _layers.add(_Layer(id, label, icon, level,
        canSpatialize: canSpatialize, kind: kind, params: params)));
  }

  void _remove(_Layer l) {
    _engine?.removeLayer(l.id);
    setState(() {
      _layers.removeWhere((x) => x.id == l.id);
      if (_selectedId == l.id) _selectedId = null;
    });
  }

  void _toggleSpatial(_Layer l, bool on) {
    setState(() {
      l.spatial = on;
      if (on) { _selectedId = l.id; } else if (_selectedId == l.id) { _selectedId = null; }
    });
    _engine?.setLayerSpatial(l.id, on);
    if (on) _pushPos(l);
  }

  void _pushPos(_Layer l) {
    const d2r = 3.141592653589793 / 180.0;
    _engine?.setLayerPosition(l.id, l.azDeg * d2r, l.elDeg * d2r, l.dist);
  }

  void _quickPlace(_Layer l, {double? az, double? el}) {
    setState(() {
      if (az != null) l.azDeg = az;
      if (el != null) l.elDeg = el;
    });
    _pushPos(l);
  }

  String _dirLabel(double az, double el) {
    final a = az.abs();
    String h;
    if (a <= 22.5) {
      h = 'Front';
    } else if (a >= 157.5) {
      h = 'Behind';
    } else if (a < 67.5) {
      h = az > 0 ? 'Front-right' : 'Front-left';
    } else if (a <= 112.5) {
      h = az > 0 ? 'Right' : 'Left';
    } else {
      h = az > 0 ? 'Back-right' : 'Back-left';
    }
    if (el > 25) {
      h = '$h, above';
    } else if (el < -25) {
      h = '$h, below';
    }
    return h;
  }

  static String _distLabel(double d) {
    if (d < 0.6) return 'very near';
    if (d < 1.1) return 'near';
    if (d < 1.8) return 'mid';
    if (d < 2.5) return 'far';
    return 'very far';
  }

  // Height (elevation) for the selected dot — the one thing a top-down map can't show.
  Widget _selectedHeightControl() {
    _Layer? sel;
    final id = _selectedId;
    if (id != null) { for (final l in _spatialLayers) { if (l.id == id) { sel = l; break; } } }
    if (sel == null) {
      return Text(tr('Tap a dot to adjust its height (above / below).'),
          style: TextStyle(fontSize: 12, color: Colors.white54));
    }
    final layer = sel;
    final n = _spatialLayers.indexOf(layer) + 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('#$n · ${layer.label}', maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      Text('${_dirLabel(layer.azDeg, layer.elDeg)} · ${_distLabel(layer.dist)}',
          style: const TextStyle(fontSize: 12, color: _accent)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (final q in const [
          ('Front', 0.0, 0.0), ('Behind', 180.0, 0.0), ('Left', -90.0, 0.0), ('Right', 90.0, 0.0),
          ('Above', null, 75.0), ('Ear level', null, 0.0),
        ])
          ActionChip(
            visualDensity: VisualDensity.compact,
            label: Text(tr(q.$1), style: const TextStyle(fontSize: 12)),
            onPressed: () => _quickPlace(layer, az: q.$2, el: q.$3),
          ),
      ]),
      const SizedBox(height: 4),
      Text(tr('HEIGHT (below ↔ above)'), style: const TextStyle(fontSize: 10, letterSpacing: 1.0, color: Colors.white38)),
      Slider(value: layer.elDeg, min: -90, max: 90, divisions: 36, label: '${layer.elDeg.round()}°',
          onChanged: (v) { setState(() => layer.elDeg = v); _pushPos(layer); }),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        secondary: const Icon(Icons.refresh, color: _accent),
        title: Text(tr('Auto-orbit (circle my head)'), style: const TextStyle(fontSize: 13)),
        value: layer.orbit,
        activeThumbColor: _accent,
        onChanged: (v) { setState(() => layer.orbit = v); _engine?.setLayerOrbit(layer.id, v, layer.orbitSpeed); },
      ),
      if (layer.orbit)
        Row(children: [
          Text(tr('SLOW'), style: const TextStyle(fontSize: 9, color: Colors.white38)),
          Expanded(child: Slider(value: layer.orbitSpeed, min: 0.02, max: 0.3,
              onChanged: (v) { setState(() => layer.orbitSpeed = v); _engine?.setLayerOrbit(layer.id, true, v); })),
          Text(tr('FAST'), style: const TextStyle(fontSize: 9, color: Colors.white38)),
        ]),
    ]);
  }

  Future<void> _export() async {
    // Stop playback and the 50ms orbit ticker first: during an offline render
    // the engine self-advances orbit, and the ticker would keep yanking each
    // layer's azimuth back to the (slower) UI value, corrupting the export.
    if (_playing) _togglePlay();
    _orbitTimer?.cancel();
    _orbitTimer = null;
    final e = _engine;
    if (e == null) return;
    await runExportFlow(context,
        defaultName: 'My meditation',
        // Length is already set on the timeline — render exactly that, no length picker.
        fixedSeconds: _sessionLen,
        sheetTitle: tr('Save your track'),
        sheetSubtitle: tr('Renders your track to an MP3 you can keep, share, or sell.'),
        export: (path, secs, br) => e.exportMp3Async(path, secs, bitrateKbps: br));
    if (mounted) setState(() => _playing = false); // export stops playback
  }

  // ---- save / load scenes ----
  Map<String, dynamic> _layerToJson(_Layer l) => {
        'kind': l.kind, 'params': l.params, 'label': l.label, 'level': l.level,
        'spatial': l.spatial, 'az': l.azDeg, 'el': l.elDeg, 'dist': l.dist,
        'orbit': l.orbit, 'orbitSpeed': l.orbitSpeed,
        'startSec': l.startSec, 'fadeInSec': l.fadeInSec, 'fadeOutSec': l.fadeOutSec,
        'stopSec': l.stopSec, 'loop': l.loop,
      };

  Future<void> _saveScene() async {
    final controller = TextEditingController(text: 'My scene ${_scenes.length + 1}');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Save scene')),
        content: TextField(controller: controller, autofocus: true,
            decoration: InputDecoration(hintText: tr('Scene name'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: Text(tr('Save'))),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final scene = ComposerScene(name: name.trim(), space: _space, volume: _volume,
        layers: [for (final l in _layers) _layerToJson(l)]);
    final list = await _sceneStore.save(_scenes, scene);
    if (!mounted) return;
    setState(() => _scenes = list);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('Saved')} "${scene.name}"')));
  }

  void _recreateLayer(Map<String, dynamic> m) {
    final e = _engine;
    if (e == null) return;
    final kind = m['kind'] as String? ?? 'tone';
    final params = Map<String, dynamic>.from(m['params'] as Map? ?? const {});
    final level = (m['level'] as num?)?.toDouble() ?? 0.4;
    int id = 0;
    IconData icon = Icons.music_note;
    bool canSpat = true;
    switch (kind) {
      case 'binaural':
        id = e.addBinaural((params['carrier'] as num).toDouble(), (params['beat'] as num).toDouble(), level);
        icon = Icons.graphic_eq; canSpat = false; break;
      case 'ambience':
        id = e.addSoundscape((params['scape'] as num).toInt(), level); icon = Icons.waves; break;
      case 'file':
        id = e.addFile(params['path'] as String? ?? '', true, level); icon = Icons.audiotrack; break;
      case 'element':
        final k = (params['element'] as num).toInt();
        id = e.addElement(k, level); icon = _elementIcon(k); break;
      default:
        id = e.addTone((params['hz'] as num).toDouble(), level); icon = Icons.music_note;
    }
    if (id <= 0) return; // e.g. a dropped file no longer exists
    final l = _Layer(id, m['label'] as String? ?? kind, icon, level, canSpatialize: canSpat, kind: kind, params: params)
      ..spatial = m['spatial'] as bool? ?? false
      ..azDeg = (m['az'] as num?)?.toDouble() ?? 0
      ..elDeg = (m['el'] as num?)?.toDouble() ?? 0
      ..dist = (m['dist'] as num?)?.toDouble() ?? 1.0
      ..orbit = m['orbit'] as bool? ?? false
      ..orbitSpeed = (m['orbitSpeed'] as num?)?.toDouble() ?? 0.1
      ..startSec = (m['startSec'] as num?)?.toDouble() ?? 0
      ..fadeInSec = (m['fadeInSec'] as num?)?.toDouble() ?? 0
      ..fadeOutSec = (m['fadeOutSec'] as num?)?.toDouble() ?? 0
      ..stopSec = (m['stopSec'] as num?)?.toDouble() ?? 0
      ..loop = m['loop'] as bool? ?? true;
    _layers.add(l);
    e.setLayerSchedule(l.id, start: l.startSec, fadeIn: l.fadeInSec, stop: l.stopSec, fadeOut: l.fadeOutSec);
    if (l.kind == 'file') e.setLayerLoop(l.id, l.loop);
    if (l.spatial) {
      _pushPos(l);
      e.setLayerSpatial(l.id, true);
      if (l.orbit) e.setLayerOrbit(l.id, true, l.orbitSpeed);
    }
  }

  void _loadScene(ComposerScene s) {
    final e = _engine;
    if (e == null) return;
    e.stop();
    e.clear();
    setState(() { _layers.clear(); _selectedId = null; _playing = false; });
    for (final m in s.layers) { _recreateLayer(m); }
    _space = s.space.clamp(0.0, 2.0);
    _volume = s.volume.clamp(0, 11);
    e.reverbAmount = _space;
    e.volumeLevel = _volume;
    if (mounted) setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('Loaded')} "${s.name}"')));
  }

  Future<void> _deleteScene(String name) async {
    final list = await _sceneStore.delete(_scenes, name);
    if (mounted) setState(() => _scenes = list);
  }

  void _openScenesSheet() {
    showModalBottomSheet(context: context, showDragHandle: true, builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(tr('Saved scenes'), style: const TextStyle(fontWeight: FontWeight.bold))),
        if (_scenes.isEmpty)
          Padding(padding: const EdgeInsets.all(16), child: Text(tr('No saved scenes yet.'), style: const TextStyle(color: Colors.white54)))
        else
          for (final s in _scenes)
            ListTile(
              leading: const Icon(Icons.layers_outlined, color: _accent),
              title: Text(s.name),
              subtitle: Text('${s.layers.length} ${tr(s.layers.length == 1 ? 'layer' : 'layers')}'),
              onTap: () { Navigator.pop(context); _loadScene(s); },
              trailing: IconButton(icon: const Icon(Icons.delete_outline),
                  onPressed: () { Navigator.pop(context); _deleteScene(s.name); }),
            ),
      ]),
    ));
  }

  late final VoidCallback _busStop = _stopForBus;
  void _stopForBus() { _engine?.stop(); if (mounted) setState(() => _playing = false); }

  void _togglePlay() {
    final e = _engine;
    if (e == null) return;
    if (_playing) {
      e.stop();
      AudioBus.instance.release(_busStop);
    } else {
      AudioBus.instance.claim(_busStop); // stop any other page that's playing
      e.volumeLevel = _volume;
      e.play();
    }
    setState(() => _playing = e.isPlaying);
  }

  // ---- instrument palette ----
  void _addPaletteItem(_PaletteItem p) {
    final e = _engine;
    if (e == null) return;
    if (p.isElement) {
      final id = e.addElement(p.element, 0.4);
      _add(id, p.name, p.icon, 0.4, kind: 'element', params: {'element': p.element});
    } else {
      final id = e.addFile(p.path, true, 0.6);
      if (id <= 0) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr("Couldn't read that sound."))));
        return;
      }
      _add(id, p.name, Icons.audiotrack, 0.6, kind: 'file', params: {'path': p.path});
    }
  }

  void _openInstrumentsSheet() {
    showModalBottomSheet(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) =>
      StatefulBuilder(builder: (ctx, setSheet) => SafeArea(child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(tr('Instruments'), style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(tr('Tap to add to your track. Remove ones you don’t want, or add your own.'))),
          for (final p in _palette)
            ListTile(
              leading: Icon(p.icon, color: _accent),
              title: Text(tr(p.name)),
              subtitle: p.isElement ? null : Text(tr('your sound'), style: const TextStyle(fontSize: 11, color: Colors.white54)),
              onTap: () { Navigator.pop(context); _addPaletteItem(p); },
              trailing: IconButton(
                icon: const Icon(Icons.close, size: 18),
                tooltip: 'Remove from palette',
                onPressed: () { setSheet(() => _palette.remove(p)); setState(() {}); },
              ),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.add, color: _accent),
            title: Text(tr('Add your own sound…')),
            onTap: () async {
              final f = await openFile(acceptedTypeGroups: const [
                XTypeGroup(label: 'Audio', extensions: ['mp3', 'wav', 'flac', 'm4a', 'ogg', 'aac'])]);
              if (f == null) return;
              setSheet(() => _palette.add(_PaletteItem(name: f.name, icon: Icons.audiotrack, path: f.path)));
              setState(() {});
            },
          ),
        ]),
      ))));
  }

  Future<void> _newMeditation() async {
    if (_layers.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('New meditation?')),
          content: Text(tr('This clears the current layers and resets the instruments. '
              'Save your scene first if you want to keep it.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Start new'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    final e = _engine;
    e?..stop()..clear();
    setState(() {
      _layers.clear();
      _selectedId = null;
      _playing = false;
      _palette = _defaultPalette();
      _space = 1.0;
      _volume = 8;
    });
    e?..reverbAmount = 1.0..volumeLevel = 8;
  }

  // ---- add flows ----
  static String _band(double beat) {
    if (beat < 4) return 'Delta';
    if (beat < 8) return 'Theta';
    if (beat < 13) return 'Alpha';
    if (beat < 30) return 'Beta';
    return 'Gamma';
  }

  void _addBinauralSheet() {
    double carrier = 200, beat = 8;
    const presets = [ // (label, carrier, beat)
      ('Delta · deep', 110.0, 2.0), ('Theta · meditative', 170.0, 6.0),
      ('Schumann · 7.83 Hz', 203.915, 7.83), ('Alpha · relaxed', 200.0, 10.0),
      ('Beta · alert', 240.0, 18.0), ('Gamma · focus', 300.0, 40.0),
    ];
    showModalBottomSheet(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => StatefulBuilder(
      builder: (ctx, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 28 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Add a binaural beat'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 4),
          Text(tr('Two tones a few Hz apart, one per ear. Headphones required.'),
              style: TextStyle(fontSize: 12, color: Colors.white60)),
          const SizedBox(height: 12),
          Text('${tr('Carrier pitch')} · ${carrier.round()} Hz'),
          Slider(value: carrier, min: 80, max: 400, divisions: 32, label: '${carrier.round()} Hz',
              onChanged: (v) => setSheet(() => carrier = v)),
          Text('${tr('Beat rate')} · ${fmtHz(beat)} Hz  (${_band(beat)})'),
          Slider(value: beat, min: 0.5, max: 40, divisions: 79, label: '${fmtHz(beat)} Hz',
              onChanged: (v) => setSheet(() => beat = v)),
          Wrap(spacing: 8, children: [
            for (final p in presets) ActionChip(label: Text(p.$1), onPressed: () => setSheet(() { carrier = p.$2; beat = p.$3; })),
          ]),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () {
              final id = _engine?.addBinaural(carrier, beat, 0.35) ?? 0;
              Navigator.pop(context);
              _add(id, 'Binaural · ${fmtHz(beat)} Hz ${_band(beat)} @ ${carrier.round()} Hz',
                  Icons.graphic_eq, 0.35, canSpatialize: false,
                  kind: 'binaural', params: {'carrier': carrier, 'beat': beat});
            },
            child: Text(tr('Add binaural beat')),
          ),
        ]),
      ),
    ));
  }

  void _addToneSheet() {
    int set = 0, index = 0;
    showModalBottomSheet(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => StatefulBuilder(
      builder: (ctx, setSheet) => SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Add a tone'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: [ButtonSegment(value: 0, label: Text(tr('Solfeggio'))), ButtonSegment(value: 1, label: Text(tr('Chakra')))],
            selected: {set},
            onSelectionChanged: (s) => setSheet(() { set = s.first; index = 0; }),
          ),
          const SizedBox(height: 8),
          DropdownButton<int>(
            value: index, isExpanded: true,
            items: set == 0
                ? [for (var i = 0; i < kSolfeggioTones.length; i++)
                    DropdownMenuItem(value: i, child: Text('${kSolfeggioTones[i].hz} Hz · ${tr(kSolfeggioTones[i].label)}'))]
                : [for (var i = 0; i < kChakraTones.length; i++)
                    DropdownMenuItem(value: i, child: Text('${kChakraTones[i].hz} Hz · ${tr(kChakraTones[i].chakra)}'))],
            onChanged: (i) => setSheet(() => index = i ?? 0),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () {
              final hz = set == 0 ? kSolfeggioTones[index].hz : kChakraTones[index].hz;
              final label = set == 0
                  ? '${kSolfeggioTones[index].hz} Hz · ${kSolfeggioTones[index].label}'
                  : '${kChakraTones[index].chakra} · ${kChakraTones[index].hz} Hz';
              final id = _engine?.addTone(hz.toDouble(), 0.4) ?? 0;
              Navigator.pop(context);
              _add(id, label, Icons.music_note, 0.4, kind: 'tone', params: {'hz': hz.toDouble()});
            },
            child: Text(tr('Add tone')),
          ),
        ]),
      )),
    ));
  }

  void _addAmbienceSheet() {
    showModalBottomSheet(context: context, showDragHandle: true, builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(tr('Add ambience'))),
        for (final e in const [
          (0, 'Rain', Icons.grain),
          (1, 'Ocean', Icons.waves),
          (3, 'Raging river', Icons.water),
          (4, 'Waterfall', Icons.water_drop),
          (2, 'Warm drone', Icons.nightlight_round),
        ])
          ListTile(
            leading: Icon(e.$3),
            title: Text(tr(e.$2)),
            onTap: () { final id = _engine?.addSoundscape(e.$1, 0.4) ?? 0; Navigator.pop(context); _add(id, e.$2, e.$3, 0.4, kind: 'ambience', params: {'scape': e.$1}); },
          ),
      ]),
    ));
  }

  Future<void> _addFile() async {
    final f = await openFile(acceptedTypeGroups: const [XTypeGroup(label: 'Audio', extensions: ['mp3', 'wav', 'flac'])]);
    if (f == null) return;
    final id = _engine?.addFile(f.path, true, 0.6) ?? 0;
    if (id <= 0) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't read that file.")));
      return;
    }
    _add(id, f.name, Icons.audiotrack, 0.6, kind: 'file', params: {'path': f.path});
  }

  Future<bool> _ensureMic() async {
    if (Platform.isAndroid || Platform.isIOS) {
      return (await Permission.microphone.request()).isGranted;
    }
    return true; // desktop relies on the OS mic setting
  }

  // Record your voice right inside the composer; on stop it's added as a normal
  // layer (with the same timing / fade / volume / loop / 3D dropdown as the rest).
  void _recordVoiceSheet() {
    final v = _voice;
    if (v == null) return;
    bool rec = false;
    bool hasTake = false;
    double secs = 0;
    Timer? recT;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(builder: (sheetCtx, setSheet) {
        final messenger = ScaffoldMessenger.of(sheetCtx);
        Future<void> toggle() async {
          if (rec) {
            v.stopRecord();
            recT?.cancel();
            setSheet(() { rec = false; secs = v.recordedSeconds; hasTake = v.takeFrames > 0; });
            return;
          }
          AudioBus.instance.stopActive(); // silence playback before recording
          if (!await _ensureMic()) {
            messenger.showSnackBar(SnackBar(content: Text(tr('Microphone permission is needed to record.'))));
            return;
          }
          if (!v.startRecord()) {
            messenger.showSnackBar(SnackBar(content: Text(tr('Could not open the microphone.'))));
            return;
          }
          setSheet(() { rec = true; hasTake = false; secs = 0; });
          recT = Timer.periodic(const Duration(milliseconds: 200), (_) => setSheet(() => secs = v.recordedSeconds));
        }
        Future<void> addLayer() async {
          final nav = Navigator.of(sheetCtx);
          final samples = v.copyTake();
          if (samples.isEmpty) return;
          final path = await saveVoiceWav(samples, 48000);
          final id = _engine?.addFile(path, true, 0.85) ?? 0;
          if (id <= 0) {
            messenger.showSnackBar(SnackBar(content: Text(tr("Couldn't read that file."))));
            return;
          }
          nav.pop();
          _add(id, tr('Voice'), Icons.mic_none, 0.85, kind: 'file', params: {'path': path});
        }
        return SafeArea(top: false, child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(contentPadding: EdgeInsets.zero,
                title: Text(tr('Record voice'), style: const TextStyle(fontWeight: FontWeight.bold))),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: toggle,
              icon: Icon(rec ? Icons.stop : Icons.mic),
              label: Text(rec ? '${tr('Recording…')}  ${secs.toStringAsFixed(1)}s' : tr('Tap to record')),
              style: FilledButton.styleFrom(
                backgroundColor: rec ? Colors.redAccent.shade200 : _accent,
                foregroundColor: const Color(0xFF0B0D18),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            )),
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: (hasTake && !rec) ? addLayer : null,
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('Add to track')),
            )),
          ]),
        ));
      }),
    ).whenComplete(() {
      // Safety: if the sheet is dismissed mid-record, stop the mic + timer.
      recT?.cancel();
      if (rec) { v.stopRecord(); }
    });
  }

  // Spec #30: outlined palette button (18dp icon, 13sp tonal label).
  Widget _paletteBtn(IconData icon, String label, VoidCallback onTap) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: kWhite16),
          foregroundColor: kTonalLabel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  // Spec #31: 40dp scene toolbar text button.
  Widget _sceneBtn(IconData icon, String label, VoidCallback? onTap) => SizedBox(
        height: 40,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: kTonalLabel,
            disabledForegroundColor: Colors.white38,
            textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          onPressed: onTap,
          icon: Icon(icon, size: 18),
          label: Text(label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!isFull) {
      return const LockedModule(
        icon: Icons.layers_outlined,
        title: 'Meditation Composer',
        blurb: 'Place sounds in 3D space, layer voice, music, tones and your own '
            'audio on a timeline, and export — build guided meditations or '
            'sound-designed audiobooks. Part of the full unlock.',
      );
    }
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
          child: Text('Native audio core failed to load:\n\n$_loadError', textAlign: TextAlign.center)));
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(tr('Layer instruments, tones, ambience, and your own audio into a meditation track.'),
            style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 12),
        // Spec #30: source palette grouped into an ADD A LAYER card.
        Card(child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MicroLabel(tr('Add a layer'), top: 0),
            SizedBox(
              width: double.infinity, height: 48,
              child: FilledButton.icon(
                onPressed: _openInstrumentsSheet,
                icon: const Icon(Icons.piano, size: 20),
                label: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Instruments')),
                  const Icon(Icons.arrow_drop_down, size: 20),
                ]),
                style: FilledButton.styleFrom(
                    backgroundColor: _accent, foregroundColor: const Color(0xFF0B0D18),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
            const SizedBox(height: 8),
            SelectGrid(columns: 2, cellHeight: 42, children: [
              _paletteBtn(Icons.music_note, tr('Tone'), _addToneSheet),
              _paletteBtn(Icons.graphic_eq, tr('Binaural'), _addBinauralSheet),
              _paletteBtn(Icons.waves, tr('Ambience'), _addAmbienceSheet),
              _paletteBtn(Icons.audio_file, tr('Audio file'), _addFile),
            ]),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, height: 42,
                child: _paletteBtn(Icons.mic, tr('Voice'), _recordVoiceSheet)),
          ]),
        )),
        // Spec #31: right-aligned scene toolbar.
        Row(children: [
          MicroLabel(tr('Scene'), top: 12),
          const Spacer(),
          _sceneBtn(Icons.note_add, tr('New'), _newMeditation),
          _sceneBtn(Icons.save, tr('Save'), _layers.isEmpty ? null : _saveScene),
          _sceneBtn(Icons.folder_open,
              _scenes.isEmpty ? tr('Load') : '${tr('Load')} (${_scenes.length})', _openScenesSheet),
        ]),

        // Spec #32: track length as a uniform 4-col grid.
        MicroLabel(tr('Track length'), top: 12),
        SelectGrid(columns: 4, cellHeight: 38, children: [
          for (final m in const [1, 2, 5, 10, 20, 30, 60])
            SelectCell(
              label: '$m ${tr('min')}',
              selected: _trackLen.round() == m * 60,
              onTap: () => setState(() => _trackLen = (m * 60).toDouble()),
            ),
          SelectCell(
            label: _isPresetLen ? tr('Custom') : _fmtT(_trackLen),
            icon: Icons.schedule,
            selected: !_isPresetLen,
            onTap: _editTrackLength,
          ),
        ]),
        const SizedBox(height: 12),

        if (_layers.isEmpty)
          // Spec #33 + copy C2: drop-zone-style empty state.
          CustomPaint(
            painter: const DashedRectPainter(radius: 16),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(22),
              child: Column(children: [
                const Icon(Icons.layers, size: 32, color: Colors.white38),
                const SizedBox(height: 8),
                Text(tr('No layers yet. Add tones, ambience, or audio above, then press Play track.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, color: Colors.white54)),
              ]),
            ),
          )
        else ...[
          // 3D stage — visible as soon as there's a placeable (non-binaural) layer.
          if (_layers.any((l) => l.canSpatialize)) ...[
            Text(tr('3D STAGE — drag each sound around your head (headphones)'),
                style: TextStyle(fontSize: 11, letterSpacing: 1.0, color: Colors.white54, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            SpatialStage(
              sources: [for (final l in _spatialLayers) SpatialSource(l.id, l.label, l.azDeg * _d2r, l.dist)],
              selectedId: _selectedId,
              onSelect: (id) => setState(() => _selectedId = id),
              onMove: (id, az, dist) {
                final l = _byId(id);
                if (l == null) return;
                setState(() { l.azDeg = az / _d2r; l.dist = dist; });
                _pushPos(l);
              },
            ),
            const SizedBox(height: 8),
            if (_spatialLayers.isEmpty)
              Text(tr('Tap the “3D” button on a layer below to place it around your head.'),
                  style: TextStyle(fontSize: 12, color: Colors.white54))
            else
              _selectedHeightControl(),
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.blur_on, size: 16, color: Colors.white38),
              const SizedBox(width: 6),
              Text(tr('SPACE'), style: const TextStyle(fontSize: 10, letterSpacing: 1.2, color: Colors.white38)),
              Expanded(child: Slider(
                value: _space, min: 0, max: 2,
                label: _space < 0.05 ? 'dry' : '${(_space * 100).round()}%',
                onChanged: (v) { setState(() => _space = v); _engine?.reverbAmount = v; },
              )),
              Text(_space < 0.05 ? 'dry' : (_space > 1.4 ? 'roomy' : 'room'),
                  style: const TextStyle(fontSize: 11, color: _accent)),
            ]),
            const Divider(height: 24),
          ],
          // tracks (multi-track timeline — tap a track to set volume/start/fades/loop)
          for (final l in _layers) _trackCard(l),
        ],

        const SizedBox(height: 8),
        if (_layers.isNotEmpty) ...[
          // Big time clock + fine ±1s nudge so you can land on an exact second.
          Row(children: [
            Text('${_fmtT(_pos)} / ${_fmtT(_sessionLen)}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: _accent)),
            const Spacer(),
            IconButton(icon: const Icon(Icons.remove), tooltip: '−1s', onPressed: () => _nudge(-1)),
            IconButton(icon: const Icon(Icons.add), tooltip: '+1s', onPressed: () => _nudge(1)),
          ]),
          // Tick ruler with time gridlines + the playhead marker.
          _TimelineRuler(pos: _pos, length: _sessionLen),
          // Drag to scrub anywhere on the timeline.
          Slider(
            value: _pos.clamp(0, _sessionLen).toDouble(),
            max: _sessionLen <= 0 ? 1 : _sessionLen,
            onChangeStart: (_) => _scrubbing = true,
            onChanged: (v) => setState(() => _pos = v),
            onChangeEnd: (v) { _engine?.seekSec(v); _scrubbing = false; },
          ),
        ],
        PrimaryButton(
          label: _playing ? tr('Stop') : tr('Play track'),
          icon: _playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
          background: _playing ? const Color(0xFFE5484D) : _accent,
          foreground: _playing ? Colors.white : const Color(0xFF0B0D18),
          onPressed: _layers.isEmpty ? null : _togglePlay,
        ),
        if (_layers.isEmpty) ...[
          const SizedBox(height: 6),
          Center(child: Text(tr('Add a layer to enable playback.'),
              style: const TextStyle(fontSize: 11, color: Colors.white38))),
        ],
        const SizedBox(height: 8),
        VolumeBar(value: _volume, onChanged: (v) { setState(() => _volume = v); _engine?.volumeLevel = v; }),

        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _layers.isEmpty ? null : _export,
          icon: const Icon(Icons.download, size: 18),
          label: Text(tr('Save track to phone (MP3)')),
        ),

        const SizedBox(height: 12),
        const BrandFooter(),
      ],
    );
  }
}


/// A timeline ruler: time gridlines with m:ss labels and the playhead marker,
/// so you can see exactly where you are and where to drop a sound.
class _TimelineRuler extends StatelessWidget {
  const _TimelineRuler({required this.pos, required this.length});
  final double pos, length;
  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 46, width: double.infinity, child: CustomPaint(painter: _RulerPainter(pos, length)));
}

class _RulerPainter extends CustomPainter {
  _RulerPainter(this.pos, this.length);
  final double pos, length;

  static double _niceInterval(double L) {
    final raw = L / 6.0;
    for (final n in const [5, 10, 15, 30, 60, 120, 300, 600, 900]) {
      if (n >= raw) return n.toDouble();
    }
    return 1800;
  }

  String _fmt(double s) {
    final mm = s ~/ 60, ss = (s % 60).floor();
    return '$mm:${ss.toString().padLeft(2, '0')}';
  }

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, base = s.height - 16.0;
    final L = length <= 0 ? 1.0 : length;
    c.drawLine(Offset(0, base), Offset(w, base), Paint()..color = Colors.white24..strokeWidth = 1);

    final interval = _niceInterval(L);
    final minor = interval / 5.0;
    final faint = Paint()..color = Colors.white12..strokeWidth = 1;
    for (double t = 0; t <= L + 0.01; t += minor) {
      final x = (t / L) * w;
      c.drawLine(Offset(x, base - 5), Offset(x, base), faint);
    }
    final major = Paint()..color = Colors.white38..strokeWidth = 1;
    for (double t = 0; t <= L + 0.01; t += interval) {
      final x = (t / L) * w;
      c.drawLine(Offset(x, base - 11), Offset(x, base), major);
      final tp = TextPainter(
        text: TextSpan(text: _fmt(t), style: const TextStyle(fontSize: 9, color: Colors.white54)),
        textDirection: TextDirection.ltr,
      )..layout();
      final lx = (x - tp.width / 2).clamp(0.0, w - tp.width);
      tp.paint(c, Offset(lx, base + 2));
    }

    final px = (pos.clamp(0, L) / L) * w;
    final ph = Paint()..color = const Color(0xFF9D7BFF)..strokeWidth = 2;
    c.drawLine(Offset(px, 0), Offset(px, base), ph);
    c.drawCircle(Offset(px, 5), 5, ph);
  }

  @override
  bool shouldRepaint(covariant _RulerPainter old) => old.pos != pos || old.length != length;
}
