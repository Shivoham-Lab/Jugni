import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'core.dart';
import 'store.dart';

const native = MethodChannel('jugni/tools');
const musicFolders = MethodChannel('jugni/folders');

String folderLabel(String path) => path.startsWith('content://')
    ? Uri.parse(path).pathSegments.last.split(':').last
    : path;

// A document URI is an access grant, not a filesystem path. Keep it intact
// for media_kit and use a separate human-readable path for browsing.
Future<int> scanTree(
  String tree,
  Store store,
  void Function(String) status, {
  bool Function()? active,
}) async {
  final files = await musicFolders.invokeListMethod<dynamic>('list', tree);
  if (files == null) throw Exception('Folder unavailable');
  if (active?.call() == false) return 0;
  final known = <String, String>{};
  final stale = <String>{};
  for (final id in store.keys('song:')) {
    final row = store.data[id]!;
    known[row['document'] ?? row['path']] = id;
    if (row['tree'] == tree) stale.add(id);
  }
  final extensions = audio.split(' ').toSet()
    ..addAll(['oga', 'mka', 'aifc', 'amr', '3ga', 'mid', 'midi']);
  var count = 0;
  for (final item in files) {
    final file = Map<String, dynamic>.from(item as Map);
    final String display = file['display'],
        uri = file['path'],
        doc = file['document'];
    if (['m3u', 'm3u8', 'pls'].contains(ext(display)) ||
        (!extensions.contains(ext(display)) &&
            !file['mime'].toString().startsWith('audio/')))
      continue;
    const primary = 'com.android.externalstorage.documents:primary:';
    final legacy = doc.startsWith(primary)
        ? '/storage/emulated/0/${doc.substring(primary.length)}'
        : null;
    final id = known[doc] ?? known[legacy] ?? 'song:${identity(doc)}';
    stale.remove(id);
    final old = store.data[id];
    if (count++ % 20 == 0) status('Scanning $count · ${folderLabel(tree)}');
    if (old != null &&
        old['path'] == uri &&
        old['modified'] == file['modified'] &&
        old['size'] == file['size'] &&
        old['error'] == null &&
        old['missing'] != true)
      continue;
    Map<String, dynamic>? tags;
    try {
      tags = await musicFolders.invokeMapMethod<String, dynamic>('tags', uri);
    } on PlatformException {
      // Missing or unsupported tags must not hide playable audio.
    }
    if (active?.call() == false) return count;
    await store.put(id, {
      ...file,
      'tree': tree,
      'title': stem(display),
      ...?tags,
      'added': old?['added'] ?? DateTime.now().millisecondsSinceEpoch,
    });
  }
  for (final id in stale) {
    if (store.data[id]?['missing'] != true)
      await store.patch(id, {'missing': true});
  }
  return count;
}

const _testBin = String.fromEnvironment('JUGNI_TEST_BIN');
final bin = _testBin.isEmpty
    ? p.dirname(Platform.resolvedExecutable)
    : p.absolute(_testBin);
String ffmpegBin = bin;
Future<String> ff(List<String> args, {bool probe = false}) async {
  final input = ['-nostdin', '-hide_banner', '-y', ...args];
  if (Platform.isAndroid) {
    // Only external FFmpeg jobs need a local file. Playback streams the URI.
    final staged = <String, String>{};
    try {
      for (var i = 1; i < input.length; i++) {
        final uri = input[i];
        if (input[i - 1] == '-i' && uri.startsWith('content://')) {
          input[i] = staged[uri] ??= (await musicFolders.invokeMethod<String>(
            'stage',
            uri,
          ))!;
        }
      }
      return (await native.invokeMethod<String>('ff', {
        'args': input,
        'probe': probe,
      }))!;
    } finally {
      for (final path in staged.values) {
        await File(path).delete();
      }
    }
  }
  final r = await Process.run(
    p.join(ffmpegBin, 'ffmpeg.exe'),
    input,
    stderrEncoding: const Utf8Codec(allowMalformed: true),
  );
  if (r.exitCode != 0 && !probe) throw Exception(r.stderr);
  return r.stderr;
}

