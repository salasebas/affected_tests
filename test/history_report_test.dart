import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../bench/history.dart';

void main() {
  test('history changed paths include both sides of a Git rename', () async {
    final root = await Directory.systemTemp.createTemp('history_rename_');
    try {
      Future<ProcessResult> git(List<String> args) async {
        final result = await Process.run(
          'git',
          args,
          workingDirectory: root.path,
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
        return result;
      }

      await git(['init', '-q']);
      await File('${root.path}/old name.dart').writeAsString('int value = 1;');
      await git(['add', '.']);
      await git([
        '-c',
        'user.name=Fixture',
        '-c',
        'user.email=fixture@example.invalid',
        'commit',
        '-qm',
        'base',
      ]);
      final base = (await git(['rev-parse', 'HEAD'])).stdout.toString().trim();
      await File(
        '${root.path}/old name.dart',
      ).rename('${root.path}/new name.dart');
      await git(['add', '-A']);
      await git([
        '-c',
        'user.name=Fixture',
        '-c',
        'user.email=fixture@example.invalid',
        'commit',
        '-qm',
        'rename',
      ]);
      expect(await changedPaths(root.path, base, 'HEAD'), [
        'new name.dart',
        'old name.dart',
      ]);
    } finally {
      await root.delete(recursive: true);
    }
  });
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

  test(
    'history resume rejects missing dependency mode before changing outcomes',
    () async {
      final temp = await Directory.systemTemp.createTemp('history_resume_');
      try {
        final checkpoint = File('${temp.path}/results.json');
        final original = jsonEncode({
          'history_pilot': {
            'cases': [
              {'status': 'running'},
            ],
          },
        });
        await checkpoint.writeAsString(original);
        final result = await Process.run(Platform.resolvedExecutable, [
          'bench/history.dart',
          '--sdk-root',
          temp.path,
          '--resume',
          checkpoint.path,
        ]);
        expect(result.exitCode, isNot(0));
        expect(
          result.stderr,
          contains('Pass --refresh-dependencies or --replay'),
        );
        expect(await checkpoint.readAsString(), original);
      } finally {
        await temp.delete(recursive: true);
      }
    },
  );
}
