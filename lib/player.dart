import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'core.dart';
import 'store.dart';
import 'media.dart';

const bands = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const presets = {
  'Flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  'Bass Boost': [7, 6, 5, 3, 1, 0, 0, 0, 0, 0],
  'Treble Boost': [0, 0, 0, 0, 0, 1, 3, 5, 6, 7],
  'Vocal': [-3, -2, -1, 1, 3, 4, 3, 1, 0, -2],
  'Rock': [5, 4, 2, -1, -2, 1, 3, 4, 5, 5],
  'Pop': [-1, 2, 4, 4, 2, 0, -1, -1, 1, 2],
  'Jazz': [4, 3, 1, 2, -1, -1, 0, 2, 3, 4],
  'Classical': [4, 3, 2, 1, -1, -1, 0, 2, 3, 4],
};

String filterChain(RowData prefs) {
  final gains = prefs['eq'] ?? presets['Flat'];
  return [
    if ((prefs['pre'] ?? 0) != 0) 'volume=${prefs["pre"]}dB',
    for (var i = 0; i < 10; i++)
      if (gains[i] != 0) 'equalizer=f=${bands[i]}:t=o:w=1:g=${gains[i]}',
    if ((prefs['bass'] ?? 0) != 0) 'bass=g=${prefs["bass"]}',
    if ((prefs['treble'] ?? 0) != 0) 'treble=g=${prefs["treble"]}',
  ].join(',');
}

// media_kit's compact libmpv omits FFmpeg EQ filters. Render only non-flat
// local tracks with the full CLI, retaining a bounded cache for replay.
Future<String> equalizedFile(
  String path,
  RowData prefs,
  String root, {
  int? documentModified,
}) async {
  final chain = filterChain(prefs);
  if (chain.isEmpty || ext(path) == 'pcm' || path.startsWith('http'))
    return path;
  final document = path.startsWith('content://');
  final modified = document
      ? documentModified ?? 0
      : (await File(path).lastModified()).millisecondsSinceEpoch;
  final dir = await Directory(p.join(root, 'eq')).create(recursive: true);
  final out = p.join(dir.path, '${identity("$path-$modified-$chain")}.flac');
  if (await File(out).exists()) return out;
  final files = await dir
      .list()
      .where((f) => f.path.endsWith('.flac'))
      .toList();
  if (files.length >= 4) {
    files.sort(
      (a, b) => a.statSync().modified.compareTo(b.statSync().modified),
    );
    for (final file in files.take(files.length - 3)) {
      try {
        await file.delete();
      } on FileSystemException {
        continue;
      }
    }
  }
  final tmp = '$out.part.flac';
  await ff(['-i', path, '-vn', '-af', chain, tmp]);
  await File(tmp).rename(out);
  return out;
}

class Deck extends BaseAudioHandler with ChangeNotifier {
  Deck(this.db, {Player? player}) : engine = player ?? Player();
  final Store db;
  Player engine;
  Player? fading;
  List<String> ids = [];
  int index = 0, repeat = 0, position = 0, duration = 0;
  bool shuffle = false, busy = false, duck = false;
  String? event, error;
  DateTime? until;
  int? tracksLeft;
  AudioSession? session;
  Future<bool> Function(String)? prepareTrack;
  String? get id => ids.elementAtOrNull(index);
  RowData song(String? key) => {
    ...?db.data['cloud:$key'],
    ...?db.data[key],
    ...?db.data['edit:$key'],
    if (db.data[key] != null) 'path': db.data[key]!['path'],
  };
  String title(String? key) {
    final s = song(key);
    final file = stemSafe(s['display'] ?? s['path'] ?? 'Missing track');
    return db.prefs['filename'] == true || '${s["title"] ?? ""}'.isEmpty
        ? file
        : s['title'];
  }

  String stemSafe(String file) => p.basenameWithoutExtension(file);
  String artist(String? key) {
    final s = song(key);
    return switch (db.prefs['artist']) {
      'Hidden' => '',
      'Folder' => p.basename(p.dirname(s['display'] ?? s['path'] ?? '')),
      _ => s['artist'] ?? 'Unknown artist',
    };
  }

  int? get remaining =>
      until?.difference(DateTime.now()).inSeconds ??
      (tracksLeft == 1 && duration > 0 ? duration - position : null);
  void refresh() => notifyListeners();
  void fail(Object e) {
    error = e.toString();
    refresh();
  }

  bool compact = false;
  Future<void> toggleCompact() => desktop.invokeMethod<void>('compact');
  static const desktop = MethodChannel('jugni/desktop');
  Future<void> updateWindows() async {
    if (!Platform.isWindows) return;
    try {
      await desktop.invokeMethod<void>('state', [
        db.local['tray'] == true,
        id == null ? '' : title(id),
        id == null ? '' : artist(id),
        engine.state.playing,
        db.local['autoMini'] != false,
        db.local['pinMini'] != false,
      ]);
    } on MissingPluginException {
      // Native test runners have no desktop shell.
    } on PlatformException catch (e) {
      fail(e);
    }
  }

