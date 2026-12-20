import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'core.dart';
import 'media.dart';
import 'store.dart';

class Importer {
  Importer(this.db, this.changed) {
    if (Platform.isAndroid)
      native.setMethodCallHandler((call) async {
        if (call.method == 'progress') line(call.arguments);
      });
  }
  final Store db;
  final void Function() changed;
  Process? task;
  String status = '', name = '', source = '';
  List<RowData> rows = [];
  bool busy = false, paused = false, cancelled = false;
  bool createPlaylist = true;
  Iterable<RowData> get selectedRows =>
      rows.where((r) => r['selected'] == true);

  void selectAll(bool selected) {
    if (busy) return;
    for (final row in rows) {
      row['selected'] = selected;
    }
    changed();
  }

  RowData? current;
  String get exe {
    final update = p.join(db.root, 'yt-dlp.exe');
    return File(update).existsSync() ? update : p.join(bin, 'yt-dlp.exe');
  }

  Future<void> update({bool automatic = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (automatic && now - (db.local['checked'] ?? 0) < 86400000) return;
    await db.patch('local', {'checked': now});
    String? version;
    if (Platform.isAndroid) {
      version = await native.invokeMethod<String>('update');
    } else {
      const base = 'https://github.com/yt-dlp/yt-dlp/releases/latest/download';
      final sums = await http.read(Uri.parse('$base/SHA2-256SUMS'));
      final digest = sums
          .split('\n')
          .firstWhere((line) => line.trim().endsWith(' yt-dlp.exe'))
          .split(' ')
          .first;
      if (db.local['digest'] != digest || !File(exe).existsSync()) {
        final bytes = await http.readBytes(Uri.parse('$base/yt-dlp.exe'));
        if (sha256.convert(bytes).toString() != digest)
          throw Exception('Update checksum mismatch');
        final temp = await File(
          '${db.root}/update.tmp',
        ).writeAsBytes(bytes, flush: true);
        await temp.rename('${db.root}/yt-dlp.exe');
        await db.patch('local', {'digest': digest});
      }
      version = (await Process.run(exe, [
        '--version',
      ])).stdout.toString().trim();
    }
    await db.patch('local', {'version': version});
    changed();
  }

  void line(String text) {
    if (text.contains('%')) {
      current?['progress'] = progress(text);
      status = text;
      changed();
    }
  }

  Future<String> run(String url, List<String> flags) async {
    final args = [
      '--ignore-config',
      '--no-color',
      ...flags,
      if (db.local['cookies'] != null) ...[
        '--cookies',
        db.local['cookies'] as String,
      ],
    ];
    if (Platform.isAndroid)
      return (await native.invokeMethod<String>('yt', {
        'url': url,
        'args': args,
      }))!;
    task = await Process.start(exe, [
      ...args,
      '--ffmpeg-location',
      bin,
      '--',
      url,
    ]);
    final errors = task!.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final output = StringBuffer();
    await for (final s
        in task!.stdout
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter())) {
      line(s);
      output.writeln(s);
    }
    final message = await errors;
    if (await task!.exitCode != 0)
      throw Exception(
        message.split('\n').where((s) => s.contains('ERROR')).lastOrNull ??
            'Download failed. Try Update yt-dlp.',
      );
    return output.toString();
  }

  Future<void> fetch(String url) async {
    final uri = Uri.parse(url.trim());
    if (uri.scheme != 'https' ||
        !(uri.host == 'youtu.be' ||
            uri.host == 'youtube.com' ||
            uri.host.endsWith('.youtube.com')))
      throw Exception('Enter a YouTube HTTPS link');
    busy = true;
    status = 'Loading preview…';
    changed();
    try {
      final json =
          jsonDecode(await run(uri.toString(), ['--flat-playlist', '-J']))
              as RowData;
      rows = preview(json);
      source = uri.toString();
      createPlaylist = true;
      paused = cancelled = false;
      name = safe(json['title'] ?? 'Downloads');
      status = '${rows.length} tracks';
    } finally {
      busy = false;
      changed();
    }
  }

  void interrupt(bool pause) {
    paused = pause;
    cancelled = !pause;
    if (Platform.isAndroid) {
      native.invokeMethod<void>('cancel');
    } else {
      task?.kill();
    }
    changed();
  }

