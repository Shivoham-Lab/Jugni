import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:jugni/core.dart';
import 'package:jugni/importer.dart';
import 'package:jugni/store.dart';
import 'package:path/path.dart' as p;

class _Store extends Store {
  @override
  Future<void> put(String id, RowData? value, {RowData? remote}) async {
    data[id] = value!;
  }
}

class _LocalImport extends Importer {
  _LocalImport(super.db, super.changed);

  @override
  Future<String> run(String url, List<String> flags) async {
    if (flags.contains('-J')) {
      return jsonEncode({
        'title': 'Mix',
        'entries': [
          {'id': 'one', 'title': 'First'},
          null,
          {'id': 'two', 'title': 'Second'},
        ],
      });
    }
    final path = flags.last.replaceAll('%(ext)s', 'pcm');
    await File(path).writeAsBytes([0, 0, 1, 1]);
    return path;
  }
}

void main() {
  late Directory root;
  late _Store store;
  late _LocalImport imp;
  final added = <String>[];
  Future<void> download() => imp.download(root.path, (id) async {
    added.add(id);
  });
  setUp(() async {
    added.clear();
    root = await Directory.systemTemp.createTemp('jugni-import-');
    addTearDown(() => root.delete(recursive: true));
    store = _Store()..root = root.path;
    imp = _LocalImport(store, () {});
    await imp.fetch('https://youtube.com/playlist?list=mix');
  });

  test('bulk selection and one chosen video save only the file', () async {
    imp.selectAll(false);
    expect(imp.selectedRows, isEmpty);
    await download();
    expect(root.listSync(), isEmpty);
    imp.selectAll(true);
    expect(imp.selectedRows.length, 3);
    imp.selectAll(false);
    imp.rows.last['selected'] = true;
    await download();
    expect(added, ['song:youtube-two']);
    expect(root.listSync().single.path, p.join(root.path, 'Second.pcm'));
    expect(store.keys('list:'), isEmpty);
  });

  test('files only skips both playlist outputs for this preview', () async {
    imp.createPlaylist = false;
    await download();
    expect(added, ['song:youtube-one', 'song:youtube-two']);
    expect(store.keys('list:'), isEmpty);
    expect(store.keys('song:'), hasLength(2));
    final file = File(p.join(root.path, 'Mix', 'Mix.m3u8'));
    expect(file.existsSync(), isFalse);
    await imp.fetch('https://youtube.com/playlist?list=again');
    expect(imp.createPlaylist, isTrue);
    await download();
    expect(store.list('list:Mix'), hasLength(3));
    expect(file.existsSync(), isTrue);
  });

  test('direct video leaves a same-name playlist untouched', () async {
    imp.rows = preview({'id': 'one', 'title': 'First'});
    store.data['list:Mix'] = {
      'ids': ['old'],
    };
    await download();
    expect(store.list('list:Mix'), ['old']);
    expect(root.listSync().single.path, p.join(root.path, 'First.pcm'));
  });

  test(
    'one successful file creates no list until a second is available',
    () async {
      imp.rows.last['selected'] = false;
      await download();
      expect(store.keys('list:'), isEmpty);
      final file = File(p.join(root.path, 'Mix', 'Mix.m3u8'));
      expect(file.existsSync(), isFalse);
      imp.selectAll(true);
      await download();
      final ids = store.list('list:Mix');
      expect(ids.first, 'song:youtube-one');
      expect(store.data[ids[1]]!['missing'], true);
      expect(ids.last, 'song:youtube-two');
      expect(file.existsSync(), isTrue);
      expect(added, ['song:youtube-one', 'song:youtube-two']);
    },
  );
}
