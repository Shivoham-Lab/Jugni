import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:jugni/core.dart';
import 'package:jugni/edit.dart';
import 'package:path/path.dart' as p;

void main() {
  for (final type in ['m3u', 'm3u8', 'pls']) {
    test('$type order, metadata, URL and relative paths', () {
      final rows = <RowData>[
        {'path': 'gone.mp3', 'title': 'Día', 'length': 90},
        {'path': 'https://example.org/song', 'title': 'Stream', 'length': -1},
      ];
      final text = playlist(rows, type == 'pls');
      final list = parseList(
        type == 'm3u' ? latin1.encode(text) : utf8.encode(text),
        p.join('music', 'mix.$type'),
      );
      expect(list.first['title'], 'Día');
      expect(list.first['path'], p.join('music', 'gone.mp3'));
      expect(list.first['length'], 90);
      expect(list.last, rows.last);
    });
  }
  test('PLS indexes determine order', () {
    expect(
      parseList(
        utf8.encode('[playlist]\nFile2=b\nTitle1=A\nFile1=a'),
        'a.pls',
      ).first['title'],
      'A',
    );
  });
  test('cleanup and filename parsing', () {
    expect(clean('02 - Lovely__song (Official Video) [4K]'), 'Lovely song');
    expect(
      transform({'path': 'A - B.mp3'}, {'tool': 'From filename'})['title'],
      'B',
    );
    expect(clean('Test 12', ['re:[0-9]+'].first), 'Test');
  });
  test('sync tie-break and tombstones', () {
    final a = {'device': 'a', 'ts': 5, 'value': {}};
    final b = {'device': 'b', 'ts': 5, 'value': null};
    expect(newer(b, a), isTrue);
    expect(newer(a, b), isFalse);
    expect(newer({...a, 'ts': 6}, b), isTrue);
  });
  test('import keeps unavailable positions and progress', () {
    final list = preview({
      'entries': [
        {'id': 'a'},
        null,
        {'id': 'b', 'playlist_index': 7},
      ],
    });
    expect(list.map((e) => e['index']), [1, 2, 7]);
    expect(progress(' 45.3% ETA 01:00'), closeTo(.453, .001));
  });
  test('timer clamps last ten seconds', () {
    expect(
      [sleepGain(null), sleepGain(20), sleepGain(5), sleepGain(-1)],
      [1, 1, .5, 0],
    );
  });
}