Future<RowData> inspect(String path, String root) async {
  final stat = await File(path).stat();
  if (stat.size <= 0) throw Exception('Empty or inaccessible file');
  final row = <String, dynamic>{
    'path': path,
    'size': stat.size,
    'modified': stat.modified.millisecondsSinceEpoch,
    'added': DateTime.now().millisecondsSinceEpoch,
  };
  if (['als', 'flp'].contains(ext(path))) {
    row['project'] = true;
    return row;
  }
  if (ext(path) == 'pcm') return row;
  String report;
  try {
    report = await ff(['-i', path], probe: true);
  } on PlatformException {
    if (!Platform.isAndroid) rethrow;
    report = '';
  }
  if (!report.contains('Audio:')) {
    if (Platform.isAndroid) {
      final info = await musicFolders.invokeMapMethod<String, dynamic>(
        'probeAudio',
        File(path).absolute.uri.toString(),
      );
      if (info != null) return {...row, ...info};
    }
    throw Exception('No readable audio stream');
  }
  final dur = RegExp(r'Duration: (\d+):(\d+):(\d+)').firstMatch(report);
  if (dur != null)
    row['length'] =
        int.parse(dur[1]!) * 3600 +
        int.parse(dur[2]!) * 60 +
        int.parse(dur[3]!);
  String last = '';
  for (final line in const LineSplitter().convert(report)) {
    final match = RegExp(r'^\s+([\w-]*)\s*:\s?(.*)').firstMatch(line);
    if (match == null) continue;
    final key = match[1]!.toLowerCase().split('-').first;
    if (key == 'lyrics' || (key.isEmpty && last == 'lyrics')) {
      row['lyrics'] = ((row['lyrics'] ?? '') + '\n' + match[2]).trim();
    } else if (fields.contains(key)) {
      row[key] = match[2]!.trim();
    }
    if (key.isNotEmpty) last = key;
  }
  if (report.contains('Video:')) {
    final cover = p.join(root, '${sha1.convert(utf8.encode(path))}.jpg');
    try {
      await ff(['-i', path, '-frames:v', '1', cover]);
      row['cover'] = cover;
    } catch (e) {
      row['artError'] = '$e';
    }
  }
  for (final name in ['cover.jpg', 'folder.jpg']) {
    final f = File(p.join(p.dirname(path), name));
    if (await f.exists()) row['cover'] ??= f.path;
  }
  return row;
}

