import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jugni/sync.dart';
import 'package:jugni/core.dart';
import 'sync_test.dart' show Memory;

void main() {
  const base = 'https://test.supabase.co', key = 'sb_publishable_example';
  test(
    'Reject invalid projects and privileged credentials before sending passwords',
    () async {
      for (final url in [
        'http://test.supabase.co',
        'https://test.supabase.co.bad.org',
        'https://u:p@test.supabase.co',
      ]) {
        expect(() => projectUrl(url), throwsFormatException);
      }
      await expectLater(
        cloudAuth(base, 'sb_secret_NO', 'a', 'pw'),
        throwsFormatException,
      );
    },
  );
  test(
    'Confirmation, sign in, media probe, cross-device library and offline playback, revision conflict',
    () async {
      final root = await Directory.systemTemp.createTemp('jugni-cloud');
      addTearDown(() => root.delete(recursive: true));
      final a = Memory(), b = Memory()..root = root.path;
      final song = await File('${root.path}/track.mp3').writeAsBytes([42, 43]);
      final cover = await File('${root.path}/art.jpg').writeAsBytes([3, 4]);
      await a.patch('local', {
        'mirror': [root.path],
      });
      await a.put('song:a', {
        'path': song.path,
        'cover': cover.path,
        'size': 2,
        'modified': 1,
      });
      await a.put('list:a', {
        'ids': ['song:a'],
      });
      await a.put('cloud:song:old', {'hash': 'b' * 64});
      RowData? row;
      final objects = <String, List<int>>{};
      await http.runWithClient(
        () async {
          expect(
            await cloudAuth(
              base,
              key,
              'test@example.org',
              'pw',
              register: true,
            ),
            isNull,
          );
          final session = (await cloudAuth(
            base,
            key,
            'test@example.org',
            'pw',
          ))!;
          expect(session.containsKey('password'), isFalse);
          final remote = Remote(session);
          await remote.test();
          expect(objects, isEmpty);
          await remote.sync(a);
          expect(objects, hasLength(2));
          expect(jsonEncode(row), isNot(contains('cloud:song:old')));
          expect(jsonEncode(row), isNot(contains(root.path)));
          await remote.sync(b);
          expect(b.list('list:a'), ['song:a']);
          await remote.offline(b, 'song:a');
          expect(await File(b.data['song:a']!['path']).readAsBytes(), [42, 43]);
          expect(await File(b.data['song:a']!['cover']).readAsBytes(), [3, 4]);
          await expectLater(
            remote.request('PUT', 'library.json', utf8.encode('{}'), '1'),
            throwsException,
          );
          await signOutCloud(session);
        },
        () => MockClient((r) async {
          expect(r.headers['apikey'], key);
          if (r.url.path.endsWith('signup')) return http.Response('{}', 200);
          if (r.url.path.endsWith('token'))
            return http.Response(
              '{"user":{"id":"one","email":"test@example.org"},"access_token":"token","refresh_token":"next"}',
              200,
            );
          expect(r.headers['Authorization'], 'Bearer token');
          if (r.url.path.endsWith('logout')) return http.Response('', 204);
          if (r.url.path.endsWith('jugni-media')) {
            final name = r.url.queryParameters['key']!;
            switch (r.url.queryParameters['op']) {
              case 'GET':
                return http.Response.bytes(objects[name]!, 200);
              case 'PUT':
                objects[name] = r.bodyBytes;
              case 'DELETE':
                objects.remove(name);
            }
            return http.Response('', 200);
          }
          expect(r.url.path, '/rest/v1/jugni_libraries');
          if (r.method == 'PATCH' &&
              r.url.queryParameters['revision'] != 'eq.${row!['revision']}')
            return http.Response('[]', 200);
          if (r.method != 'GET') row = jsonDecode(r.body);
          return http.Response(jsonEncode([?row]), 200);
        }),
      );
    },
  );
}
