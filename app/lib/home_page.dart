import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'audio/sg_music_ffi.dart';
import 'brand.dart';
import 'disclaimer.dart';
import 'entitlements.dart';
import 'upgrade.dart';
import 'l10n/l10n.dart';
import 'modules/playground/playground_page.dart';
import 'modules/music/music_page.dart';
import 'modules/guide/guide_page.dart';
import 'modules/solfeggio/solfeggio_page.dart';
import 'modules/chakra/chakra_page.dart';
import 'modules/drift/drift_page.dart';
import 'modules/composer/composer_page.dart';
import 'modules/karaoke/karaoke_page.dart';
import 'modules/hear/hear_page.dart';
import 'modules/system432/system432_page.dart';

/// App shell with a navigation drawer. Pages live in an IndexedStack so each
/// module's audio engine and state persist as you switch. The drawer scales to
/// many modules far better than a bottom bar.
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  static const _kLastPage = 'home_last_page_v1';
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // First launch: choose a language FIRST, then show the safety/compliance
    // disclaimer in that language. Both are one-time.
    WidgetsBinding.instance.addPostFrameCallback((_) => _firstRunFlow());
    // Rebuild the shell (drawer + app bar) immediately when the language changes.
    LocaleController.instance.addListener(_onLocale);
    WidgetsBinding.instance.addObserver(this);
    // Return to the page you were last on. On Android the activity can be
    // recreated (losing in-memory state) while music keeps playing in the
    // background, so without this it would always reopen on the first page.
    SharedPreferences.getInstance().then((p) {
      // If music is playing (the engine is a process-wide singleton that
      // survives the activity), reopen ON the player — band art + controls —
      // regardless of which page was open last.
      int? i = p.getInt(_kLastPage);
      try { if (SgMusicEngine().isPlaying) i = 1; } catch (_) {}
      final idx = i;
      if (idx != null && idx >= 0 && idx < _pages.length && mounted) setState(() => _index = idx);
    });
  }

  void _goTo(int i) {
    setState(() => _index = i);
    SharedPreferences.getInstance().then((p) => p.setInt(_kLastPage, i));
  }

  void _onLocale() { if (mounted) setState(() {}); }

  // First-run: a blocking language picker (very first open after install), then
  // the disclaimer — which now renders in the language they just chose.
  static const _kLangChosen = 'language_chosen_v1';
  static const _kTrialWelcome = 'trial_welcome_v1';
  Future<void> _firstRunFlow() async {
    final p = await SharedPreferences.getInstance();
    if (!(p.getBool(_kLangChosen) ?? false)) {
      if (!mounted) return;
      await showLanguagePicker(context, firstRun: true);
      await p.setBool(_kLangChosen, true);
    }
    if (!mounted) return;
    await maybeShowFirstLaunchDisclaimer(context);
    // First launch only: let them know the 7-day full trial is running.
    if (!mounted) return;
    if (!(p.getBool(_kTrialWelcome) ?? false) && Entitlements.instance.inTrial) {
      await _showTrialWelcome(context);
      await p.setBool(_kTrialWelcome, true);
    }
  }

  Future<void> _showTrialWelcome(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          const Icon(Icons.auto_awesome, color: kBrandPurple),
          const SizedBox(width: 10),
          Expanded(child: Text(tr('Enjoy 7 days on the house'))),
        ]),
        content: Text(tr('Everything is unlocked for your first 7 days — 432 Hz tuning, '
            '3D space, the full studio, all of it. After that it becomes the free '
            'version; upgrade any time to keep everything.')),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kBrandPurple, foregroundColor: const Color(0xFF0B0D18)),
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Start exploring')),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LocaleController.instance.removeListener(_onLocale);
    super.dispose();
  }

  // Coming back to the app after a real absence (screen off / other apps —
  // not a quick in-app picker round-trip) while music plays: land on the
  // player, whatever page was open before.
  DateTime? _pausedAt;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final away = _pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      if (away.inSeconds >= 45) {
        try { if (SgMusicEngine().isPlaying && mounted) _goTo(1); } catch (_) {}
      }
    }
  }

  // Order here must match the destination order in the drawer.
  // System 432 is desktop-only and appended LAST so the persisted page index
  // means the same thing on every platform.
  static final _titles = [
    'Frequency Tuner',
    'My Music',
    'Pocket Karaoke',
    'Solfeggio Tones',
    'Chakra Tones',
    'Sleep · Drift',
    'Meditation Composer',
    'Sound Amplifier',
    'How to use',
    if (Entitlements.isDesktop) 'System 432',
  ];
  final _pages = [
    const PlaygroundPage(),
    const MusicPage(),
    const KaraokePage(),
    const SolfeggioPage(),
    const ChakraPage(),
    const DriftPage(),
    const ComposerPage(),
    const HearPage(),
    const GuidePage(),
    if (Entitlements.isDesktop) const System432Page(),
  ];

  @override
  Widget build(BuildContext context) {
    final shell = _buildShell(context);
    // Workaround for a Flutter Windows engine bug: the desktop accessibility
    // bridge access-violates while updating the semantics tree ("Failed to
    // update ui::AXTree ... will not be in the tree"), crashing the process a
    // few seconds after launch. Suppressing semantics on Windows only avoids it
    // while leaving full accessibility intact on Android/iOS (where the stores
    // care). Revisit when the bundled Flutter engine is upgraded.
    return Platform.isWindows ? ExcludeSemantics(child: shell) : shell;
  }

  Widget _buildShell(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // The lotus brand mark IS the menu button now — tap it to open the drawer.
        // (Replaces the generic hamburger; About & safety moved into the drawer.)
        leadingWidth: 60,
        leading: Builder(
          builder: (context) => IconButton(
            icon: Image.asset('assets/branding/app_glyph.png', width: 40, height: 40),
            tooltip: tr('Menu'),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        // Full page title — with the lotus on the left and nothing on the right
        // there's room for the whole name.
        title: Text(
          tr(_titles[_index]),
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: kBrandPurple, fontWeight: FontWeight.bold),
        ),
      ),
      drawer: NavigationDrawer(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          // Switching pages no longer stops playback — music (or any source)
          // keeps playing while you browse other pages. The AudioBus still
          // guarantees only one source at a time: whenever another page actually
          // STARTS a sound it claims the bus and stops the previous owner. So
          // your music persists until you tap a tone/sound somewhere else.
          _goTo(i);
          Navigator.pop(context);
        },
        children: [
          const _DrawerHeader(),
          const _LanguageTile(),
          const _TrialStatusTile(),
          _Section('Create & explore'),
          NavigationDrawerDestination(icon: const Icon(Icons.graphic_eq), label: Text(tr('Frequency Tuner'))),
          NavigationDrawerDestination(icon: const Icon(Icons.library_music_outlined), label: Text(tr('My Music'))),
          NavigationDrawerDestination(icon: const Icon(Icons.lyrics_outlined), label: Text(tr('Pocket Karaoke'))),
          _Section('Tones'),
          NavigationDrawerDestination(icon: const Icon(Icons.grid_view_rounded), label: Text(tr('Solfeggio'))),
          NavigationDrawerDestination(icon: const Icon(Icons.spa_outlined), label: Text(tr('Chakra'))),
          _Section('Relax & create'),
          NavigationDrawerDestination(icon: const Icon(Icons.bedtime_outlined), label: Text(tr('Sleep · Drift'))),
          NavigationDrawerDestination(icon: const Icon(Icons.layers_outlined), label: Text(tr('Meditation Composer'))),
          _Section('Listen'),
          NavigationDrawerDestination(icon: const Icon(Icons.hearing), label: Text(tr('Sound Amplifier'))),
          _Section('Help'),
          NavigationDrawerDestination(icon: const Icon(Icons.help_outline), label: Text(tr('How to use'))),
          if (Entitlements.isDesktop) ...[
            _Section('This computer'),
            NavigationDrawerDestination(icon: const Icon(Icons.public), label: Text(tr('System 432'))),
          ],
          // About & safety — moved here from the top-right corner. Not a page, so
          // it's a plain tile that opens the disclaimer dialog.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(tr('About & safety')),
              shape: const StadiumBorder(),
              onTap: () {
                Navigator.pop(context);
                showDisclaimerDialog(context);
              },
            ),
          ),
        ],
      ),
      body: IndexedStack(index: _index, children: _pages),
    );
  }
}

