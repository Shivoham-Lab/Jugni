import 'package:flutter_test/flutter_test.dart';
import 'package:jugni/smart.dart';
import 'package:jugni/core.dart';
import 'package:jugni/sync.dart';

void main() {
  test(
    'Smart lists reevaluate edits, favorites, history, age, order and limit',
    () {
      final now = DateTime.utc(2026, 12, 21);
      final data = <String, RowData>{
        'a': {
          'artist': 'Sufi',
          'path': 'Music/live/track.flac',
          'title': 'Alpha',
          'added': now.millisecondsSinceEpoch,
        },
        'b': {'artist': 'Jazz', 'path': 'Music/b.wav', 'title': 'Beta'},
        'like:a': {},
        'play:${now.microsecondsSinceEpoch}:phone': {'id': 'a'},
      };
      final config = <String, dynamic>{
        'rules': <RowData>[
          {'field': 'Artist', 'op': 'contains', 'value': 'SU'},
          {'field': 'Favorite', 'op': 'yes'},
          {'field': 'Folder', 'op': 'contains', 'value': 'live'},
          {'field': 'Days since added', 'op': 'at most', 'value': '1'},
          {'field': 'Days since played', 'op': 'equals', 'value': '0'},
          {'field': 'Plays', 'op': 'at least', 'value': '1'},
        ],
      };
      List<String> read() =>
          smartMatches(config, ['a', 'b'], (id) => data[id]!, data, now: now);
      expect(read(), ['a']);
      data.remove('like:a');
      expect(read(), isEmpty);
      config['any'] = true;
      data['b']!['artist'] = 'sufi';
      expect(read(), ['a', 'b']);
      config.addAll({'sort': 'Title', 'desc': true, 'limit': 1});
      expect(read(), ['b']);
      config['sort'] = 'Plays';
      expect(read(), ['a']);
      expect(
        validRule({'field': 'Seconds', 'op': 'above', 'value': '-1'}),
        isFalse,
      );
    },
  );
  test('Automatic sync respects both constraints independently', () {
    for (var flags = 0; flags < 4; flags++) {
      expect(canSchedule({}, flags), isTrue);
      expect(canSchedule({'wifi': true}, flags), flags.isOdd);
      expect(canSchedule({'power': true}, flags), flags >= 2);
      expect(canSchedule({'wifi': true, 'power': true}, flags), flags == 3);
    }
  });
}
