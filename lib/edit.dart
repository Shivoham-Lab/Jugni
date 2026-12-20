import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;
import 'core.dart';
import 'media.dart';
import 'store.dart';

const actions = [
  'Remove junk',
  'Title Case',
  'lowercase',
  'UPPERCASE',
  'Sentence case',
  'Clear',
  'Replace',
  'Swap artist and title',
  'Split featured artists',
  'From filename',
  'Fill missing',
  'Normalize',
  'Apply cover',
  'Hide',
  'Rename',
];
RowData transform(RowData s, RowData rule) {
  final file = stem(s['display'] ?? s['path']);
  final String title = s['title'] ?? file, artist = s['artist'] ?? '';
  final String find = rule['find'] ?? '', value = rule['value'] ?? '';
  final operation = rule['tool'];
  switch (operation) {
    case 'Hide':
      return {'hidden': true};
    case 'Apply cover':
      return {'cover': value};
    case 'Swap artist and title':
      return {'artist': title, 'title': artist};
    case 'Split featured artists':
      final parts = title.split(
        RegExp(r'\s*[\[(]?(?:feat\.?|ft\.)\s+', caseSensitive: false),
      );
      final names = artist.split(RegExp(r'\s*(?:,|&| feat\. )\s*'));
      return {
        'title': parts.first,
        'artist': names.first,
        'featured': [
          ...names.skip(1),
          ...parts.skip(1),
        ].join(', ').replaceAll(RegExp(r'[\])]$'), ''),
      };
    case 'Rename':
      final name = (value.isEmpty ? '{artist} - {title}' : value)
          .replaceAll('{artist}', artist)
          .replaceAll('{title}', title)
          .replaceAll('{album}', s['album'] ?? '')
          .replaceAll('{track}', s['track'] ?? '');
      return {
        'path': p.join(
          p.dirname(s['path']),
          '${safe(name)}${p.extension(s["path"])}',
        ),
      };
    case 'From filename':
    case 'Fill missing':
      final pattern = find.isEmpty ? '%artist% - %title%' : find;
      final regex = RegExp(
        '^${RegExp.escape(pattern).replaceAll("%artist%", "(?<artist>.+?)").replaceAll("%title%", "(?<title>.+)").replaceAll("%track%", r"(?<track>\d+)")}${r"$"}',
      );
      final m = regex.firstMatch(file);
      final folder = p.dirname(s['display'] ?? s['path']);
      final result = <String, dynamic>{
        'title': clean(file),
        'artist': p.basename(p.dirname(folder)),
        'album': p.basename(folder),
        if (m != null)
          for (final key in m.groupNames) key: m.namedGroup(key),
      };
      if (result['artist'].toString().contains(RegExp(r'^\d+$'))) {
        result['track'] = result.remove('artist');
      }
      if (operation == 'Fill missing')
        result.removeWhere((k, _) => '${s[k] ?? ""}'.isNotEmpty);
      return result;
  }
  final changes = <String, dynamic>{};
  for (final key in rule['fields'] ?? ['title']) {
    final String text = '${s[key] ?? (key == "title" ? title : "")}';
    changes[key] = switch (operation) {
      'Clear' => null,
      'Replace' => find.isEmpty ? text : text.replaceAll(find, value),
      'Title Case' => text.toLowerCase().replaceAllMapped(
        RegExp(r'\b\w'),
        (m) => m[0]!.toUpperCase(),
      ),
      'lowercase' => text.toLowerCase(),
      'UPPERCASE' => text.toUpperCase(),
      'Sentence case' =>
        text.isEmpty
            ? ''
            : text[0].toUpperCase() + text.substring(1).toLowerCase(),
      'Normalize' => normalize(text),
      _ => clean(text, find),
    };
  }
  return changes;
}

String normalize(String text) {
  try {
    return utf8.decode(latin1.encode(text));
  } on FormatException {
    return text;
  } on ArgumentError {
    return text;
  }
}

