import 'dart:convert';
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
