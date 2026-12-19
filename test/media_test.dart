import 'dart:io';
import 'package:jugni/player.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:jugni/media.dart';
import 'package:jugni/edit.dart';
import 'package:jugni/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dll = File('build/native/libmpv/libmpv-2.dll');
  test(
    'Windows FFmpeg metadata, render, waveform and muted libmpv decode',
    () async {
      final root = await Directory.systemTemp.createTemp('jugni-media-');
      addTearDown(() => root.delete(recursive: true));
      final input = p.join(root.path, 'tone.flac');
      await ff([
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=3',
        '-metadata',
        'title=Test tone',
        input,
      ]);
      sqfliteFfiInit();
      final store = Store()
        ..device = 'local-test'
        ..root = root.path;
      store.db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(store.db.close);
      await store.db.execute(
        'CREATE TABLE items (id TEXT PRIMARY KEY, body TEXT NOT NULL)',
      );
      await File(p.join(root.path, 'empty.wav')).create();
      await File(p.join(root.path, 'tone.als')).writeAsString('project');
      await File(
        p.join(root.path, 'order.m3u8'),
      ).writeAsString('#EXTM3U\nmissing.mp3\ntone.flac\n');
      await scanFolder(root.path, store, (_) {});
      final ids = store.list('list:order');
      expect(ids, hasLength(2));
      expect(store.data[ids.first]!['missing'], true);
      expect(store.data[ids.last]!['title'], 'Test tone');
      expect(
        store.keys('song:').where((id) => store.data[id]!['project'] == true),
        hasLength(1),
      );
      expect(
        store.keys('song:').where((id) => store.data[id]!['error'] != null),
        hasLength(1),
      );
      await ff(['-i', input, p.join(root.path, 'missing.mp3')]);
      await scanFolder(root.path, store, (_) {});
      expect(store.data[ids.first]!['missing'], isNot(true));
      await applyChanges(store, {
        ids.last: {'title': 'Rewritten'},
      }, true);
      expect((await inspect(input, root.path))['title'], 'Rewritten');
      await undoLast(store);
      final eq = await equalizedFile(input, {
        'eq': presets['Rock'],
        'bass': 2,
        'pre': -3,
      }, root.path);
      expect((await inspect(eq, root.path))['length'], 3);
      final row = await inspect(input, root.path);
      expect(row['length'], 3);
      expect(row['title'], 'Test tone');
      expect(
        await File(await waveform(input, root.path)).length(),
        greaterThan(0),
      );
      final clip = {'start': 0, 'end': 2, 'volume': 0.5, 'in': 0.1, 'out': 0.1};
      final output = p.join(root.path, 'mix.wav');
      await render([clip, clip], [input, input], output, false, 1);
      expect((await inspect(output, root.path))['length'], 3);
      MediaKit.ensureInitialized(libmpv: dll.absolute.path);
      final player = Player();
      addTearDown(player.dispose);
      player.stream.error.listen((e) => fail(e));
      await player.setVolume(0);
      final dynamic platform = player.platform;
      await platform.setProperty('ao', 'null');

      for (final suffix in [
        'mp3',
        'aac',
        'm4a',
        'ogg',
        'opus',
        'wma',
        'flac',
        'alac',
        'wv',
        'wav',
        'aiff',
        'aif',
        'pcm',
      ]) {
        final file = p.join(root.path, 'sample.$suffix');
        await ff([
          '-i',
          input,
          if (suffix == 'alac') ...['-c:a', 'alac', '-f', 'ipod'],
          if (suffix == 'pcm') ...['-ac', '2', '-f', 's16le'],
          file,
        ]);
        await platform.setProperty(
          'demuxer',
          suffix == 'pcm' ? 'rawaudio' : '',
        );
        final ready = player.stream.position
            .firstWhere((d) => d.inMilliseconds > 100)
            .timeout(
              const Duration(seconds: 6),
              onTimeout: () => throw StateError('Decode timeout · $suffix'),
            );
        await player.open(Media(file));
        await ready;
        await player.stop();
      }
      await store.put('local', {'tray': false});
      final deck = Deck(store, player: player);
      deck.bind(player);
      await store.put('settings', {'volume': 0});
      await deck.load([ids.last, ids.first]);
      expect(deck.error, isNull);
      expect(deck.title(deck.id), 'Test tone');
      await Future<void>.delayed(const Duration(seconds: 4));
      expect(deck.id, ids.first);
      expect(store.keys('play:'), hasLength(2));
      await deck.pause();
      await applyChanges(store, {
        ids.last: {'title': 'Display only'},
      }, false);
      expect(deck.title(ids.last), 'Display only');
      expect((await inspect(input, root.path))['title'], 'Test tone');
    },
    skip:
        !Platform.isWindows ||
        !dll.existsSync() ||
        !const bool.hasEnvironment('JUGNI_TEST_BIN'),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