Future<void> applyChanges(
  Store store,
  Map<String, RowData> changes,
  bool disk,
) async {
  final undo = <RowData>[];
  for (final item in changes.entries) {
    final id = item.key;
    final before = store.data[id]!;
    final String path = before['path'];
    final patch = item.value;
    final edit = store.data['edit:$id'];
    final log = <String, dynamic>{'id': id, 'edit': edit, 'before': before};
    if (disk) {
      if (before['tree'] != null) {
        throw Exception(
          'This Android folder is read-only. Use display changes instead.',
        );
      }
      if (before['url'] == true ||
          before['missing'] == true ||
          before['project'] == true)
        throw Exception('Cannot edit $path');
      if (patch['path'] != null) {
        final target = File(patch['path']);
        if (await target.exists())
          throw Exception('Name already exists · ${target.path}');
        await File(path).rename(target.path);
        log['renamed'] = target.path;
      } else {
        final tmp =
            '$path.${DateTime.now().microsecondsSinceEpoch}.jugni${p.extension(path)}';
        final backup = '$path.${DateTime.now().microsecondsSinceEpoch}.bak';
        final cover = patch['cover'];
        if (cover != null &&
            (!['png', 'jpg', 'jpeg'].contains(ext(cover)) ||
                !await File(cover).exists()))
          throw Exception('Select a local JPG or PNG file');
        await ff([
          '-i',
          path,
          if (cover != null) ...['-i', cover],
          '-map',
          '0:a',
          if (!patch.containsKey('cover')) ...['-map', '0:v?'],
          if (cover != null) ...[
            '-map',
            '1:v',
            '-disposition:v:0',
            'attached_pic',
          ],
          '-c',
          'copy',
          for (final e in patch.entries)
            if (e.key != 'cover') ...['-metadata', '${e.key}=${e.value ?? ""}'],
          tmp,
        ]);
        await File(path).rename(backup);
        try {
          await File(tmp).rename(path);
        } catch (_) {
          await File(backup).rename(path);
          rethrow;
        }
        log['backup'] = backup;
      }
      await store.patch(id, patch);
      final remaining = {...?edit}..removeWhere((k, _) => patch.containsKey(k));
      await store.put('edit:$id', remaining);
    } else {
      await store.patch('edit:$id', patch);
    }
    undo.add(log);
    if (undo.length == changes.length || undo.length % 50 == 0 || disk)
      await store.put('undo', {
        'steps': [...undo],
      });
  }
}

Future<void> undoLast(Store db) async {
  for (final row in (db.data['undo']?['steps'] as List? ?? []).reversed) {
    final String id = row['id'], path = row['before']['path'];
    if (row['renamed'] != null) {
      if (await File(path).exists())
        throw Exception('Original path is occupied');
      await File(row['renamed']).rename(path);
    }
    if (row['backup'] != null) await File(row['backup']).rename(path);
    if (row['renamed'] != null || row['backup'] != null)
      await db.put(id, row['before']);
    await db.put('edit:$id', row['edit']);
  }
  await db.put('undo', null);
}

Future<String> waveform(String file, String root) async {
  final out = '$root/${identity(file)}.png';
  if (!await File(out).exists())
    await ff([
      '-i',
      file,
      '-filter_complex',
      'aformat=channel_layouts=mono,showwavespic=s=800x90:colors=0xef8562',
      '-frames:v',
      '1',
      out,
    ]);
  return out;
}

Future<void> render(
  List<RowData> clips,
  List<String> paths,
  String output,
  bool layer,
  double overlap,
) async {
  if (clips.length < 2) throw Exception('Choose at least two tracks');
  final filters = <String>[];
  double previous = 0;
  for (var i = 0; i < clips.length; i++) {
    final c = clips[i];
    final double length = (c['end'] - c['start']).toDouble();
    if (length <= 0) throw Exception('End must follow start');
    filters.add(
      '[$i:a]atrim=start=${c["start"]}:end=${c["end"]},asetpts=PTS-STARTPTS,aresample=44100,aformat=channel_layouts=stereo,volume=${c["volume"]},afade=t=in:d=${c["in"]},afade=t=out:st=${max(0, length - c["out"])}:d=${c["out"]}[a$i]',
    );
    if (i > 0) {
      final blend = layer
          ? 'amix=inputs=2:duration=longest'
          : overlap <= 0
          ? 'concat=n=2:v=0:a=1'
          : 'acrossfade=d=${min(overlap, min(previous, length) / 2)}';
      filters.add('[${i == 1 ? "a0" : "b${i - 1}"}][a$i]$blend[b$i]');
    }
    previous = length;
  }
  await ff([
    for (final path in paths) ...['-i', path],
    '-filter_complex',
    filters.join(';'),
    '-map',
    '[b${clips.length - 1}]',
    output,
  ]);
}
