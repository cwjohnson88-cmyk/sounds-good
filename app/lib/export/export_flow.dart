// Shared "save your mix to phone" flow, used by the Composer, Voice, and Sleep
// sections. Asks for a name, length, and quality, picks a save location, then
// renders the mix to an MP3 via the engine's exportMp3() and reports the result.
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../l10n/l10n.dart';

const _accent = Color(0xFF9D7BFF);
const _saf = MethodChannel('sounds_good/saf'); // Android "save to…" picker

/// [export] does the native render: (path, seconds, bitrateKbps) -> success.
/// It runs synchronously (offline render is far faster than realtime).
Future<void> runExportFlow(
  BuildContext context, {
  required String defaultName,
  required Future<bool> Function(String path, double seconds, int bitrateKbps) export,
  double? fixedSeconds, // when set, skip the length picker and render this duration
  String? sheetTitle,
  String? sheetSubtitle,
}) async {
  final opts = await showModalBottomSheet<_ExportOpts>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _ExportOptionsSheet(
      defaultName: defaultName,
      fixedSeconds: fixedSeconds,
      title: sheetTitle,
      subtitle: sheetSubtitle,
    ),
  );
  if (opts == null) return;
  if (!context.mounted) return;

  final renderSeconds = fixedSeconds ?? (opts.minutes * 60.0);
  final fileName = '${_safeName(opts.name)}.mp3';

  // ---- Android: let the user pick the exact save location (internal storage,
  // SD card, Downloads, Drive, …) via the system "Save to…" dialog (SAF). ----
  if (Platform.isAndroid) {
    String? uri;
    try {
      uri = await _saf.invokeMethod<String>('pickSaveUri', {'name': fileName});
    } catch (_) {
      uri = null;
    }
    if (uri == null || !context.mounted) return; // cancelled / unavailable
    // Render to a temp file, then copy it into the chosen location.
    final tmp = '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}$fileName';
    if (!context.mounted) return;
    showDialog(context: context, barrierDismissible: false, builder: (_) => const _RenderingDialog());
    await Future<void>.delayed(const Duration(milliseconds: 60));
    bool ok = false;
    try { ok = await export(tmp, renderSeconds, opts.bitrate); } catch (_) { ok = false; }
    String? savedAs;
    if (ok) {
      try {
        savedAs = await _saf.invokeMethod<String>('writeUri', {'src': tmp, 'uri': uri});
        ok = savedAs != null;
      } catch (_) { ok = false; }
    }
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop(); // close progress
    if (!context.mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't save the file.")));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => _SavedDialog(path: tmp, name: opts.name, savedAs: savedAs),
    );
    return;
  }

  // Choose where to save (iOS = app documents + share; desktop = save dialog).
  String? path;
  if (Platform.isIOS) {
    // iOS: save into the app's documents folder, then the share sheet is how the
    // user files it (e.g. into the Files app). No SAF on iOS.
    final dir = await getApplicationDocumentsDirectory();
    path = '${dir.path}${Platform.pathSeparator}$fileName';
  } else {
    final loc = await getSaveLocation(
      suggestedName: fileName,
      acceptedTypeGroups: const [XTypeGroup(label: 'MP3 audio', extensions: ['mp3'])],
    );
    path = loc?.path;
  }
  if (path == null) return; // cancelled
  if (!path.toLowerCase().endsWith('.mp3')) path = '$path.mp3';

  if (!context.mounted) return;
  // Show a progress dialog, let it paint, then run the (blocking) render.
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _RenderingDialog(),
  );
  await Future<void>.delayed(const Duration(milliseconds: 60));
  bool ok = false;
  try {
    ok = await export(path, renderSeconds, opts.bitrate);
  } catch (_) {
    ok = false;
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop(); // close progress

  if (!context.mounted) return;
  if (!ok) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Couldn't save the file.")));
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _SavedDialog(path: path!, name: opts.name),
  );
}

Future<void> shareAudioFile(String path, String name) async {
  try {
    await SharePlus.instance.share(ShareParams(
      files: [XFile(path, mimeType: 'audio/mpeg')],
      subject: name,
      text: name,
    ));
  } catch (_) {/* some desktops don't support file share — handled by the UI hint */}
}

String _safeName(String s) {
  final t = s.trim().isEmpty ? 'My track' : s.trim();
  return t.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
}

void _revealInFolder(String path) {
  try {
    if (Platform.isWindows) {
      Process.run('explorer.exe', ['/select,', path]);
    } else if (Platform.isMacOS) {
      Process.run('open', ['-R', path]);
    } else {
      Process.run('xdg-open', [File(path).parent.path]);
    }
  } catch (_) {/* best effort */}
}