  Future<void> download(
    String root,
    Future<void> Function(String) added,
  ) async {
    final selected = selectedRows.toList();
    if (selected.isEmpty || busy) return;
    busy = true;
    paused = cancelled = false;
    changed();
    try {
      final prefs = db.prefs;
      final multiple = selected.length > 1;
      final dir = await Directory(
        multiple && prefs['subfolder'] != false ? p.join(root, name) : root,
      ).create(recursive: true);
      final ids = [
        for (final entry in selected)
          'song:youtube-${entry["id"] ?? identity("$name-${entry["index"]}")}',
      ];
      final available = <String>{};
      for (var i = 0; i < ids.length && !paused && !cancelled; i++) {
        final id = ids[i], entry = selected[i];
        current = entry;
        final existing = db.data[id]?['path'] as String?;
        if (existing != null && await File(existing).exists()) {
          available.add(id);
          entry.remove('error');
          entry['progress'] = 1.0;
          continue;
        }
        try {
          final video = entry['id'];
          if (video == null || !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(video))
            throw Exception('Unavailable');
          final title = safe(
            prefs['clean'] == false
                ? entry['title']
                : clean(entry['title'] ?? 'Untitled'),
          );
          final artist = safe(
            entry['uploader'] ?? entry['channel'] ?? 'Unknown artist',
          );
          final prefix = switch (prefs['template']) {
            'Artist - Title' => '$artist - ',
            'Title' => '',
            _ =>
              multiple ? '${entry["index"].toString().padLeft(3, "0")} - ' : '',
          };
          final base = p.join(dir.path, '$prefix$title');
          final collision = audio
              .split(' ')
              .any((suffix) => File('$base.$suffix').existsSync());
          final output = (collision ? '$base [$video]' : base).replaceAll(
            '%',
            '%%',
          );
          final fmt = prefs['format'] ?? 'best';
          final result = await run('https://www.youtube.com/watch?v=$video', [
            '--no-playlist',
            '-f',
            'bestaudio/best',
            '-x',
            '--audio-format',
            fmt,
            '--audio-quality',
            '${prefs["quality"] ?? 192}K',
            '--embed-metadata',
            if (fmt != 'wav') '--embed-thumbnail',
            '--no-overwrites',
            '--newline',
            '--progress',
            '--progress-template',
            'download:%(progress._percent_str)s %(progress._speed_str)s ETA %(progress._eta_str)s',
            '-N',
            '${prefs["fragments"] ?? 2}',
            '--retries',
            '${prefs["retries"] ?? 3}',
            if ((prefs['limit'] ?? '') != '') ...[
              '-r',
              prefs['limit'] as String,
            ],
            if (prefs['captions'] == true) ...[
              '--write-subs',
              '--convert-subs',
              'srt',
            ],
            '--replace-in-metadata',
            'title',
            r'(?s)^.*$',
            title,
            '--parse-metadata',
            '${entry["index"]}:%(track_number)s',
            '--parse-metadata',
            '%(album|${name.replaceAll("%", "%%").replaceAll(")", "]")})s:%(album)s',
            '--parse-metadata',
            '%(artist,uploader)s:%(artist)s',
            '--print',
            'after_move:filepath',
            '-o',
            '$output.%(ext)s',
          ]);
          final path = result.trim().split('\n').last.trim();
          if (!p.isWithin(dir.path, path) || !await File(path).exists())
            throw Exception('No audio output');
          final info = await inspect(path, db.root);
          await db.put(id, {
            ...info,
            'title': title,
            'artist': info['artist'] ?? artist,
            'album': info['album'] ?? name,
            'track': '${entry["index"]}',
            'downloaded': true,
          });
          available.add(id);
          entry['progress'] = 1.0;
          entry.remove('error');
          changed();
          try {
            await added(id);
          } catch (e) {
            entry['error'] = 'Saved · metadata lookup failed: $e';
          }
        } catch (e) {
          entry['error'] = paused
              ? 'Paused'
              : cancelled
              ? 'Cancelled'
              : '$e · Try Update yt-dlp';
        }
        changed();
      }
      // Keep missing positions for retries, but never make a one-file playlist.
      if (createPlaylist && available.length > 1) {
        for (final (i, id) in ids.indexed) {
          if (db.data[id] != null) continue;
          final entry = selected[i];
          await db.put(id, {
            'path': p.join(
              dir.path,
              '${entry["index"]} - ${safe(entry["title"] ?? "Unavailable")}.missing',
            ),
            'missing': true,
            'title': entry['title'],
          });
        }
        await db.put('list:$name', {'ids': ids, 'url': source});
        final file = File(p.join(dir.path, '$name.m3u8'));
        final tmp = await File('${file.path}.tmp').writeAsString(
          playlist([for (final id in ids) db.data[id]!], false),
          flush: true,
        );
        await tmp.rename(file.path);
      }
      status = paused
          ? 'Paused'
          : cancelled
          ? 'Cancelled'
          : 'Finished · ${selected.where((e) => e["error"] != null).length} failed';
    } finally {
      busy = false;
      current = null;
      changed();
    }
  }
}
