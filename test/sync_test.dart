import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:jugni/media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jugni/core.dart';
import 'package:jugni/envelope.dart';
import 'package:jugni/store.dart';
import 'package:jugni/sync.dart';

class Memory extends Store {
  Memory() {
    data['local'] = {};
  }
  @override
  Future<void> put(String id, RowData? value, {RowData? remote}) async {
    load(id, remote ?? {'value': value, 'device': 'test', 'ts': 1});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Selected Android trees upload audio without leaking document grants',
    () async {
      final dir = await Directory.systemTemp.createTemp('jugni-tree');
      addTearDown(() => dir.delete(recursive: true));
      final stage = await File(
        '${dir.path}/temp.audio',
      ).writeAsBytes([1, 2, 3]);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(musicFolders, (call) async {
        expect(call.method, 'stage');
        expect(call.arguments, 'content://private/one');
        return stage.path;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(musicFolders, null));
      final store = Memory();
      await store.patch('local', {
        'mirror': ['content://private'],
      });
      for (final name in ['private', 'other']) {
        await store.put('song:$name', {
          'tree': 'content://$name',
          'path': 'content://$name/one',
          'document': 'sensitive',
          'display': 'Songs/Mix.ogg',
          'modified': 1,
          'size': 3,
        });
      }
      final remote = Remote({
        'type': 'WebDAV',
        'Endpoint': 'https://example.org',
        'Prefix': 'music',
        'Username / access key': 'user',
        'Password / secret key': 'password',
      });
      await http.runWithClient(
        () => remote.sync(store),
        () => MockClient((r) async {
          if (r.method == 'GET') return http.Response('', 404);
          if (r.url.path.endsWith('library.json')) {
            expect(r.body, isNot(contains('content://')));
            expect(r.body, isNot(contains('sensitive')));
          }
          return http.Response('', 200);
        }),
      );
      expect(store.data['cloud:song:private']!['path'], 'Mix.ogg');
      expect(store.data['cloud:song:other'], isNull);
      expect(await stage.exists(), isFalse);
    },
  );
  test('encrypted state round trip', () async {
    final bytes = utf8.encode('music');
    final encrypted = await seal('library.json', bytes, 'test only passphrase');
    expect(encrypted, isNot(bytes));
    expect(
      await unseal('library.json', encrypted, 'test only passphrase'),
      bytes,
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
  for (final type in ['WebDAV', 'S3']) {
    test(
      '$type resumes both directions, verifies contents and cleans replaced parts',
      () async {
        final folder = await Directory.systemTemp.createTemp('jugni-parts');
        addTearDown(() => folder.delete(recursive: true));
        final file = await File(
          '${folder.path}/sound.mp3',
        ).writeAsBytes(Uint8List(chunkSize + 7)..last = 55);
        final hash = await fileId(file.path);
        final a = Memory(), b = Memory()..root = folder.path;
        await a.patch('local', {
          'mirror': [folder.path],
        });
        await a.put('song:one', {
          'modified': 1,
          'path': file.path,
          'size': chunkSize + 7,
        });
        await a.put('smart:Daily', {
          'rules': [
            {'field': 'Played', 'op': 'yes'},
          ],
        });
        final objects = <String, List<int>>{};
        final requests = <String>[];
        var fail = 'PUT';
        final remote = Remote({
          'type': type,
          'Endpoint': 'https://example.org',
          'Bucket': 'test',
          'Prefix': 'music',
          'Region': 'auto',
          'Username / access key': 'user',
          'Password / secret key': 'password',
        });
        await http.runWithClient(
          () async {
            await expectLater(remote.sync(a), throwsException);
            expect(objects.containsKey('library.json'), isFalse);
            fail = 'GET';
            await remote.sync(a);
            await remote.sync(b);
            expect(b.data['smart:Daily'], a.data['smart:Daily']);
            expect(requests.where((s) => s == 'PUT $hash.part0'), hasLength(1));
            await expectLater(remote.offline(b, 'song:one'), throwsException);
            expect(b.data['song:one'], isNull);
            fail = '';
            await remote.offline(b, 'song:one');
            expect(await fileId(b.data['song:one']!['path']), hash);
            expect(requests.where((s) => s == 'GET $hash.part0'), hasLength(1));
            await file.writeAsBytes([1, 2, 3]);
            await a.patch('song:one', {'modified': 2, 'size': 3});
            await remote.sync(a);
            expect(remote.pending(a), hasLength(2));
            expect(await remote.cleanup(a), 2);
            expect(
              objects.keys,
              unorderedEquals(['library.json', await fileId(file.path)]),
            );
            objects[await fileId(file.path)] = [9];
            final c = Memory()..root = folder.path;
            await remote.sync(c);
            await expectLater(remote.offline(c, 'song:one'), throwsException);
            expect(c.data['song:one'], isNull);
          },
          () => MockClient((r) async {
            final key = r.url.pathSegments.last;
            requests.add('${r.method} $key');
            if (key.endsWith('.part1') && r.method == fail)
              return http.Response('', 503);
            if (r.method == 'DELETE') {
              objects.remove(key);
              return http.Response('', 204);
            }
            if (r.method == 'PUT') {
              objects[key] = r.bodyBytes;
              return http.Response('', 200);
            }
            return http.Response.bytes(
              r.method == 'HEAD' ? [] : objects[key] ?? [],
              objects.containsKey(key) ? 200 : 404,
              headers: {'etag': '"1"'},
            );
          }),
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
    test(
      '$type preserves queue order, changes and tombstones across two stores',
      () async {
        final objects = <String, List<int>>{};
        final remote = Remote({
          'type': type,
          'Endpoint': 'https://storage.example.org',
          'Prefix': 'jugni',
          'Bucket': 'music',
          'Region': 'auto',
          'Username / access key': 'test',
          'Password / secret key': 'private',
        });
        await http.runWithClient(
          () async {
            await remote.test();
            final a = Memory(), b = Memory();
            await a.put('list:One', {
              'ids': ['song:a', 'song:b', 'song:a'],
            });
            await a.put('like:song:a', {'liked': true});
            await b.put('settings', {'theme': 'Light'});
            await remote.sync(a);
            await remote.sync(b);
            expect(b.list('list:One'), a.list('list:One'));
            b.load('like:song:a', {'value': null, 'device': 'b', 'ts': 3});
            await remote.sync(b);
            await remote.sync(a);
            expect(a.data['like:song:a'], isNull);
            expect(a.prefs['theme'], 'Light');
            expect(
              utf8.decode(objects.values.single),
              isNot(contains('private')),
            );
          },
          () => MockClient((request) async {
            final key = request.url.path;
            expect(
              request.headers['Authorization'],
              startsWith(type == 'S3' ? 'AWS4-HMAC' : 'Basic'),
            );
            if (request.method == 'PUT') {
              objects[key] = request.bodyBytes;
              return http.Response('', 200);
            }
            if (request.method == 'DELETE') {
              objects.remove(key);
              return http.Response('', 204);
            }
            return http.Response.bytes(
              objects[key] ?? [],
              objects.containsKey(key) ? 200 : 404,
              headers: {'etag': '"1"'},
            );
          }),
        );
      },
    );
  }
}
