import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:provider/provider.dart';
import 'package:jugni/main.dart';
import 'package:jugni/player.dart';
import 'package:jugni/store.dart';

class TestPlayer extends Fake implements mk.Player {
  @override
  mk.PlayerState get state => const mk.PlayerState();
}

class MemoryStore extends Store {
  @override
  Future<void> patch(String id, Map<String, dynamic> values) async {
    data[id] = {...?data[id], ...values};
  }
}

void main() {
  for (final width in [390.0, 1200.0]) {
    testWidgets('library and navigation at $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = MemoryStore();
      store.data['local'] = {
        'updates': false,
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
      }
      Future<void> reveal(Finder item) async {
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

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
