// Shared tap-and-play tone player, reused by the Solfeggio and Chakra modules.
// Built on SgSceneEngine (a multi-layer mixer in one device) so the paid tier
// can LAYER several tones at once; the free tier is capped at one tone. A tone
// is a pure sine; the binaural "overlay" makes each tone a two-ear pair.
import 'dart:async';
import 'package:flutter/material.dart';
import '../../audio/sg_scene_ffi.dart';
import '../../audio/audio_bus.dart';
import '../../entitlements.dart';
import '../../upgrade.dart';
import '../../l10n/l10n.dart';
import '../../widgets/volume_bar.dart';

const toneAccent = Color(0xFF9D7BFF);

class TonePlayer extends ChangeNotifier {
  TonePlayer() {
    try {
      _engine = SgSceneEngine()..volumeLevel = volumeForEngine(volume);
      _pushSpace();
    } catch (err) {
      loadError = '$err';
    }
  }

  SgSceneEngine? _engine;
  String? loadError;

  // hz -> scene layer id for each currently-sounding tone.
  final Map<int, int> _active = {};
  int volume = 7;
  bool overlay = false;
  bool space = true;        // "Space" room reverb — on by default (a gentle room)
  double spaceAmount = 0.5; // 0..1 -> engine reverbAmount 0..2
  int timerMin = 0; // 0 = off
  Timer? _timer;

  // Entitlement is re-checked at PUSH time too, so a trial expiring mid-session
  // (with Space left on) can't keep feeding reverb to a now-free user.
  void _pushSpace() => _engine?.reverbAmount =
      (space && Entitlements.instance.isFull) ? spaceAmount * 2.0 : 0.0;
  // Space (room reverb) is a PAID feature everywhere in the app — the free tier
  // can't enable it here any more than on the Tuner or in My Music.
  void setSpace(bool v) {
    if (v && !Entitlements.instance.isFull) return;
    space = v; _pushSpace(); notifyListeners();
  }
  void setSpaceAmount(double v) {
    if (!Entitlements.instance.isFull) return;
    spaceAmount = v; if (space) _pushSpace(); notifyListeners();
  }

  static const int overlayBeatHz = 6;
  static const double _toneLevel = 0.5;

  // Stable callback so the audio bus can stop this player when another page plays.
  late final VoidCallback _busStop = stopAll;

  /// Tones currently playing.
  Set<int> get playing => _active.keys.toSet();
  bool isPlaying(int hz) => _active.containsKey(hz);
  bool get anyPlaying => _active.isNotEmpty;

  int _addLayer(int hz) {
    final e = _engine!;
    return overlay
        ? e.addBinaural(hz.toDouble(), overlayBeatHz.toDouble(), _toneLevel)
        : e.addTone(hz.toDouble(), _toneLevel);
  }

  /// Tap a tone. Free tier: plays just this one (replacing any other). Paid
  /// tier: toggles this tone on/off independently so tones can be layered.
  void toggle(int hz) {
    final e = _engine;
    if (e == null) return;

    // Already on -> turn it off.
    if (_active.containsKey(hz)) {
      e.removeLayer(_active.remove(hz)!);
      if (_active.isEmpty) {
        e.stop();
        _timer?.cancel();
        AudioBus.instance.release(_busStop);
      }
      notifyListeners();
      return;
    }

    // Turning a tone on.
    AudioBus.instance.claim(_busStop); // stop any other page that's playing
    if (!Entitlements.instance.isFull) {
      // Free tier: only one tone at a time.
      for (final id in _active.values) { e.removeLayer(id); }
      _active.clear();
    }
    _active[hz] = _addLayer(hz);
    if (!e.isPlaying) e.play();
    _restartTimer();
    notifyListeners();
  }

  /// Stop every tone (used by the timer and the audio bus).
  void stopAll() {
    final e = _engine;
    if (e != null) {
      for (final id in _active.values) { e.removeLayer(id); }
      e.stop();
    }
    _active.clear();
    _timer?.cancel();
    AudioBus.instance.release(_busStop);
    notifyListeners();
  }

  void setVolume(int v) { volume = v; _engine?.volumeLevel = volumeForEngine(v); notifyListeners(); }

  void setOverlay(bool v) {
    overlay = v;
    final e = _engine;
    if (e != null && _active.isNotEmpty) {
      // Rebuild the active tones with the new layer type.
      final hzs = _active.keys.toList();
      for (final id in _active.values) { e.removeLayer(id); }
      _active.clear();
      for (final hz in hzs) { _active[hz] = _addLayer(hz); }
    }
    notifyListeners();
  }

  void setTimer(int m) { timerMin = m; _restartTimer(); notifyListeners(); }

  void _restartTimer() {
    _timer?.cancel();
    if (timerMin > 0 && _active.isNotEmpty) _timer = Timer(Duration(minutes: timerMin), stopAll);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _engine?.dispose();
    super.dispose();
  }
}

/// Shared controls block (volume / overlay / auto-stop timer).
class ToneControls extends StatelessWidget {
  const ToneControls(this.c, {super.key});
  final TonePlayer c;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        VolumeBar(value: c.volume, onChanged: c.setVolume),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Binaural overlay (headphones)')),
          subtitle: Text(tr('Two tones a few Hz apart around the selected pitch.')),
          value: c.overlay,
          activeThumbColor: toneAccent,
          onChanged: c.setOverlay,
        ),
        // Space is paid app-wide: same lock treatment as the Tuner / My Music.
        Gated(
          locked: !Entitlements.instance.isFull,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Space · room & width')),
              subtitle: Text(tr('Opens the sound up with a sense of room.')),
              value: c.space,
              activeThumbColor: toneAccent,
              onChanged: c.setSpace,
            ),
            if (c.space)
              Slider(value: c.spaceAmount, min: 0, max: 1, onChanged: c.setSpaceAmount),
          ]),
        ),
        const SizedBox(height: 8),
        _ctlLabel(tr('Auto-stop timer')),
        Wrap(
          spacing: 8,
          children: [
            for (final m in const [0, 10, 20, 30, 60])
              ChoiceChip(
                label: Text(m == 0 ? tr('Off') : '${m}m'),
                selected: c.timerMin == m,
                onSelected: (_) => c.setTimer(m),
              ),
          ],
        ),
      ],
    );
  }
}

Widget _ctlLabel(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 4, top: 4),
      child: Text(text.toUpperCase(),
          style: const TextStyle(fontSize: 11, letterSpacing: 1.5, color: Colors.white54, fontWeight: FontWeight.w600)),
    );
