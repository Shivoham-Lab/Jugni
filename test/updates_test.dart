import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jugni/updates.dart';

void main() {
  test(
    'Release checks use the Jugni repo and compare numeric versions',
    () async {
      expect(
        await File('pubspec.yaml').readAsString(),
        contains('version: $jugniVersion+'),
      );
      expect(newerApp('v$jugniVersion'), isFalse);
      expect(newerApp('0.1.10'), isFalse);
      expect(newerApp('v0.0.10'), isFalse);
      expect(
        () => releaseTag({'tag_name': '../invalid'}),
        throwsFormatException,
      );
      await expectLater(latest('../..'), throwsFormatException);
      await http.runWithClient(
        () async {
          final r = await latest(releaseRepo);
          expect(newerApp(releaseTag(r)), isTrue);
        },
        () => MockClient((r) async {
          expect(
            r.url.toString(),
            'https://api.github.com/repos/Shivoham-Lab/Jugni/releases/latest',
          );
          return http.Response(jsonEncode({'tag_name': 'v1.0.10'}), 200);
        }),
      );
    },
  );
  test('Exact filename and a complete SHA-256 are required', () {
    final digest = 'a' * 64;
    expect(
      checksumFor(
        '${'b' * 64}  win-arm64/node.exe\n$digest  win-x64/node.exe\r\n',
        file: 'win-x64/node.exe',
      ),
      digest,
    );
    expect(
      () => checksumFor('$digest  node.exe.bak', file: 'node.exe'),
      throwsFormatException,
    );
    expect(() => checksumFor('abc'), throwsFormatException);
  });
  test('A failed verification leaves the existing updater intact', () async {
    final root = await Directory.systemTemp.createTemp('jugni-updater');
    addTearDown(() => root.delete(recursive: true));
    final old = File('${root.path}/components/node/node.exe');
    await old.parent.create(recursive: true);
    await old.writeAsString('original');
    await http.runWithClient(
      () async {
        await expectLater(
          updateWindowsTool(root.path, 'node'),
          throwsFormatException,
        );
      },
      () => MockClient(
        (r) async => r.url.path.endsWith('.txt')
            ? http.Response('${'a' * 64}  win-x64/node.exe', 200)
            : http.Response('bad', 200),
      ),
    );
    expect(await old.readAsString(), 'original');
    expect(old.parent.parent.listSync(), hasLength(1));
  });
}
