import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jugni/core.dart';
import 'package:jugni/media.dart';
import 'package:jugni/store.dart';

class _Library extends Store {
  @override
  Future<void> put(String id, RowData? value, {RowData? remote}) async {
    data[id] = value!;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const tree =
      'content://com.android.externalstorage.documents/tree/primary%3AMy%20Songs';
  const primary = 'com.android.externalstorage.documents:primary:';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Library store;
  late List<RowData> entries;
  var reads = 0;
  RowData document(String file, {String mime = 'application/octet-stream'}) => {
    'path': '$tree/document/${Uri.encodeComponent("primary:My Songs/$file")}',
    'display': 'My Songs/$file',
    'document': '${primary}My Songs/$file',
    'mime': mime,
    'modified': 123,
    'size': 12345,
  };
  setUp(() {
    store = _Library();
    reads = 0;
    entries = [
      document('Disc 1/Song #1.MP3'),
      document('गीत.flac'),
      document('cover.jpg', mime: 'image/jpeg'),
      document('list.m3u8', mime: 'audio/x-mpegurl'),
      document('no_extension', mime: 'audio/ogg'),
    ];
    messenger.setMockMethodCallHandler(musicFolders, (call) async {
      if (call.method == 'list') {
        expect(call.arguments, tree);
        return entries;
      }
      expect(call.method, 'tags');
      reads++;
      if (call.arguments == entries.first['path']) {
        return {'title': 'Tagged', 'length': 42, 'artist': 'Test'};
      }
      throw PlatformException(code: 'bad_tags');
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(musicFolders, null));

  test('nested tracks, Unicode and unreadable tags stay playable', () async {
    expect(folderLabel(tree), 'My Songs');
    expect(await scanTree(tree, store, (_) {}), 3);
    expect(store.data.values.map((e) => e['title']), [
      'Tagged',
      'गीत',
      'no_extension',
    ]);
    expect(store.data.values.first['path'], entries.first['path']);
    expect(store.data.values.first['length'], 42);
    expect(store.data.values.every((e) => e['error'] == null), isTrue);
    await scanTree(tree, store, (_) {});
    expect(reads, 3);
    expect(store.data.length, 3);
  });
  test('old failed index recovers without losing track identity', () async {
    store.data['song:old'] = {
      'path': '/storage/emulated/0/My Songs/Disc 1/Song #1.MP3',
      'error': 'probe',
    };
    await scanTree(tree, store, (_) {});
    expect(store.data['song:old']!['title'], 'Tagged');
    expect(store.data['song:old']!['error'], isNull);
    final removed = entries.removeAt(0);
    await scanTree(tree, store, (_) {});
    expect(store.data['song:old']!['missing'], isTrue);
    entries.insert(0, removed);
    await scanTree(tree, store, (_) {});
    expect(store.data['song:old']!['missing'], isNull);
    expect(store.data.length, 3);
  });
  test('repeated changes only read tags for new or changed audio', () async {
    await scanTree(tree, store, (_) {});
    final removed = entries.removeAt(1);
    entries.add(document('New folder/Live.m4a'));
    await scanTree(tree, store, (_) {});
    final active = store.data.values.where((row) => row['missing'] != true);
    expect(active.map((row) => row['title']), [
      'Tagged',
      'no_extension',
      'Live',
    ]);
    expect(reads, 4);
    await scanTree(tree, store, (_) {});
    expect(reads, 4);
    entries.add(removed);
    await scanTree(tree, store, (_) {});
    expect(active, hasLength(4));
    expect(store.data, hasLength(4));
    expect(reads, 5);
  });

  test('stopping a folder during a scan prevents late additions', () async {
    var active = true;
    messenger.setMockMethodCallHandler(musicFolders, (call) async {
      if (call.method == 'list') return entries;
      active = false;
      return {'title': 'No longer selected'};
    });
    await scanTree(tree, store, (_) {}, active: () => active);
    expect(store.data, isEmpty);
  });

  test('lost permission does not erase the library', () async {
    await scanTree(tree, store, (_) {});
    messenger.setMockMethodCallHandler(
      musicFolders,
      (_) async => throw PlatformException(code: 'denied'),
    );
    await expectLater(
      scanTree(tree, store, (_) {}),
      throwsA(isA<PlatformException>()),
    );
    expect(store.data.values.every((e) => e['missing'] != true), isTrue);
  });
}
