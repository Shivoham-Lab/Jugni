import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:provider/provider.dart';
import 'package:jugni/main.dart';
import 'package:jugni/media.dart';
import 'package:jugni/importer.dart';
import 'package:jugni/player.dart';
import 'package:jugni/store.dart';

class TestPlayer extends Fake implements mk.Player {
  double volume = 85;
  @override
  Future<void> setVolume(double value) async {
    volume = value;
  }

  @override
  mk.PlayerState get state => const mk.PlayerState();
}

class MemoryStore extends Store {
  @override
  Future<void> put(
    String id,
    Map<String, dynamic>? value, {
    Map<String, dynamic>? remote,
  }) async {
    data[id] = value!;
  }

  @override
  Future<void> patch(String id, Map<String, dynamic> values) async {
    data[id] = {...?data[id], ...values};
  }
}

void main() {
  test(
    'Folder removal respects nested folders, Android grants and playlist originals',
    () async {
      final db = MemoryStore();
      const tree = 'content://provider/tree/primary%3AMusic';
      db.data['local'] = {
        'folders': ['Music', 'Music/Keep', tree],
        'mirror': ['Music', tree],
      };
      db.data['song:a'] = {'path': 'Music/Album/a.mp3'};
      db.data['song:b'] = {'path': 'Music/Keep/b.mp3'};
      db.data['song:c'] = {'path': 'Music2/c.mp3'};
      db.data['song:d'] = {
        'path': 'content://provider/document/a',
        'tree': tree,
      };
      final ids = ['song:a', 'song:b', 'song:c', 'song:d'];
      db.data['list:test'] = {'ids': ids};
      await db.forgetFolder('Music');
      expect(db.visibleList('list:test'), ids.skip(1));
      await db.forgetFolder(tree);
      expect(db.local['mirror'], isEmpty);
      expect(db.visibleList('list:test'), ['song:b', 'song:c']);
      expect(db.list('list:test'), ids);
      await db.patch('local', {
        'folders': ['Music'],
        'removedFolders': [],
      });
      expect(db.visibleList('list:test'), ids);
    },
  );
  testWidgets('Song menu removal survives reindex and can be restored', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = MemoryStore();
    db.data['local'] = {
      'updates': false,
      'appUpdates': false,
      'download': 'music',
    };
    db.data['song:a'] = {'title': 'Orchid', 'path': 'music/a.mp3'};
    db.data['song:b'] = {'title': 'Rose', 'path': 'music/b.mp3'};
    final deck = Deck(db, player: TestPlayer())
      ..ids = ['song:a', 'song:b', 'song:a']
      ..index = 1;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: deck, child: const Jugni()),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f.first);
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }

    await tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Orchid'),
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tap(find.text('Remove from library'));
    await tap(find.text('Remove'));
    expect(deck.ids, ['song:b']);
    expect(deck.id, 'song:b');
    await db.put('song:a', {'title': 'Orchid', 'path': 'music/a.mp3'});
    expect(db.excluded('song:a'), true);
    expect(find.text('Orchid'), findsNothing);
    await tap(find.byIcon(icons[5]).last);
    await tap(find.text('Removed songs'));
    await tap(find.text('Restore'));
    expect(db.excluded('song:a'), false);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Restored shortcut works after navigation without a focused button',
    (tester) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = MemoryStore();
      store.data['local'] = {
        'updates': false,
        'appUpdates': false,
        'download': 'music',
        'notice': true,
        'shortcuts': {
          'Search': [LogicalKeyboardKey.f8.keyId, false, false, false],
        },
      };
      final deck = Deck(store, player: TestPlayer());
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: deck, child: const Jugni()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(icons[1]).last);
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f8);
      await tester.pumpAndSettle();
      expect(find.text('Choose folder'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Windows mute, shuffle and removing an earlier queue item', (
    tester,
  ) async {
    final store = MemoryStore();
    store.data['local'] = {
      'updates': false,
      'appUpdates': false,
      'download': 'music',
      'notice': true,
    };
    for (final id in ['one', 'two', 'three']) {
      store.data['song:$id'] = {'title': id, 'path': '$id.mp3'};
    }
    final player = TestPlayer();
    final deck = Deck(store, player: player)
      ..ids = ['song:one', 'song:two', 'song:three']
      ..index = 1
      ..position = 42
      ..shuffle = true;
    for (var i = 0; i < 50; i++) {
      expect(deck.nextIndex, isNot(1));
    }
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: deck, child: const Jugni()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mute'));
    await tester.pumpAndSettle();
    expect(player.volume, 0);
    await tester.tap(find.byTooltip('Unmute'));
    await tester.pumpAndSettle();
    expect(player.volume, 85);
    await tester.tap(find.byTooltip('Queue').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(deck.id, 'song:two');
    expect(deck.position, 42);
    expect(deck.index, 0);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Windows library updates while the player stays open', (
    tester,
  ) async {
    final store = MemoryStore();
    store.data['local'] = {
      'updates': false,
      'appUpdates': false,
      'download': 'music',
      'notice': true,
    };
    final deck = Deck(store, player: TestPlayer());
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: deck, child: const Jugni()),
    );
    await tester.pumpAndSettle();
    late Directory temp;
    late File track;
    Future<void> waitFor(bool present) async {
      for (var i = 0; i < 80; i++) {
        final found = store
            .keys('song:')
            .any(
              (id) =>
                  store.data[id]!['missing'] != true &&
                  store.data[id]!['title'] == 'Live test',
            );
        if (found == present) return;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      fail('Expected live track visibility: $present');
    }

    final rescan = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.refresh),
    );
    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('jugni-ui-');
      store.root = temp.path;
      final folder = await Directory('${temp.path}/Music').create();
      store.local['folders'] = [folder.path];
      // Start monitoring once, just as when loading a previously selected folder.
      rescan.onPressed!();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      track = File('${folder.path}/live.mp3');
      await ff([
        '-f',
        'lavfi',
        '-i',
        'sine=duration=1',
        '-metadata',
        'title=Live test',
        track.path,
      ]);
      await waitFor(true);
    });
    await tester.pumpAndSettle();
    expect(find.text('Live test'), findsOneWidget);
    await tester.tap(find.byTooltip('Sort tracks'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.text('Title')));
    await tester.pumpAndSettle();
    expect(store.prefs['libraryOrder'], 'Title');
    await tester.runAsync(() async {
      await track.delete();
      await waitFor(false);
    });
    await tester.pumpAndSettle();
    expect(find.text('Live test'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => temp.delete(recursive: true));
  }, skip: !Platform.isWindows || !const bool.hasEnvironment('JUGNI_TEST_BIN'));
  for (final width in [390.0, 1200.0]) {
    testWidgets('library and navigation at $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = MemoryStore();
      store.data['local'] = {
        'updates': false,
        'appUpdates': false,
        'download': 'music',
        'notice': true,
      };
      final deck = Deck(store, player: TestPlayer());
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: deck, child: const Jugni()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Choose folder'), findsOneWidget);
      for (final i in [1, 2, 3, 4, 5]) {
        await tester.tap(find.byIcon(icons[i]).last);
        await tester.pumpAndSettle();
        expect(find.text(pages[i]), findsWidgets);
        if (i == 1) {
          await tester.tap(find.text('Smart playlist'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextFormField).first, 'Mix');
          await tester.enterText(find.byType(TextFormField).at(1), 'Singer');
          await tester.pumpAndSettle();
          await tester.tap(find.text('Save').last);
          await tester.pumpAndSettle();
          expect(find.text('Edit rules'), findsOneWidget);
          expect(store.data['smart:Mix']!['rules'][0]['value'], 'Singer');
          await tester.tap(find.byTooltip('All playlists'));
          await tester.pumpAndSettle();
        }
        if (i == 2) {
          // Supply a local preview without launching yt-dlp or using the network.
          final dynamic home = tester.state(find.byType(Home));
          final Importer importer = home.importer;
          importer.rows = [
            for (var n = 1; n <= 5; n++)
              {'index': n, 'title': 'Video $n', 'selected': true},
          ];
          importer.changed();
          await tester.pumpAndSettle();
          final option = find.text('Create playlist');
          expect(importer.createPlaylist, isTrue);
          await tester.tap(option);
          await tester.pumpAndSettle();
          expect(importer.createPlaylist, isFalse);
          await tester.tap(find.text('Deselect all'));
          await tester.pumpAndSettle();
          expect(find.text('0 selected'), findsOneWidget);
          expect(
            tester
                .widget<FilledButton>(
                  find.ancestor(
                    of: find.text('Download'),
                    matching: find.bySubtype<FilledButton>(),
                  ),
                )
                .onPressed,
            isNull,
          );
          await tester.tap(find.text('1. Video 1'));
          await tester.pumpAndSettle();
          expect(find.text('1 selected'), findsOneWidget);
          expect(option, findsNothing);
          await tester.tap(find.text('Select all'));
          await tester.pumpAndSettle();
          expect(find.text('5 selected'), findsOneWidget);
          expect(option, findsOneWidget);
          expect(importer.createPlaylist, isFalse);
          await tester.tap(option);
          await tester.pumpAndSettle();
          expect(importer.createPlaylist, isTrue);
        }
      }
      Future<void> reveal(Finder item) async {
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await reveal(find.text('Jugni Cloud').last);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('S3'), findsNothing);
      await reveal(find.text('Advanced storage'));
      expect(find.text('WebDAV'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back).first);
      await tester.pumpAndSettle();
      await reveal(find.text('Updates'));
      expect(find.text('Update tools & check Jugni'), findsOneWidget);
      expect(find.text('yt-dlp · Stable'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back).first);
      await tester.pumpAndSettle();
      await reveal(find.text('Keyboard shortcuts'));
      await reveal(find.text('Search').last);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.textContaining('Already assigned'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.f8);
      await tester.pumpAndSettle();
      await reveal(find.text('Save').last);
      expect(
        store.local['shortcuts']['Search'][0],
        LogicalKeyboardKey.f8.keyId,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.f8);
      await tester.pumpAndSettle();
      expect(find.text('Choose folder'), findsOneWidget);
      await tester.tap(find.byIcon(icons[5]).last);
      await tester.pumpAndSettle();
      await reveal(find.text('Evergreen'));
      expect(store.prefs['background'], 0xff071e19);
      await reveal(find.text('Background  #071E19'));
      await tester.enterText(find.byType(TextField).last, 'bad');
      await tester.pump();
      expect(find.text('Use six hex digits'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '#FAFCFF');
      await tester.pump();
      await reveal(find.text('Apply'));
      expect(store.prefs['background'], 0xfffafcff);
      expect(
        Theme.of(tester.element(find.byType(Home))).brightness,
        Brightness.light,
      );
      await reveal(find.text('Reset colors'));
      expect(store.prefs['background'], 0xff071e19);
      deck.compact = true;
      deck.ids = ['song:one'];
      store.data['song:one'] = {'title': 'My track', 'path': 'one.wav'};
      deck.refresh();
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(420, 168);
      await tester.pumpAndSettle();
      expect(find.text('My track'), findsOneWidget);
      expect(find.byTooltip('Full player'), findsOneWidget);
      expect(find.byTooltip('Play'), findsOneWidget);
      deck.compact = false;
      tester.view.physicalSize = Size(width, 800);
      deck.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