String identity(String path) => sha256.convert(utf8.encode(path)).toString();
Future<String> fileId(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();

class FolderMonitor {
  FolderMonitor(this.changed);
  final void Function() changed;
  final _active = <String, StreamSubscription<FileSystemEvent>>{};
  Timer? _batch, _fallback;
  bool _closed = false;

  void watch(String path) {
    if (_closed || _active.containsKey(path)) return;
    // A disconnected drive or an overflowing OS event buffer can end a stream.
    // Reconcile periodically and reattach during the next scan.
    _fallback ??= Timer.periodic(const Duration(minutes: 1), (_) => changed());
    late final StreamSubscription<FileSystemEvent> sub;
    void ended() {
      if (_active[path] == sub) _active.remove(path);
    }

    sub = Directory(path)
        .watch(recursive: true)
        .listen(
          (event) {
            if (_closed || _active[path] != sub) return;
            _batch?.cancel();
            _batch = Timer(const Duration(milliseconds: 800), changed);
          },
          onDone: ended,
          onError: (Object _) => ended(),
          cancelOnError: true,
        );
    _active[path] = sub;
  }

  Future<void> remove(String path) async {
    await _active.remove(path)?.cancel();
    if (_active.isEmpty) {
      _fallback?.cancel();
      _fallback = null;
      _batch?.cancel();
    }
  }

  void dispose() {
    _closed = true;
    _batch?.cancel();
    _fallback?.cancel();
    for (final sub in _active.values.toList()) {
      sub.cancel();
    }
    _active.clear();
  }
}

Future<void> scanFolder(
  String folder,
  Store store,
  void Function(String) status,
) async {
  final port = ReceivePort();
  final send = port.sendPort;
  await Isolate.spawn((SendPort out) async {
    try {
      await for (final file in Directory(
        folder,
      ).list(recursive: true, followLinks: false)) {
        if (file is File &&
            '$audio als flp m3u m3u8 pls'.split(' ').contains(ext(file.path))) {
          final s = await file.stat();
          out.send([file.path, s.size, s.modified.millisecondsSinceEpoch]);
        }
      }
    } catch (e) {
      out.send('$e');
    } finally {
      out.send(null);
    }
  }, send);
  final known = {
    for (final id in store.keys('song:')) store.data[id]!['path']: id,
  };
  var count = 0;
  final playlists = <String>[];
  await for (final msg in port) {
    if (msg == null) {
      port.close();
      break;
    }
    if (msg is String) {
      port.close();
      throw FileSystemException(msg, folder);
    }
    final String path = msg[0];
    if (count++ % 20 == 0) status('Scanning $count · ${p.basename(folder)}');
    final key = known.remove(path);
    final old = store.data[key];
    if (old != null &&
        old['size'] == msg[1] &&
        old['modified'] == msg[2] &&
        old['error'] == null) {
      if (old['missing'] == true) await store.patch(key!, {'missing': false});
      continue;
    }
    try {
      if (['m3u', 'm3u8', 'pls'].contains(ext(path))) {
        playlists.add(path);
        continue;
      }
      final row = await inspect(path, store.root);
      final id = key ?? 'song:${await fileId(path)}';
      final prior = store.data[id];
      await store.put(id, {...row, 'added': prior?['added'] ?? row['added']});
    } catch (e) {
      await store.put(key ?? 'song:${identity(path)}', {
        'path': path,
        'error': '$e',
      });
    }
  }
  for (final file in playlists) {
    try {
      final stats = await File(file).stat();
      final key = 'playlistFile:$file';
      if (store.data[key]?['modified'] !=
          stats.modified.millisecondsSinceEpoch) {
        await importList(store, file);
        await store.put(key, {
          'modified': stats.modified.millisecondsSinceEpoch,
        });
      }
    } catch (e) {
      await store.put('song:${identity(file)}', {'path': file, 'error': '$e'});
    }
  }
  for (final e in known.entries) {
    final current = store.data[e.value];
    if (current?['path'] == e.key &&
        current?['missing'] != true &&
        p.isWithin(folder, e.key) &&
        !await File(e.key).exists())
      await store.patch(e.value, {'missing': true});
  }
}

Future<void> importList(Store db, String path) async {
  final entries = parseList(await File(path).readAsBytes(), path);
  final byPath = {for (final id in db.keys('song:')) db.data[id]!['path']: id};
  final ids = <String>[];
  for (final entry in entries) {
    final String file = entry['path'];
    var id = byPath[file];
    if (id == null) {
      final remote = RegExp('^https?://').hasMatch(file);
      final exists =
          !remote &&
          audio.split(' ').contains(ext(file)) &&
          await File(file).exists();
      id = 'song:${exists ? await fileId(file) : identity(file)}';
      await db.put(id, {
        ...entry,
        ...?db.data[id],
        'missing': !exists && !remote,
        'url': remote,
      });
    }
    if (db.data[id]?['missing'] == true &&
        audio.split(' ').contains(ext(file)) &&
        await File(file).exists()) {
      await db.patch(id, {'missing': false});
    }
    ids.add(id);
  }
  await db.patch('list:${stem(path)}', {'ids': ids});
}

Future<String> lyrics(RowData song, bool online) async {
  if (song['url'] == true) return '';
  if (song['lyrics'] != null) return song['lyrics'];
  for (final suffix in ['.lrc', '.txt']) {
    final f = File(p.setExtension(song['path'], suffix));
    if (await f.exists()) return f.readAsString();
  }
  if (!online) return '';
  final client = HttpClient()
    ..userAgent = '$appName/0.1 (Shivoham Labs music player)'
    ..connectionTimeout = const Duration(seconds: 10);
  try {
    for (final endpoint in ['get', 'search']) {
      final uri = Uri.https('lrclib.net', '/api/$endpoint', {
        'track_name': song['title'] ?? stem(song['path']),
        'artist_name': song['artist'] ?? '',
        if (endpoint == 'get') ...{
          'album_name': song['album'] ?? '',
          'duration': '${song["length"] ?? 0}',
        },
      });
      final r = await (await client.getUrl(uri)).close();
      final body = await utf8.decoder.bind(r).join();
      if (r.statusCode == 404) continue;
      if (r.statusCode != 200) throw Exception('LRCLIB ${r.statusCode}');
      final result = jsonDecode(body);
      final list = result is List ? result : [result];
      for (final key in ['syncedLyrics', 'plainLyrics']) {
        for (final item in list) {
          if (item[key] != null) return item[key];
        }
      }
    }
    return '';
  } finally {
    client.close();
  }
}
