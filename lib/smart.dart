import 'core.dart';

const textFields = ['Artist', 'Album', 'Genre', 'Title', 'Folder', 'Format'];
const numberFields = [
  'Plays',
  'Days since added',
  'Days since played',
  'Seconds',
  'Year',
];
const flagFields = ['Favorite', 'Downloaded', 'Played', 'Offline copy'];
const sortFields = ['Title', 'Artist', 'Album', ...numberFields];
List<String> operatorsFor(String field) => textFields.contains(field)
    ? ['contains', 'equals', 'starts with', 'excludes']
    : numberFields.contains(field)
    ? ['at least', 'at most', 'equals', 'above', 'below']
    : ['yes', 'no'];

bool validRule(RowData r) {
  final field = r['field'];
  if (![...textFields, ...numberFields, ...flagFields].contains(field) ||
      !operatorsFor(field).contains(r['op']))
    return false;
  final value = '${r['value'] ?? ''}'.trim();
  if (numberFields.contains(field)) return (int.tryParse(value) ?? -1) >= 0;
  return flagFields.contains(field) || value.isNotEmpty;
}

List<String> smartMatches(
  RowData config,
  Iterable<String> ids,
  RowData Function(String) song,
  Map<String, RowData> data, {
  DateTime? now,
}) {
  final rules = List<RowData>.from(config['rules']);
  if (rules.isEmpty || !rules.every(validRule)) return [];
  final plays = <String, int>{}, last = <String, int>{};
  for (final e in data.entries) {
    if (!e.key.startsWith('play:')) continue;
    final id = e.value['id'];
    if (id is! String) continue;
    plays[id] = (plays[id] ?? 0) + 1;
    final stamp = int.tryParse(e.key.split(':')[1]) ?? 0;
    if (stamp > (last[id] ?? 0)) last[id] = stamp;
  }
  final today = (now ?? DateTime.now()).millisecondsSinceEpoch;
  int? days(int? ms) => ms == null
      ? null
      : ((today - ms) ~/ Duration.millisecondsPerDay).clamp(0, 999999);
  final matches = <String, dynamic>{};
  for (final id in ids) {
    final s = song(id);
    final path = '${s['display'] ?? s['path'] ?? ''}';
    dynamic read(String field) => switch (field) {
      'Plays' => plays[id] ?? 0,
      'Days since added' => days(s['added']),
      'Days since played' => days(last[id] == null ? null : last[id]! ~/ 1000),
      'Seconds' => s['length'],
      'Year' => int.tryParse('${s['year'] ?? s['date']}'.split('-').first),
      'Favorite' => data.containsKey('like:$id'),
      'Downloaded' => s['downloaded'] == true,
      'Offline copy' => s['offline'] == true,
      'Played' => plays.containsKey(id),
      'Folder' => path.replaceAll('\\', '/').split('/')..removeLast(),
      'Format' => ext(path),
      _ => s[field.toLowerCase()] ?? '',
    };
    bool test(RowData r) {
      final v = read(r['field']);
      if (v == null) return false;
      final op = r['op'];
      if (v is bool) return v == (op == 'yes');
      final value = '${r['value']}'.trim().toLowerCase();
      if (v is num) {
        final n = int.parse(value);
        return switch (op) {
          'at least' => v >= n,
          'at most' => v <= n,
          'above' => v > n,
          'below' => v < n,
          _ => v == n,
        };
      }
      final text = (v is List ? v.join('/') : '$v').toLowerCase();
      return switch (op) {
        'contains' => text.contains(value),
        'excludes' => !text.contains(value),
        'starts with' => text.startsWith(value),
        _ => text == value,
      };
    }

    if (config['any'] == true ? rules.any(test) : rules.every(test)) {
      final v = read(config['sort'] ?? 'Title');
      matches[id] = v is String ? v.toLowerCase() : v;
    }
  }
  final sorted = matches.keys.toList()
    ..sort((a, b) {
      final x = matches[a], y = matches[b];
      if (x == null && y != null) return 1;
      if (y == null && x != null) return -1;
      final int c = x == null ? 0 : x.compareTo(y);
      return c == 0
          ? a.compareTo(b)
          : config['desc'] == true
          ? -c
          : c;
    });
  final int limit = config['limit'] ?? 0;
  return limit > 0 ? sorted.take(limit).toList() : sorted;
}