  Future<void> init() async {
    if (Platform.isWindows) {
      desktop.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'compactChanged':
            compact = call.arguments == true;
            refresh();
          case 'play':
            await play();
          case 'pause':
            await pause();
          case 'toggle':
            toggle();
          case 'next':
            await skipToNext();
          case 'previous':
            await skipToPrevious();
        }
      });
      await updateWindows();
    }
    if (Platform.isAndroid) {
      session = await AudioSession.instance;
      await session!.configure(const AudioSessionConfiguration.music());
      bool resume = false;
      session!.becomingNoisyEventStream.listen((_) {
        pause();
      });
      session!.interruptionEventStream.listen((e) {
        if (e.type == AudioInterruptionType.duck) {
          duck = e.begin;
          volume();
        } else if (e.begin) {
          resume = engine.state.playing;
          pause();
        } else if (resume && e.type != AudioInterruptionType.unknown) {
          play();
        }
      });
    }
    bind(engine);
    if (db.prefs['resume'] != false) {
      ids = db.list('queue');
      index = db.data['queue']?['index'] ?? 0;
      await pruneRemoved();
      if (id != null &&
          db.data[id] != null &&
          ext(db.data[id]!['path']) != 'pcm') {
        try {
          await open(
            index,
            start: false,
            offset: db.data['queue']?['position'] ?? 0,
          );
        } catch (e) {
          fail(e);
        }
      }
    }
    Timer.periodic(const Duration(seconds: 1), (_) {
      if (until != null || tracksLeft != null) {
        if (until != null && remaining! <= 0) {
          pause();
          until = null;
        }
        volume();
        refresh();
      }
      if (engine.state.playing && position % 5 == 0) save();
    });
  }

  void bind(Player player) {
    player.stream.error.listen(fail);
    player.stream.playlist.listen((queue) {
      if (player == engine &&
          !busy &&
          queue.index > nativeIndex &&
          queue.index < queue.medias.length) {
        nativeIndex = queue.index;
        if (event != null) db.patch(event!, {'complete': true});
        if (tracksLeft != null) tracksLeft = tracksLeft! - 1;
        index++;
        position = 0;
        duration = song(id)['length'] ?? 0;
        record();
        announce();
        save();
      }
    });
    player.stream.playing.listen((_) {
      if (engine == player) publish();
    });
    player.stream.position.listen((v) {
      if (engine != player || position == v.inSeconds) return;
      position = v.inSeconds;
      duration = player.state.duration.inSeconds;
      final int fade = db.prefs['fade'] ?? 0;
      if (!busy &&
          fade > 0 &&
          duration > fade &&
          duration - position <= fade &&
          tracksLeft != 1 &&
          hasNext &&
          player.state.playing) {
        advance(fade);
      }
      refresh();
    });
    player.stream.completed.listen((done) {
      if (done && engine == player && !busy) advance(0);
    });
  }

  int nativeIndex = 0;
  bool get canPreload =>
      !shuffle &&
      repeat != 2 &&
      tracksLeft != 1 &&
      (db.prefs['fade'] ?? 0) == 0 &&
      filterChain(db.prefs).isEmpty;
  Future<void> preload() async {
    if (engine.state.playlist.medias.isEmpty) return;
    final following = ids.elementAtOrNull(index + 1);
    final next = db.data[following];
    final path = next?['path'];
    final eligible =
        canPreload &&
        path != null &&
        next?['url'] != true &&
        next?['project'] != true &&
        next?['missing'] != true &&
        next?['error'] == null &&
        ext(path) != 'pcm' &&
        ext(song(id)['path'] ?? '') != 'pcm';
    final pos = nativeIndex + 1;
    if (engine.state.playlist.medias.length > pos) {
      if (eligible &&
          engine.state.playlist.medias[pos].extras?['key'] == following)
        return;
      await engine.remove(pos);
    }
    if (eligible) await engine.add(Media(path, extras: {'key': following}));
  }

  void announce() {
    final key = id!;
    final cover = song(key)['cover'];
    mediaItem.add(
      MediaItem(
        id: key,
        title: title(key),
        artist: artist(key),
        duration: Duration(seconds: duration),
        artUri: cover == null ? null : Uri.file(cover),
      ),
    );
    publish();
  }

  bool get hasNext => index + 1 < ids.length || repeat != 0 || shuffle;
  Future<void> advance(int fade) async {
    if (busy) return;
    if (event != null) await db.patch(event!, {'complete': true});
    if (tracksLeft != null) tracksLeft = tracksLeft! - 1;
    if (tracksLeft == 0) {
      tracksLeft = null;
      await pause();
      volume();
      return;
    }
    if (!hasNext) {
      await pause();
      return;
    }
    await open(repeat == 2 ? index : nextIndex, fade: fade);
  }

  int get nextIndex => shuffle && ids.length > 1
      ? (index + 1 + Random().nextInt(ids.length - 1)) % ids.length
      : (index + 1) % ids.length;
  Future<void> load(List<String> tracks, [int at = 0]) async {
    if (tracks.isEmpty || busy) return;
    if (at < 0 || at >= tracks.length) return;
    final valid = <String>[];
    var start = 0;
    for (var i = 0; i < tracks.length; i++) {
      final key = tracks[i];
      final item = db.data[key] ?? db.data['cloud:$key'];
      if (db.excluded(key) ||
          item == null ||
          item['project'] == true ||
          item['missing'] == true ||
          item['error'] != null)
        continue;
      if (i < at) start++;
      valid.add(key);
    }
    if (valid.isEmpty) {
      fail('No playable tracks');
      return;
    }
    ids = valid;
    await open(start % valid.length);
  }

  Future<void> open(
    int at, {
    bool start = true,
    int offset = 0,
    int fade = 0,
  }) async {
    if (busy || at < 0 || at >= ids.length) return;
    busy = true;
    try {
      final key = ids[at];
      if (prepareTrack != null && !await prepareTrack!(key)) return;
      final s = song(key);
      if (s['project'] == true || s['missing'] == true || s['path'] == null)
        throw Exception('Track unavailable');
      if (start && session != null && !await session!.setActive(true)) return;
      index = at;
      position = offset;
      duration = s['length'] ?? 0;
      if (fade > 0) {
        fading = engine;
        engine = Player();
        bind(engine);
        await engine.setVolume(0);
      }
      await filters();
      nativeIndex = 0;
      final pcm = db.data['pcm:$key'];
      final dynamic platform = engine.platform;
      await platform.setProperty('demuxer', pcm == null ? '' : 'rawaudio');
      if (pcm != null) {
        for (final e in pcm.entries) {
          await platform.setProperty('demuxer-rawaudio-${e.key}', e.value);
        }
      }
      final source = await equalizedFile(
        s['path'],
        db.prefs,
        db.root,
        documentModified: s['modified'],
      );
      await engine.open(
        Media(source, start: offset == 0 ? null : Duration(seconds: offset)),
        play: start,
      );
      event = null;
      if (start) record();
      await engine.setRate((db.prefs['speed'] ?? 1).toDouble());
      announce();
      await preload();
      await save();
      if (fading != null) {
        for (var i = 1; i <= fade * 20; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          final ratio = i / (fade * 20);
          await fading!.setVolume(level * (1 - ratio));
          await engine.setVolume(level * ratio);
        }
        await fading!.dispose();
        fading = null;
      }
      volume();
    } catch (e) {
      fail(e);
    } finally {
      busy = false;
      refresh();
    }
  }

  void record() {
    event = 'play:${DateTime.now().microsecondsSinceEpoch}:${db.device}';
    db.put(event!, {'id': id, 'complete': false});
  }

  bool muted = false;
  double get level => muted
      ? 0
      : (db.prefs['volume'] ?? 85) * sleepGain(remaining) * (duck ? 0.25 : 1.0);
  void volume() {
    engine.setVolume(level);
  }

  Future<void> filters() async {
    final dynamic platform = engine.platform;
    await platform.setProperty('gapless-audio', 'yes');
    await platform.setProperty(
      'replaygain',
      db.prefs['gain'] == true ? 'track' : 'no',
    );
  }

  Future<void> pruneRemoved() async {
    if (!ids.any(db.excluded)) return;
    final current = id;
    final before = ids.take(index).where(db.excluded).length;
    ids.removeWhere(db.excluded);
    index = ids.isEmpty || index - before >= ids.length ? 0 : index - before;
    if (current != null && db.excluded(current)) {
      event = null;
      position = duration = 0;
      await stop();
      mediaItem.add(null);
      if (ids.isNotEmpty) await open(index, start: false);
    }
    await save();
  }

  Future<void> save() async {
    if (!busy && id != null) await preload();
    await db.put('queue', {
      'ids': [...ids],
      'index': index,
      'position': position,
    });
  }

  void publish() {
    updateWindows();
    final active = engine.state.playing;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          active ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: {MediaAction.seek},
        playing: active,
        processingState: id == null
            ? AudioProcessingState.idle
            : AudioProcessingState.ready,
        updatePosition: engine.state.position,
        speed: engine.state.rate,
      ),
    );
    refresh();
  }

  @override
  Future<void> play() async {
    if (id == null) return;
    if (session != null && !await session!.setActive(true)) return;
    if (engine.state.playlist.medias.isEmpty || engine.state.completed) {
      await open(index);
      return;
    }
    if (event == null) record();
    await engine.play();
  }

  @override
  Future<void> pause() async {
    await fading?.pause();
    await engine.pause();
    await save();
  }

  @override
  Future<void> stop() async {
    await pause();
    await engine.stop();
    playbackState.add(
      playbackState.value.copyWith(processingState: AudioProcessingState.idle),
    );
  }

  @override
  Future<void> seek(Duration position) async {
    await engine.seek(position);
    publish();
  }

  @override
  Future<void> skipToNext() async {
    if (ids.isNotEmpty) await open(nextIndex);
  }

  @override
  Future<void> skipToPrevious() async {
    if (ids.isNotEmpty) await open((index - 1) % ids.length);
  }

  void toggle() => engine.state.playing ? pause() : play();
}
