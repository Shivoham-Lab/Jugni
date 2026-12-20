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

void main() {
  for (final width in [390.0, 1200.0]) {
    testWidgets('library and navigation at $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = Store();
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
