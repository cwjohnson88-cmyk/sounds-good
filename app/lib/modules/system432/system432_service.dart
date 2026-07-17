import 'dart:io';

/// Windows-only "System 432" plumbing.
///
/// The heavy lifting is done by Equalizer APO (free, open-source), which sits
/// in Windows' audio driver chain and processes EVERY app's audio. We ship
/// `sg432_vst.dll` (our Signalsmith-based 432/440 retuner, see
/// native/system432/) next to the app exe; enabling System 432 copies it into
/// Equalizer APO's config folder and adds one line to config.txt — which
/// Equalizer APO hot-reloads, so the switch takes effect instantly.
class System432Service {
  System432Service._();
  static final instance = System432Service._();

  static const _marker = 'sg432_vst.dll';
  static const downloadUrl =
      'https://sourceforge.net/projects/equalizerapo/files/latest/download';

  String? _configDirCache;

  /// Equalizer APO's config directory (from its registry key), or null when
  /// not installed. Cached after the first successful lookup.
  Future<String?> configDir() async {
    if (!Platform.isWindows) return null;
    if (_configDirCache != null) return _configDirCache;
    // The installer records its config path under HKLM\SOFTWARE\EqualizerAPO.
    try {
      final r = await Process.run(
          'reg', ['query', r'HKLM\SOFTWARE\EqualizerAPO', '/v', 'ConfigPath']);
      if (r.exitCode == 0) {
        final m = RegExp(r'ConfigPath\s+REG_SZ\s+(.+)').firstMatch(r.stdout as String);
        final dir = m?.group(1)?.trim();
        if (dir != null && await File('$dir\\config.txt').exists()) {
          return _configDirCache = dir;
        }
      }
    } catch (_) {}
    // Fallback: default install location.
    const def = r'C:\Program Files\EqualizerAPO\config';
    if (await File('$def\\config.txt').exists()) return _configDirCache = def;
    return null;
  }

  Future<bool> get installed async => await configDir() != null;

  Future<bool> get enabled async {
    final dir = await configDir();
    if (dir == null) return false;
    try {
      final cfg = await File('$dir\\config.txt').readAsString();
      // Active only if the line exists and isn't commented out.
      return cfg.split('\n').any((l) {
        final t = l.trim();
        return t.contains(_marker) && !t.startsWith('#');
      });
    } catch (_) {
      return false;
    }
  }

  /// The dll we ship next to the app executable.
  File get _bundledDll {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    return File('$exeDir\\sg432_vst.dll');
  }

  /// Turns System 432 ON. Returns null on success, else a short error tag the
  /// UI translates ('no-eapo' | 'no-dll' | 'write-failed').
  Future<String?> enable() async {
    final dir = await configDir();
    if (dir == null) return 'no-eapo';
    if (!await _bundledDll.exists()) return 'no-dll';
    try {
      // Keep our dll INSIDE the Equalizer APO config dir so the config line
      // stays valid even if the app is moved/reinstalled.
      final destDir = Directory('$dir\\sg432');
      if (!await destDir.exists()) await destDir.create(recursive: true);
      final dest = File('${destDir.path}\\sg432_vst.dll');
      // Copy can fail while the audio service holds the dll — that's fine if
      // it already exists (an older copy keeps working; same fixed DSP).
      try { await _bundledDll.copy(dest.path); } catch (_) {
        if (!await dest.exists()) rethrow;
      }
      final cfgFile = File('$dir\\config.txt');
      final lines = (await cfgFile.readAsString()).split('\n');
      final kept = [for (final l in lines) if (!l.contains(_marker)) l];
      while (kept.isNotEmpty && kept.last.trim().isEmpty) { kept.removeLast(); }
      kept.add('VSTPlugin: Library "${dest.path}"');
      kept.add('');
      await cfgFile.writeAsString(kept.join('\n'));
      return null;
    } catch (_) {
      return 'write-failed';
    }
  }

  /// Turns System 432 OFF (removes our line; Equalizer APO reloads instantly).
  Future<String?> disable() async {
    final dir = await configDir();
    if (dir == null) return 'no-eapo';
    try {
      final cfgFile = File('$dir\\config.txt');
      final lines = (await cfgFile.readAsString()).split('\n');
      final kept = [for (final l in lines) if (!l.contains(_marker)) l];
      await cfgFile.writeAsString(kept.join('\n'));
      return null;
    } catch (_) {
      return 'write-failed';
    }
  }

  /// Forget the cached config dir (used by the "Check again" button).
  void refresh() => _configDirCache = null;

  /// Writes the live-settings file the plugin watches (sg432_settings.txt next
  /// to the dll copy). The plugin hot-reloads it within ~0.5 s — EQ and room
  /// changes apply to the whole computer with no audio interruption.
  Future<String?> writeSettings(List<double> eqDb, double space) async {
    final dir = await configDir();
    if (dir == null) return 'no-eapo';
    try {
      final d = Directory('$dir\\sg432');
      if (!await d.exists()) await d.create(recursive: true);
      final buf = StringBuffer();
      for (var i = 0; i < 6; i++) {
        buf.writeln('eq$i=${(i < eqDb.length ? eqDb[i] : 0.0).toStringAsFixed(2)}');
      }
      buf.writeln('space=${space.toStringAsFixed(3)}');
      await File('${d.path}\\sg432_settings.txt').writeAsString(buf.toString());
      return null;
    } catch (_) {
      return 'write-failed';
    }
  }
}
