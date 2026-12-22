import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core.dart';
import 'edit.dart';
import 'envelope.dart';
import 'media.dart';
import 'importer.dart';
import 'player.dart';
import 'store.dart';
import 'sync.dart';
import 'smart.dart';
import 'updates.dart';
part 'update_panel.dart';
part 'controls.dart';
part 'library.dart';
part 'design.dart';
part 'tools.dart';
part 'settings.dart';
part 'appearance.dart';

Future<void> main(List<String> args) async {
  if (Platform.isWindows && args.contains('--scheduled-sync'))
    return backgroundSync();
  WidgetsFlutterBinding.ensureInitialized();
  mk.MediaKit.ensureInitialized();
  final db = Store();
  await db.open();
  if (Platform.isWindows) ffmpegBin = componentDir(db.root, 'ffmpeg');
  final deck = Deck(db);
  if (Platform.isAndroid)
    await AudioService.init(
      builder: () => deck,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.shivohamlabs.jugni.play',
        androidNotificationChannelName: 'Playback',
        androidNotificationOngoing: true,
        androidNotificationIcon: 'drawable/ic_playback',
      ),
    );
  await deck.init();
  runApp(ChangeNotifierProvider.value(value: deck, child: const Jugni()));
}

Future<bool> meetsConditions(RowData local) async {
  if (local['wifi'] != true && local['power'] != true) return true;
  return canSchedule(
    local,
    await (Platform.isWindows ? Deck.desktop : native).invokeMethod<int>(
          'conditions',
        ) ??
        0,
  );
}

@pragma('vm:entry-point')
Future<void> backgroundSync() async {
  WidgetsFlutterBinding.ensureInitialized();
  var code = 0;
  try {
    final store = Store();
    await store.open();
    try {
      if (store.local['backgroundSync'] == true &&
          store.local['sync'] == true &&
          await meetsConditions(store.local)) {
        final config = await credentials();
        if (config.isNotEmpty) await Remote(config).sync(store);
      }
    } finally {
      await store.db.close();
    }
  } catch (_) {
    code = 1;
  }
  if (Platform.isWindows) exit(code);
  await native.invokeMethod<void>('finished');
}

const colors = [
  0xffcc64ff,
  0xffff5995,
  0xffff956c,
  0xff58dbff,
  0xffa2e663,
  0xff84dcc6,
  0xffb3a2ff,
  0xfff0c85a,
  0xff83bcff,
];

