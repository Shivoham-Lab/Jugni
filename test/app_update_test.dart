import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jugni/updates.dart';

void main() {
  const tag = 'v9.0.1';
  final bytes = [1, 2, 3];
  Map<String, dynamic> asset(String name) => {
    'name': name,
    'digest': 'sha256:${sha256.convert(bytes)}',
    'size': bytes.length,
    'browser_download_url':
        'https://github.com/$releaseRepo/releases/download/$tag/$name',
  };
  final release = <String, dynamic>{
    'tag_name': tag,
    'assets': [
      asset('app-armeabi-v7a-release.apk'),
      asset('app-arm64-v8a-release.apk'),
      asset('Jugni-windows-x64.zip'),
    ],
  };
  test(
    'Choose platform and preferred supported ABI, never downgrade or install prereleases',
    () {
      expect(
        AppUpdate.select(release, releaseRepo)!.name,
        'Jugni-windows-x64.zip',
      );
      expect(
        AppUpdate.select(
          release,
          releaseRepo,
          abis: ['arm64-v8a', 'armeabi-v7a'],
        )!.name,
        'app-arm64-v8a-release.apk',
      );
      expect(
        () => AppUpdate.select(release, releaseRepo, abis: ['x86']),
        throwsFormatException,
      );
      for (final item in [
        {'tag_name': 'v$jugniVersion'},
        {'tag_name': 'v0.0.1'},
        {'draft': true},
        {'prerelease': true},
      ]) {
        expect(AppUpdate.select({...release, ...item}, releaseRepo), isNull);
      }
    },
  );
  test('Reject substituted URL, invalid size or missing SHA-256', () {
    for (final bad in [
      {'digest': null},
      {'size': 0},
      {'browser_download_url': 'https://example.org/update'},
    ]) {
      expect(
        () => AppUpdate.select({
          ...release,
          'assets': [
            {...asset('Jugni-windows-x64.zip'), ...bad},
          ],
        }, releaseRepo),
        throwsFormatException,
      );
    }
  });
  test(
    'Reject truncated, oversized or corrupt downloads and revalidate cached installers',
    () async {
      final dir = await Directory.systemTemp.createTemp('jugni-upgrade');
      addTearDown(() => dir.delete(recursive: true));
      final item = AppUpdate.select(release, releaseRepo)!;
      var calls = 0;
      var body = [0];
      await http.runWithClient(
        () async {
          for (final sample in [
            [1],
            [1, 2, 3, 4],
            [1, 2, 4],
          ]) {
            body = sample;
            await expectLater(
              item.download(dir, (_) {}),
              throwsFormatException,
            );
            expect(dir.listSync(), isEmpty);
          }
          body = bytes;
          final progress = <int>[];
          final file = await item.download(dir, progress.add);
          expect(progress.last, 3);
          await item.download(dir, (_) {});
          expect(calls, 4);
          await file.writeAsBytes([4, 5, 6]);
          await item.download(dir, (_) {});
          expect(calls, 5);
          expect(await file.readAsBytes(), bytes);
        },
        () => MockClient((_) async {
          calls++;
          return http.Response.bytes(body, 200);
        }),
      );
    },
  );
  test(
    'Windows ZIP extraction rejects traversal, links to drives and incomplete payloads',
    () async {
      final dir = await Directory.systemTemp.createTemp('jugni-zip');
      addTearDown(() => dir.delete(recursive: true));
      final zip = File('${dir.path}/test.zip');
      for (final name in [
        '../escape',
        '..\\escape',
        'C:/file',
        'foo:bar',
        'con',
        'missing',
      ]) {
        final archive = Archive()..addFile(ArchiveFile.bytes(name, bytes));
        zip.writeAsBytesSync(ZipEncoder().encode(archive));
        expect(
          () => unpackApp(zip.path, '${dir.path}/new'),
          throwsFormatException,
        );
        expect(File('${dir.path}/escape').existsSync(), false);
      }
    },
  );
}
