import 'dart:convert';

import 'package:affected_tests/src/grouping.dart';
import 'package:affected_tests/src/timings.dart';
import 'package:test/test.dart';

void main() {
  test('balances whole files deterministically and retains unknown files', () {
    final groups = balanceTests(
      ['d', 'b', 'a', 'c', 'unknown'],
      {'a': 10000, 'b': 40, 'c': 30, 'd': 30},
      3,
    );
    expect(groups, [
      ['a'],
      ['b', 'd'],
      ['unknown', 'c'],
    ]);
    expect(groups.expand((group) => group).toSet(), {
      'a',
      'b',
      'c',
      'd',
      'unknown',
    });
    expect(groups.expand((group) => group), hasLength(5));
    expect(balanceTests(['b', 'a'], {}, 8), [
      ['a'],
      ['b'],
    ]);
    expect(balanceTests([], {}, 8), isEmpty);
    expect(balanceTests(['c', 'b', 'a'], {}, 2), [
      ['a', 'c'],
      ['b'],
    ]);
    expect(balanceTests(['c', 'b', 'a'], {'a': 0, 'b': 0, 'c': 0}, 2), [
      ['a', 'c'],
      ['b'],
    ]);
  });

  test(
    'times test intervals and hooks, excluding startup, loading and skips',
    () {
      final events = [
        {'type': 'start', 'protocolVersion': '0.1.1', 'time': 0},
        {
          'type': 'suite',
          'suite': {'id': 0, 'path': 'test/a_test.dart'},
          'time': 4000,
        },
        {
          'type': 'suite',
          'suite': {'id': 1, 'path': 'test/b_test.dart'},
          'time': 4000,
        },
        start(2, 0, 4000, loading: true),
        done(2, 9000),
        start(3, 0, 9000),
        start(4, 1, 9010),
        done(3, 9030, hidden: true),
        start(5, 0, 9040),
        start(7, 0, 9050),
        done(4, 9060),
        done(7, 9100, hidden: true),
        done(5, 9120),
        start(6, 0, 9120),
        done(6, 9500, skipped: true),
        {'type': 'done', 'success': true, 'time': 9500},
      ];
      final report = events.map(jsonEncode).join('\n');
      expect(readTimings(report, '/package'), {
        'test/a_test.dart': 110,
        'test/b_test.dart': 50,
      });
      expect(
        readTimings(
          events.take(events.length - 1).map(jsonEncode).join('\n'),
          '/package',
        ),
        isNull,
      );
      expect(
        readTimings(
          report.replaceAll('"success":true', '"success":false'),
          '/package',
        ),
        isNull,
      );
      expect(readTimings('not json', '/package'), isNull);
    },
  );
}

Map<String, Object> start(
  int id,
  int suite,
  int time, {
  bool loading = false,
}) => {
  'type': 'testStart',
  'test': {
    'id': id,
    'suiteID': suite,
    'groupIDs': loading ? <int>[] : [99],
  },
  'time': time,
};

Map<String, Object> done(
  int id,
  int time, {
  bool hidden = false,
  bool skipped = false,
}) => {
  'type': 'testDone',
  'testID': id,
  'result': 'success',
  'skipped': skipped,
  'hidden': hidden,
  'time': time,
};