class _DrawerHeader extends StatelessWidget {
  const _DrawerHeader();
  @override
  Widget build(BuildContext context) {
    // Rebuild the wordmark + tagline the instant the language changes, even while
    // the drawer is open (this widget is const, so it wouldn't otherwise refresh
    // from the parent's rebuild — same pattern as _LanguagePicker).
    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) => Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(tr('Sounds Great'),
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: kBrandPurple)),
              const SizedBox(width: 10),
              Image.asset('assets/branding/app_glyph.png', width: 38, height: 38),
            ],
          ),
          const SizedBox(height: 2),
          Text(tr('Customize your vibe'), style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ],
      ),
      ),
    );
  }
}

// Supported languages: (code, native display name). Names stay in their own
// script (not translated) so a speaker recognizes their language.
const _kLanguages = <(String, String)>[
  ('en', 'English'),
  ('es', 'Español'),
  ('ru', 'Русский'),
  ('th', 'ไทย'),
];

/// Show the language chooser. [firstRun] makes it non-dismissible (the one-time
/// pick on first launch); otherwise it's the re-chooser opened from the menu.
/// Picking sets the locale immediately, which live-updates the whole app.
Future<void> showLanguagePicker(BuildContext context, {bool firstRun = false}) {
  final current = LocaleController.instance.locale.languageCode;
  return showDialog<void>(
    context: context,
    barrierDismissible: !firstRun,
    // First run must not be back-dismissed: the disclaimer that follows needs a
    // chosen language, and the "chosen" flag is set right after this returns.
    builder: (ctx) => PopScope(
      canPop: !firstRun,
      child: AlertDialog(
      title: Row(children: [
        const Icon(Icons.language, color: kBrandPurple),
        const SizedBox(width: 10),
        Expanded(child: Text(tr(firstRun ? 'Choose your language' : 'Language'))),
      ]),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (code, name) in _kLanguages)
            ListTile(
              title: Text(name),
              trailing: code == current ? const Icon(Icons.check, color: kBrandPurple) : null,
              onTap: () { LocaleController.instance.setLocale(Locale(code)); Navigator.pop(ctx); },
            ),
        ],
      ),
    )),
  );
}

