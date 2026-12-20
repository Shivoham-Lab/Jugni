import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:jugni/core.dart';
import 'package:jugni/media.dart';
import 'package:jugni/store.dart';
import 'package:path/path.dart' as p;

class _Index extends Store {
  @override
  Future<void> put(String id, RowData? value, {RowData? remote}) async {
    data[id] = value!;
  }
}

void main() {
  test(
    'Windows watcher adds, moves, removes and restores nested audio',
    () async {
      final temp = await Directory.systemTemp.createTemp('jugni-watch-');
      final dir = await Directory(p.join(temp.path, 'Music')).create();
      final store = _Index()..root = temp.path;
      final source = p.join(temp.path, 'source.flac');
      await ff([
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=430:duration=1',
        '-metadata',
        'title=Watcher',
        source,
      ]);
      var next = Completer<void>();
      final monitor = FolderMonitor(() async {
        final pending = next;
        await scanFolder(dir.path, store, (_) {});
        if (!pending.isCompleted) pending.complete();
      });
      addTearDown(() async {
        monitor.dispose();
        await temp.delete(recursive: true);
      });
      Future<void> waitForChange() async {
        await next.future.timeout(const Duration(seconds: 10));
        next = Completer<void>();
      }

      monitor.watch(dir.path);
      await scanFolder(dir.path, store, (_) {});
      final nested = await Directory(p.join(dir.path, 'Album')).create();
      final file = await File(source).copy(p.join(nested.path, 'first.flac'));
      await waitForChange();
      final key = store.keys('song:').single;
      expect(store.data[key]!['title'], 'Watcher');
      final moved = await file.rename(p.join(nested.path, 'second.flac'));
      await waitForChange();
      expect(store.data[key]!['path'], moved.path);
      expect(store.data[key]!['missing'], isNot(true));
      await moved.delete();
      await waitForChange();
      expect(store.data[key]!['missing'], true);
      await File(source).copy(moved.path);
      await waitForChange();
      expect(store.keys('song:').single, key);
      expect(store.data[key]!['missing'], isNot(true));
      await monitor.remove(dir.path);
      await moved.delete();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(next.isCompleted, isFalse);
    },
    skip: !Platform.isWindows || !const bool.hasEnvironment('JUGNI_TEST_BIN'),
  );
}
