import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';
import 'entitlements.dart';
import 'billing.dart';
import 'license.dart';
import 'activation_screen.dart';
import 'l10n/l10n.dart';
import 'home_page.dart';
import 'splash.dart';
import 'audio/audio_focus.dart';
import 'audio/sg_music_ffi.dart';

/// Appends a crash line to a log file next to the app's support dir so we can
/// see unhandled exceptions even when no debugger is attached (a standalone
/// crash otherwise dies silently as STATUS_FATAL_USER_CALLBACK_EXCEPTION).
Future<void> _logCrash(String where, Object error, StackTrace? stack) async {
  try {
    final dir = await getApplicationSupportDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}sounds_good_crash.log');
    await f.writeAsString(
      '[$where] $error\n$stack\n\n',
      mode: FileMode.append,
      flush: true,
    );
  } catch (_) {/* last resort: nothing we can do */}
  debugPrint('CRASH [$where]: $error\n$stack');
}

void main() {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();

    // Cap the album-art image cache. Flutter's default is 1000 images / 100 MB,
    // which — stacked on top of the ~140 MB of native audio decode buffers on a
    // budget phone — pushed total process memory past the limit after 20-30 min
    // of listening (each new track's cover art is a fresh cache entry that only
    // grows the cache), and the next allocation threw java.lang.OutOfMemoryError.
    // Device evidence: ApplicationExitInfo reason=5 APP CRASH(NATIVE) with abort
    // message java.lang.OutOfMemoryError; meminfo showed a tiny Java heap but a
    // large, session-growing footprint. 24 MB is plenty for thumbnails + one
    // now-playing cover and leaves headroom for the audio engine.
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = 24 * 1024 * 1024
      ..maximumSize = 200;

    // Fixed upright: the app never rotates, even when the phone does (user
    // call). Fire-and-forget — it applies before the first frame regardless.
    if (Platform.isAndroid || Platform.isIOS) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }

    // Load the unlock flag + language (fire-and-forget; UI refreshes on notify).
    Entitlements.instance.load();
    LocaleController.instance.load();
    // Start Play Billing so purchases/restores (incl. pending ones) unlock live.
    BillingService.instance.init();

    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      _logCrash('FlutterError', details.exception, details.stack);
    };

    // Errors from the platform dispatcher (e.g. async gaps in callbacks).
    PlatformDispatcher.instance.onError = (error, stack) {
      _logCrash('PlatformDispatcher', error, stack);
      return true; // handled — do not crash the process
    };

    // Errors raised on background isolates.
    Isolate.current.addErrorListener(RawReceivePort((pair) {
      final list = pair as List<dynamic>;
      _logCrash('Isolate', list.first ?? 'unknown', null);
    }).sendPort);

    runApp(const SoundsGoodApp());
  }, (error, stack) => _logCrash('Zone', error, stack));
}

class SoundsGoodApp extends StatelessWidget {
  const SoundsGoodApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuild the whole app when the language changes so every tr(...) updates.
    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) => MaterialApp(
        title: 'Sounds Great',
        debugShowCheckedModeBanner: false,
        locale: LocaleController.instance.locale,
        supportedLocales: LocaleController.supported,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // Suppress the desktop accessibility bridge across the WHOLE app on
        // Windows — including dialogs/snackbars in the overlay, which live above
        // HomePage and would otherwise crash flutter_windows.dll (AXTree access
        // violation). builder wraps the Navigator, so every route is covered.
        builder: (context, child) {
          final app = child ?? const SizedBox.shrink();
          return Platform.isWindows ? ExcludeSemantics(child: app) : app;
        },
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF7C4DFF), // violet / purple
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
          // Design polish #5: unified card container — radius 16, surface tint
          // nudged toward the blue-black brand base (approved flagged change).
          cardTheme: CardThemeData(
            color: const Color(0xFF1A1D2A),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            elevation: 0,
          ),
          // No chip checkmarks: the appearing check shifted labels around on
          // selection, which read as sloppy. Selection = fill + color only.
          chipTheme: const ChipThemeData(showCheckmark: false),
        ),
        home: const _Root(),
      ),
    );
  }
}

/// Shows the animated splash, then cross-fades into the app.
class _Root extends StatefulWidget {
  const _Root();
  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    AudioFocus.ensureInit(); // register the phone-call / focus-loss handler
    // Desktop: re-check the stored license in the background (revokes only on a
    // definitive "invalid" from the server; offline keeps it active).
    if (Entitlements.isDesktop) LicenseService.revalidateStored();
    // Skip the splash on a WARM reopen where music is still playing in the
    // background (the engine is a process-wide singleton, so isPlaying is true
    // only if audio survived). A cold start has nothing playing -> show splash.
    try {
      if (SgMusicEngine().isPlaying) _ready = true;
    } catch (_) {/* engine unavailable -> just show the splash */}
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 600),
      child: _ready
          ? _gatedApp()
          : SplashScreen(onDone: () { if (mounted) setState(() => _ready = true); }),
    );
  }

  // On desktop the app is license-gated: show the activation screen until a valid
  // key is entered. Mobile goes straight to HomePage (free tier + trial live there).
  Widget _gatedApp() {
    return ListenableBuilder(
      listenable: Entitlements.instance,
      builder: (context, _) => Entitlements.instance.desktopNeedsActivation
          ? const ActivationScreen()
          : const HomePage(),
    );
  }
}
