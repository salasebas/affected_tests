import 'dart:convert';

import 'package:test/test.dart';

import '../bench/history.dart';

void main() {
  final events = <Map<String, Object?>>[
    {'type': 'start'},
    {'type': 'allSuites', 'count': 1},
    {
      'type': 'suite',
      'suite': {'id': 0, 'path': '/consumer/test/a_test.dart'},
    },
    {
      'type': 'testStart',
      'test': {'id': 1, 'suiteID': 0, 'name': 'works'},
    },
    {
      'type': 'testDone',
      'testID': 1,
      'hidden': false,
      'result': 'success',
      'skipped': false,
    },
    {'type': 'done', 'success': true},
  ];
  String report(Iterable<Map<String, Object?>> rows) =>
      rows.map(jsonEncode).join('\n');

  test(
    'history timing requires complete reports and the entire requested inventory',
    () {
      final valid = validateReport(report(events), 0, '/consumer', {
        'test/a_test.dart',
      });
      expect(valid['report_complete'], isTrue);
      expect(valid['visible_tests_started'], 1);
      expect(
        () => validateReport(report(events.take(5)), 0, '/consumer', {
          'test/a_test.dart',
        }),
        throwsStateError,
      );
      expect(
        () => validateReport(
          report(events.where((e) => e['type'] != 'testDone')),
          0,
          '/consumer',
          {'test/a_test.dart'},
        ),
        throwsStateError,
      );
      expect(
        () => validateReport(report(events), 0, '/consumer', {
          'test/a_test.dart',
          'test/b_test.dart',
        }),
        throwsStateError,
      );
      expect(
        () => validateReport(
          report([
            ...events,
            {'type': 'error', 'testID': 1},
          ]),
          0,
          '/consumer',
          {'test/a_test.dart'},
        ),
        throwsStateError,
      );
    },
  );
}
