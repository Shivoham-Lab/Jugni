import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart' as mobile;
import 'core.dart';

class Store {
  late final Database db;
  late final String root, device;
  final data = <String, RowData>{};
  final records = <String, RowData>{};
  Future<void> open() async {
    root = (await getApplicationSupportDirectory()).path;
    if (Platform.isWindows) sqfliteFfiInit();
    db =
        await (Platform.isWindows ? databaseFactoryFfi : mobile.databaseFactory)
            .openDatabase('$root/jugni.db');
    await db.execute(
      'CREATE TABLE IF NOT EXISTS items (id TEXT PRIMARY KEY, body TEXT NOT NULL)',
    );
    for (final r in await db.query('items')) {
      load(r['id'] as String, jsonDecode(r['body'] as String) as RowData);
    }
    device =
        data['local']?['device'] ??
        List.generate(16, (_) => Random.secure().nextInt(256)).join('-');
    await patch('local', {'device': device});
  }

  void load(String id, RowData record) {
    records[id] = record;
    if (record['value'] == null) {
      data.remove(id);
    } else {
      data[id] = record['value'];
    }
  }

  Future<void> put(String id, RowData? value, {RowData? remote}) async {
    final row =
        remote ??
        {
          'device': device,
          'ts': DateTime.now().microsecondsSinceEpoch,
          'value': value,
        };
    final payload = jsonEncode(row);
    final previous = records[id];
    load(id, row);
    try {
      await db.insert('items', {
        'id': id,
        'body': payload,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (_) {
      if (identical(records[id], row)) {
        if (previous == null) {
          records.remove(id);
          data.remove(id);
        } else {
          load(id, previous);
        }
      }
      rethrow;
    }
  }

  Future<void> patch(String id, RowData values) =>
      put(id, {...?data[id], ...values});
  Iterable<String> keys(String prefix) =>
      data.keys.where((id) => id.startsWith(prefix));
  RowData get prefs => data['settings'] ?? {};
  RowData get local => data['local']!;
  // Device-only visibility survives rescans without rewriting synced playlists.
  bool excluded(String id) {
    final options = data['local'];
    if (options == null) return false;
    if (options['removedSongs']?[id] == true) return true;
    final List? removed = options['removedFolders'];
    if (removed == null || removed.isEmpty) return false;
    final row = data[id];
    final path = row?['path'];
    if (row?['tree'] != null) return removed.contains(row!['tree']);
    if (path is! String || row?['url'] == true) return false;
    bool matches(dynamic dir) =>
        !dir.startsWith('content://') && p.isWithin(dir, path);
    return removed.any(matches) &&
        !(options['folders'] as List? ?? []).any(matches);
  }

  Future<void> forgetFolder(String dir) => patch('local', {
    'folders': List<String>.from(local['folders'] ?? [])..remove(dir),
    'mirror': List<String>.from(local['mirror'] ?? [])..remove(dir),
    'removedFolders': {
      ...List<String>.from(local['removedFolders'] ?? []),
      dir,
    }.toList(),
  });

  List<String> visibleList(String key) => list(key)..removeWhere(excluded);
  List<String> list(String key) => List<String>.from(data[key]?['ids'] ?? []);
  Map<String, RowData> export({bool backup = false}) => Map.fromEntries(
    records.entries.where(
      (e) =>
          backup ||
          [
            'settings',
            'like',
            'list',
            'smart',
            'mix',
            'edit',
            'play',
            'recipe',
            'words',
            'cloud',
          ].contains(e.key.split(':').first),
    ),
  );
  Future<void> merge(RowData incoming, {bool backup = false}) async {
    for (final e in incoming.entries) {
      if (!backup &&
          ![
            'settings',
            'like',
            'list',
            'smart',
            'mix',
            'edit',
            'play',
            'recipe',
            'words',
            'cloud',
          ].contains(e.key.split(':').first))
        continue;
      if (backup || records[e.key] == null || newer(e.value, records[e.key]!))
        await put(e.key, null, remote: e.value);
    }
  }
}