/// Drawer row: a "Language" dropdown showing the current language; tap to change.
class _LanguageTile extends StatelessWidget {
  const _LanguageTile();
  @override
  Widget build(BuildContext context) {
    // const widget -> self-refresh on locale change so the shown language updates.
    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) {
        final code = LocaleController.instance.locale.languageCode;
        final name = _kLanguages.firstWhere((l) => l.$1 == code, orElse: () => _kLanguages.first).$2;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            leading: const Icon(Icons.language),
            title: Text(tr('Language')),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(name, style: const TextStyle(color: Colors.white54)),
              const Icon(Icons.arrow_drop_down, color: Colors.white54),
            ]),
            shape: const StadiumBorder(),
            onTap: () => showLanguagePicker(context),
          ),
        );
      },
    );
  }
}

/// Drawer row showing the trial countdown (or an Unlock prompt once free). Hidden
/// once the app is permanently unlocked (purchased, or desktop).
class _TrialStatusTile extends StatelessWidget {
  const _TrialStatusTile();
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      // Merge: entitlement flips AND language changes both refresh instantly
      // (this tile is const-constructed, so a parent setState can't reach it).
      listenable: Listenable.merge([Entitlements.instance, LocaleController.instance]),
      builder: (context, _) {
        final ent = Entitlements.instance;
        if (ent.isFull && !ent.inTrial) return const SizedBox.shrink(); // purchased / desktop
        final inTrial = ent.inTrial;
        final d = ent.trialDaysLeft;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            leading: Icon(inTrial ? Icons.auto_awesome : Icons.lock_open, color: kBrandPurple),
            title: Text(inTrial ? tr('Free trial') : tr('Unlock everything'),
                style: const TextStyle(color: kBrandPurple, fontWeight: FontWeight.w600)),
            subtitle: Text(inTrial
                ? '$d ${tr(d == 1 ? 'day left' : 'days left')} · ${tr('tap to keep it')}'
                : tr('One-time · no subscription')),
            shape: const StadiumBorder(),
            // Use the NAVIGATOR's context: this tile's context is unmounted
            // once the drawer closes, which silently swallowed every
            // purchase/restore error snackbar from the upgrade sheet.
            onTap: () {
              final nav = Navigator.of(context);
              nav.pop();
              showUpgradeSheet(nav.context);
            },
          ),
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 16, 16, 8),
        child: Text(tr(text).toUpperCase(),
            style: const TextStyle(fontSize: 11, letterSpacing: 1.4, color: Colors.white38, fontWeight: FontWeight.w600)),
      );
}