class Jugni extends StatelessWidget {
  const Jugni({super.key});
  @override
  Widget build(BuildContext context) {
    final prefs = context.select<Deck, RowData>((d) => d.db.prefs);
    final mode = prefs['theme'] ?? 'Dark';
    ThemeData theme(bool dark) {
      final scheme = jugniScheme(prefs, dark);
      return ThemeData(
        colorScheme: scheme,
        scaffoldBackgroundColor: scheme.surface,
        useMaterial3: true,
        listTileTheme: ListTileThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          selectedTileColor: scheme.primary.withValues(alpha: .12),
          titleTextStyle: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          height: 68,
          indicatorColor: scheme.primary.withValues(alpha: .20),
          backgroundColor: scheme.surfaceContainerLow,
        ),
        chipTheme: ChipThemeData(
          shape: const StadiumBorder(),
          side: BorderSide.none,
          backgroundColor: scheme.surfaceContainerHigh,
          selectedColor: scheme.primaryContainer,
        ),
        sliderTheme: const SliderThemeData(trackHeight: 4),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          isDense: true,
        ),
      );
    }

    return MaterialApp(
      title: appName,
      builder: (context, child) => !Platform.isWindows
          ? child!
          : Column(
              children: [
                const _Caption(),
                Expanded(child: child!),
              ],
            ),
      debugShowCheckedModeBanner: false,
      theme: theme(false),
      darkTheme: theme(true),
      themeMode: prefs['background'] != null
          ? (_ink(Color(prefs['background'])) == Colors.white
                ? ThemeMode.dark
                : ThemeMode.light)
          : mode == 'System'
          ? ThemeMode.system
          : mode == 'Light'
          ? ThemeMode.light
          : ThemeMode.dark,
      home: const Home(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

const pages = [
  'Library',
  'Playlists',
  'Import',
  'Hassle Free',
  'Mashup Studio',
  'Settings',
  'Now playing',
  'Queue',
  'Lyrics',
  'Equalizer',
  'Statistics',
  'Updates',
  'Jugni Cloud',
];
const icons = [
  Icons.library_music_outlined,
  Icons.queue_music,
  Icons.download_rounded,
  Icons.auto_fix_high_outlined,
  Icons.graphic_eq,
  Icons.settings_outlined,
  Icons.album,
  Icons.queue_music,
  Icons.lyrics_outlined,
  Icons.tune,
  Icons.bar_chart,
  Icons.system_update_alt,
  Icons.cloud_outlined,
];

class _HomeState extends State<Home> {
  late final Deck d = context.read<Deck>();
  Store get db => d.db;
  RowData get prefs => db.prefs;
  late final Importer importer = Importer(db, update);
  final updateResults = <String, String>{};
  AppUpdate? appRelease;
  bool installing = false, hideUpdate = false, autoChecking = false;
  int? updatePercent;
  bool checkingTools = false;
  String? connectedProvider;
  bool connecting = false;
  int updateOrigin = 5;
  int page = 0;
  String view = 'Songs',
      query = '',
      message = '',
      group = '',
      activeList = '',
      download = '';
  bool scanning = false, syncing = false;
  bool? pendingAutoScan;
  String? scanReport;
  final search = TextEditingController(),
      link = TextEditingController(),
      focus = FocusNode();
  late final watching = FolderMonitor(() {
    if (mounted && folders.isNotEmpty) run(() => scan(automatic: true));
  });
  Timer? periodic;
  late final shortcutHandler = handleShortcut;
  final selected = <String>{};
  final rules = <RowData>[], clips = <RowData>[];
  final rule = <String, dynamic>{
    'tool': actions.first,
    'fields': <String>['title'],
  };
  double overlap = 3;
  bool layer = false, disk = false;
  mk.Player? preview;
  mk.Player get previewPlayer => preview ??= mk.Player();
  final lyricScroll = ScrollController();
  String? lyricsKey;
  int lastLine = -1;
  ColorScheme get cs => Theme.of(context).colorScheme;
  bool get wide => MediaQuery.sizeOf(context).width >= 820;
  List<String> get folders => List<String>.from(db.local['folders'] ?? []);
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(shortcutHandler);
    view = prefs['startView'] ?? 'Songs';
    if (Platform.isAndroid) {
      musicFolders.setMethodCallHandler((call) async {
        if (!mounted || folders.isEmpty) return;
        if (call.method == 'check' && scanning) return;
        if (call.method == 'changed' || call.method == 'check') {
          await scan(automatic: true);
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      d.prepareTrack = prepare;
      if (db.local['appUpdates'] != false &&
          (Platform.isWindows || Platform.isAndroid)) {
        automaticCheck();
      }
      if (db.local['sync'] == true || db.local['provider'] != null) {
        run(() async {
          connectedProvider = (await credentials())['type'];
        });
      }
      run(() async {
        download =
            db.local['download'] ??
            (Platform.isWindows
                ? p.join(Platform.environment['USERPROFILE']!, 'Music')
                : p.join((await getExternalStorageDirectory())!.path, 'Music'));
        update();
        if (folders.isNotEmpty) await scan();
      });
      if (db.local['updates'] != false)
        run(() => importer.update(automatic: true));
      // Force-stop removes Android jobs. Restore the user's opt-in on launch.
      if (Platform.isAndroid &&
          db.local['sync'] == true &&
          db.local['backgroundSync'] == true) {
        run(() async {
          if (await native.invokeMethod<bool>('schedule', true) != true) {
            say('Unable to restore background sync');
          }
        });
      }
      if (db.local['sync'] == true) run(scheduledSync);
      periodic = Timer.periodic(const Duration(minutes: 30), (_) {
        if (db.local['appUpdates'] != false) automaticCheck();
        if (db.local['sync'] == true) run(scheduledSync);
      });
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(shortcutHandler);
    if (Platform.isAndroid) musicFolders.setMethodCallHandler(null);
    watching.dispose();
    periodic?.cancel();
    focus.dispose();
    search.dispose();
    link.dispose();
    lyricScroll.dispose();
    preview?.dispose();
    super.dispose();
  }

  void update() {
    if (mounted) setState(() {});
  }

  void say(String text) {
    message = text;
    update();
  }

  Future<void> run(Future<void> Function() job) async {
    try {
      await job();
    } catch (e) {
      say('$e');
    } finally {
      update();
    }
  }

  Future<void> setting(String key, dynamic value, {bool local = false}) async {
    await db.patch(local ? 'local' : 'settings', {key: value});
    if (key == 'fade') await d.preload();
    d.refresh();
    update();
  }

  void go(int n) {
    if (n == 11 && page != 11) updateOrigin = page;
    page = n;
    message = '';
    focus.unfocus();
    if (n == 2 && db.local['notice'] != true) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (await confirm(
          'YouTube import (via yt-dlp)',
          notice,
          'I understand',
        )) {
          await setting('notice', true, local: true);
        } else {
          go(0);
        }
      });
    }
    if (n == 8) run(loadLyrics);
    update();
  }

  Future<bool> confirm(
    String title,
    String text, [
    String ok = 'Confirm',
  ]) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(ok),
            ),
          ],
        ),
      ) ??
      false;
  Future<RowData?> form(
    String title,
    RowData initial, {
    int lines = 1,
    String ok = 'Save',
  }) async {
    final values = {...initial};
    return showDialog<RowData>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in initial.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextFormField(
                      initialValue: '${entry.value ?? ""}',
                      maxLines: lines,
                      obscureText:
                          entry.key.contains('secret') ||
                          entry.key == 'Password',
                      decoration: InputDecoration(labelText: entry.key),
                      onChanged: (v) => values[entry.key] = v,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, values),
            child: Text(ok),
          ),
        ],
      ),
    );
  }

  Future<String?> ask(String title, [String initial = '']) async {
    final result = await form(title, {'Name': initial});
    final name = result?['Name']?.toString().trim();
    return name == null || name.isEmpty ? null : name;
  }

  Widget icon(
    IconData data,
    String tip,
    VoidCallback onTap, {
    bool active = false,
  }) => IconButton(
    tooltip: tip,
    onPressed: onTap,
    icon: Icon(data, color: active ? cs.primary : null),
  );
  Widget button(String label, IconData data, VoidCallback fn) =>
      FilledButton.tonalIcon(
        onPressed: fn,
        icon: Icon(data, size: 18),
        label: Text(label),
      );
  Widget wrap(List<Widget> children) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: children,
  );
  Widget heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 12),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
    ),
  );
  Widget select(
    String label,
    List<String> options,
    String value,
    ValueChanged<String> change,
  ) => PopupMenuButton<String>(
    tooltip: label,
    onSelected: change,
    itemBuilder: (_) => [
      for (final s in options)
        CheckedPopupMenuItem(value: s, checked: s == value, child: Text(s)),
    ],
    child: Chip(
      label: Text('$label  ·  $value'),
      avatar: const Icon(Icons.expand_more, size: 17),
    ),
  );
  Widget range(
    String label,
    num value,
    num min,
    num max,
    ValueChanged<double> change, {
    int? steps,
  }) => Row(
    children: [
      SizedBox(width: 92, child: Text(label)),
      Expanded(
        child: Slider(
          value: value.clamp(min, max).toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: steps ?? (max - min).round(),
          onChanged: change,
        ),
      ),
      SizedBox(
        width: 52,
        child: Text(value.toStringAsFixed(steps == null ? 0 : 1)),
      ),
    ],
  );
  Widget scroll(List<Widget> children) =>
      ListView(padding: const EdgeInsets.only(bottom: 32), children: children);
  int ifTick(Deck deck) =>
      page == 6 || page == 8 ? Object.hash(deck.position, deck.remaining) : 0;
  @override
  Widget build(BuildContext context) {
    context.select<Deck, Object>(
      (deck) => (
        deck.compact,
        deck.id,
        deck.engine.state.playing,
        deck.error,
        deck.index,
        deck.ids.length,
        ifTick(deck),
      ),
    );
    final active = d.engine.state.playing;
    if (d.error != null) {
      message = d.error!;
      d.error = null;
    }
    if (d.compact) return compactPlayer();
    final body = switch (page) {
      0 => library(),
      1 => playlists(),
      2 => imports(),
      3 => cleanup(),
      4 => studio(),
      5 => settings(),
      6 => playing(),
      7 => queueView(),
      8 => words(),
      9 => equalizer(),
      11 => scroll([updatePanel()]),
      12 => scroll(cloudControls()),
      _ => stats(),
    };
    return Focus(
      autofocus: true,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    if (wide)
                      Container(
                        width: 222,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              cs.primary.withValues(alpha: .11),
                              cs.surfaceContainerLow,
                            ],
                          ),
                        ),
                        child: SafeArea(
                          child: ListView(
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  22,
                                  0,
                                  18,
                                ),
                                child: Row(
                                  children: [
                                    brand(48),
                                    const SizedBox(width: 12),
                                    const Flexible(
                                      child: FittedBox(
                                        child: Text(
                                          appName,
                                          style: TextStyle(
                                            fontSize: 29,
                                            letterSpacing: -1,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              railLabel('COLLECTION'),
                              nav(0),
                              nav(1),
                              nav(10),
                              railLabel('TOOLS'),
                              nav(2),
                              nav(3),
                              nav(4),
                              railLabel('PLAYER'),
                              nav(9),
                              if (Platform.isWindows)
                                ListTile(
                                  leading: const Icon(
                                    Icons.picture_in_picture_alt_rounded,
                                  ),
                                  title: const Text('Mini player'),
                                  onTap: d.toggleCompact,
                                ),
                              nav(5),
                            ],
                          ),
                        ),
                      ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: wide ? 32 : 16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 18),
                            Row(
                              children: [
                                if (!wide && page == 0) ...[
                                  brand(34),
                                  const SizedBox(width: 8),
                                ],
                                if (page > 5)
                                  icon(
                                    Icons.arrow_back,
                                    page == 12
                                        ? 'Settings'
                                        : page == 11
                                        ? pages[updateOrigin]
                                        : 'Library',
                                    () => go(
                                      page == 12
                                          ? 5
                                          : page == 11
                                          ? updateOrigin
                                          : 0,
                                    ),
                                  ),
                                Expanded(
                                  child: Text(
                                    pages[page],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: wide ? 32 : 23,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1,
                                    ),
                                  ),
                                ),
                                if (page == 2)
                                  icon(
                                    Icons.system_update_alt,
                                    'Updates & download tools',
                                    () => go(11),
                                  ),
                                if (page == 0) ...[
                                  icon(
                                    Icons.refresh,
                                    'Rescan',
                                    () => run(scan),
                                  ),
                                  if (wide)
                                    button(
                                      'Add folder',
                                      Icons.create_new_folder_outlined,
                                      () => run(addFolder),
                                    )
                                  else if (Platform.isAndroid)
                                    icon(
                                      Icons.create_new_folder_outlined,
                                      'Add folder',
                                      () => run(addFolder),
                                    ),
                                ],
                                if (!wide && Platform.isWindows)
                                  icon(
                                    Icons.picture_in_picture_alt_rounded,
                                    'Mini player',
                                    d.toggleCompact,
                                  ),
                                if (!wide && page != 5)
                                  icon(
                                    Icons.settings_outlined,
                                    'Settings',
                                    () => go(5),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            if (page != 11 && appRelease != null && !hideUpdate)
                              ListTile(
                                title: Text(
                                  'Jugni ${appRelease!.tag} available',
                                ),
                                subtitle: Text(
                                  installing
                                      ? updateResults['Jugni']!
                                      : 'Review update',
                                ),
                                onTap: () => go(11),
                                trailing: IconButton(
                                  icon: const Icon(Icons.close),
                                  onPressed: () =>
                                      setState(() => hideUpdate = true),
                                ),
                              ),
                            if (message.isNotEmpty)
                              Material(
                                color: cs.secondaryContainer,
                                borderRadius: BorderRadius.circular(12),
                                child: ListTile(
                                  title: Text(
                                    message,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: icon(
                                    Icons.close,
                                    'Dismiss',
                                    () => say(''),
                                  ),
                                ),
                              ),
                            Expanded(child: body),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (d.id != null)
                GestureDetector(
                  onHorizontalDragEnd: (e) => e.primaryVelocity! < 0
                      ? d.skipToNext()
                      : d.skipToPrevious(),
                  child: Material(
                    color: cs.surfaceContainerHigh,
                    child: Column(
                      children: [
                        ListenableBuilder(
                          listenable: d,
                          builder: (_, _) => LinearProgressIndicator(
                            value: d.duration > 0
                                ? (d.position / d.duration).clamp(0, 1)
                                : 0,
                            minHeight: 2,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  onTap: () => go(6),
                                  leading: art(d.id!, 46),
                                  title: Text(
                                    d.title(d.id),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    d.artist(d.id),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              if (wide) ...[
                                if (Platform.isWindows)
                                  icon(
                                    Icons.picture_in_picture_alt_rounded,
                                    "Mini player",
                                    d.toggleCompact,
                                  ),
                                favorite(d.id!),
                                icon(
                                  Icons.skip_previous,
                                  'Previous',
                                  d.skipToPrevious,
                                ),
                              ],
                              IconButton.filled(
                                tooltip: active ? 'Pause' : 'Play',
                                onPressed: d.toggle,
                                icon: Icon(
                                  active ? Icons.pause : Icons.play_arrow,
                                ),
                              ),
                              icon(Icons.skip_next, 'Next', d.skipToNext),
                              icon(Icons.queue_music, 'Queue', () => go(7)),
                              if (wide) ...[
                                icon(
                                  Icons.lyrics_outlined,
                                  'Lyrics',
                                  () => go(8),
                                ),
                                icon(
                                  d.muted ? Icons.volume_off : Icons.volume_up,
                                  d.muted ? 'Unmute' : 'Mute',
                                  () {
                                    d.muted = !d.muted;
                                    d.volume();
                                    update();
                                  },
                                ),
                                SizedBox(
                                  width: 116,
                                  child: Slider(
                                    value: (prefs['volume'] ?? 85).toDouble(),
                                    max: 100,
                                    onChanged: (v) {
                                      d.muted = false;
                                      setting('volume', v);
                                      d.volume();
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: page < 5 ? page : 0,
                labelBehavior:
                    NavigationDestinationLabelBehavior.onlyShowSelected,
                onDestinationSelected: go,
                destinations: [
                  for (var i = 0; i < 5; i++)
                    NavigationDestination(
                      icon: Icon(icons[i]),
                      label: pages[i],
                    ),
                ],
              ),
      ),
    );
  }

  Widget nav(int i) => Material(
    color: Colors.transparent,
    child: ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      selected: i == page,
      selectedTileColor: cs.primaryContainer,
      leading: Icon(icons[i]),
      title: Text(pages[i]),
      onTap: () => go(i),
    ),
  );
}