class _ExportOpts {
  _ExportOpts(this.name, this.minutes, this.bitrate);
  final String name;
  final double minutes;
  final int bitrate;
}

class _ExportOptionsSheet extends StatefulWidget {
  const _ExportOptionsSheet({required this.defaultName, this.fixedSeconds, this.title, this.subtitle});
  final String defaultName;
  final double? fixedSeconds; // when set, the length is fixed (no length picker)
  final String? title;
  final String? subtitle;
  @override
  State<_ExportOptionsSheet> createState() => _ExportOptionsSheetState();
}

class _ExportOptionsSheetState extends State<_ExportOptionsSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.defaultName);
  double _minutes = 5;
  int _bitrate = 192;

  @override
  void dispose() { _name.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    // SafeArea clears the system nav bar; SingleChildScrollView keeps the whole
    // sheet (incl. the save button) reachable instead of running off the screen.
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.title ?? tr('Save your track'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        const SizedBox(height: 4),
        Text(widget.subtitle ?? tr('Renders your current track to an MP3 you can keep, share, or sell.'),
            style: const TextStyle(fontSize: 12, color: Colors.white60)),
        const SizedBox(height: 14),
        TextField(
          controller: _name,
          decoration: InputDecoration(labelText: tr('Name'), isDense: true, border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        // Length picker — only when the caller hasn't already fixed the length
        // (the Composer sets the length on its timeline before recording).
        if (widget.fixedSeconds == null) ...[
          Text('${tr('Length')} · ${_fmtMinutes(_minutes)}'),
          Slider(value: _minutes, min: 1, max: 60, divisions: 59, label: _fmtMinutes(_minutes),
              activeColor: _accent, onChanged: (v) => setState(() => _minutes = v)),
          Wrap(spacing: 8, children: [
            for (final m in const [1.0, 5.0, 10.0, 20.0, 30.0, 60.0])
              ChoiceChip(label: Text(_fmtMinutes(m)), selected: _minutes == m,
                  onSelected: (_) => setState(() => _minutes = m)),
          ]),
          const SizedBox(height: 16),
        ],
        Text(tr('Quality')),
        const SizedBox(height: 6),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 128, label: Text('128')),
            ButtonSegment(value: 192, label: Text('192')),
            ButtonSegment(value: 320, label: Text('320')),
          ],
          selected: {_bitrate},
          onSelectionChanged: (s) => setState(() => _bitrate = s.first),
        ),
        const SizedBox(height: 6),
        Text(tr('kbps — higher = better quality, larger file.'),
            style: const TextStyle(fontSize: 11, color: Colors.white38)),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _accent, foregroundColor: const Color(0xFF0B0D18)),
            icon: const Icon(Icons.download),
            label: Text(tr('Choose location & save')),
            onPressed: () => Navigator.pop(context, _ExportOpts(_name.text, _minutes, _bitrate)),
          ),
        ),
      ]),
      ),
    );
  }
}

String _fmtMinutes(double m) {
  final mm = m.round();
  return '$mm ${tr('min')}';
}

class _SavedDialog extends StatelessWidget {
  const _SavedDialog({required this.path, required this.name, this.savedAs});
  final String path;
  final String name;
  final String? savedAs; // SAF display name (Android): the file the user chose

  @override
  Widget build(BuildContext context) {
    final isDesktop = !(Platform.isAndroid || Platform.isIOS);
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.check_circle, color: _accent), const SizedBox(width: 10), Text(tr('Saved')),
      ]),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('"$name" ${tr('was rendered to an MP3.')}', style: const TextStyle(fontSize: 14)),
        const SizedBox(height: 8),
        if (savedAs != null && savedAs!.isNotEmpty) ...[
          Text(tr('Saved to the location you chose, as:'), style: const TextStyle(fontSize: 12, color: Colors.white60)),
          const SizedBox(height: 2),
          SelectableText(savedAs!, style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600)),
        ] else
          SelectableText(path, style: const TextStyle(fontSize: 11, color: Colors.white54)),
      ]),
      actions: [
        if (isDesktop)
          TextButton.icon(
            icon: const Icon(Icons.folder_open, size: 18),
            label: Text(tr('Show')),
            onPressed: () { Navigator.pop(context); _revealInFolder(path); },
          ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _accent, foregroundColor: const Color(0xFF0B0D18)),
          icon: const Icon(Icons.ios_share, size: 18),
          label: Text(tr('Share')),
          onPressed: () { Navigator.pop(context); shareAudioFile(path, name); },
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Done'))),
      ],
    );
  }
}

class _RenderingDialog extends StatelessWidget {
  const _RenderingDialog();
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      content: Row(children: [
        const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: _accent)),
        const SizedBox(width: 18),
        Expanded(child: Text(tr('Rendering your track…'))),
      ]),
    );
  }
}
