import 'dart:convert';
import 'package:path/path.dart' as p;

const appName = 'Jugni';
const notice =
    "You are responsible for complying with YouTube’s Terms of Service and applicable copyright laws. Only download content you have the right to download.";
const audio = 'mp3 aac m4a ogg opus wma flac alac ape wv wav aiff aif pcm';
const fields = [
  'title',
  'artist',
  'album',
  'album_artist',
  'genre',
  'date',
  'track',
  'comment',
  'cover',
];
typedef RowData = Map<String, dynamic>;
String ext(String path) =>
    p.extension(path).toLowerCase().replaceFirst('.', '');
String stem(String path) => p.basenameWithoutExtension(path);
String safe(String name) {
  final result = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
      .trim()
      .replaceAll(RegExp(r'[ .]+$'), '');
  return result.isEmpty ? 'Untitled' : result;
}

String clean(String input, [String extra = '']) {
  var s = input.replaceAll(
    RegExp(
      r'^\s*\d{1,3}[\s._-]+|[\[(]\s*(?:official\s*(?:music\s*)?(?:video|audio)|hd|4k|lyrics?|lyric video)\s*[\])]|[|–-]\s*Topic$|VEVO|\b\S+\.(?:com|net|org|in)\b|_',
      caseSensitive: false,
    ),
    ' ',
  );
  for (final line in extra.split('\n').where((v) => v.isNotEmpty)) {
    s = s.replaceAll(
      line.startsWith('re:')
          ? RegExp(line.substring(3), caseSensitive: false)
          : RegExp(RegExp.escape(line), caseSensitive: false),
      ' ',
    );
  }
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String time(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}';
List<RowData> parseList(List<int> bytes, String path) {
  String content;
  try {
    content = utf8.decode(bytes);
  } on FormatException {
    content = latin1.decode(bytes);
  }
  final entries = <int, RowData>{};
  var info = <String, dynamic>{};
  for (final raw in const LineSplitter().convert(content)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (ext(path) == 'pls') {
      final match = RegExp(
        r'^(File|Title|Length)(\d+)=(.*)$',
        caseSensitive: false,
      ).firstMatch(line);
      if (match != null) {
        final row = entries.putIfAbsent(int.parse(match[2]!), () => {});
        final key = match[1]!.toLowerCase();
        row[key == 'file' ? 'path' : key] = key == 'length'
            ? int.tryParse(match[3]!)
            : match[3];
      }
    } else if (line.startsWith('#EXTINF:')) {
      final parts = line.substring(8).split(',');
      info = {
        'length': int.tryParse(parts.first),
        'title': parts.skip(1).join(','),
      };
    } else if (!line.startsWith('#')) {
      entries[entries.length] = {...info, 'path': line};
      info = {};
    }
  }
  return [
    for (final index in entries.keys.toList()..sort())
      if (entries[index]!['path'] != null) resolve(entries[index]!, path),
  ];
}

RowData resolve(RowData row, String path) {
  final String value = row['path'];
  if (!RegExp(
    r'^(https?://|[a-z]:[\\/]|/|\\\\)',
    caseSensitive: false,
  ).hasMatch(value)) {
    row['path'] = p.normalize(
      p.join(p.dirname(path), value.replaceAll('\\', p.separator)),
    );
  }
  return row;
}

String playlist(List<RowData> entries, bool pls) {
  final lines = [pls ? '[playlist]' : '#EXTM3U'];
  var i = 0;
  for (final row in entries) {
    i++;
    final path = row['path'].toString().replaceAll(RegExp(r'[\r\n]'), '');
    final title = (row['title'] ?? stem(path)).toString().replaceAll(
      RegExp(r'[\r\n]'),
      ' ',
    );
    final len = row['length'] ?? -1;
    lines.addAll(
      pls
          ? ['File$i=$path', 'Title$i=$title', 'Length$i=$len']
          : ['#EXTINF:$len,$title', path],
    );
  }
  if (pls) lines.addAll(['NumberOfEntries=$i', 'Version=2']);
  return '${lines.join("\n")}\n';
}

List<RowData> preview(RowData json) {
  final list = (json['entries'] as List?) ?? [json];
  return [
    for (var i = 0; i < list.length; i++)
      {
        ...?list[i] as RowData?,
        'index': list[i]?['playlist_index'] ?? i + 1,
        'selected': true,
        'image':
            list[i]?['thumbnail'] ??
            (list[i]?['thumbnails'] as List?)?.lastOrNull?['url'],
      },
  ];
}

double progress(String line) =>
    (double.tryParse(RegExp(r'([\d.]+)%').firstMatch(line)?[1] ?? '') ?? 0) /
    100;
bool newer(RowData a, RowData b) => a['ts'] == b['ts']
    ? a['device'].toString().compareTo(b['device'].toString()) > 0
    : a['ts'] > b['ts'];
double sleepGain(int? remaining) =>
    remaining == null ? 1 : (remaining / 10).clamp(0, 1).toDouble();
