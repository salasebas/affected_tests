import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import 'grouping.dart';
import 'timings.dart';

void validateTimedCommand(List<String> command, int shards) {
  final runner = p.basenameWithoutExtension(command.first);
  if (!const ['dart', 'flutter'].contains(runner) ||
      command.length < 2 ||
      command[1] != 'test') {
    throw const FormatException('Timing requires dart test or flutter test.');
  }
  if (runner == 'flutter' && shards > 1) {
    throw const FormatException(
      'Flutter shares build artifacts between invocations. Use --shards=1 and native --concurrency for local Flutter tests.',
    );
  }
  for (final arg in command.skip(2)) {
    final option = arg.split('=').first;
    if (!arg.startsWith('--') ||
        arg == '--' ||
        const [
          '--concurrency',
          '--total-shards',
          '--shard-index',
          '--shard-by-suite',
          '--file-reporter',
        ].contains(option)) {
      throw const FormatException(
        'Timed runs accept runner flags and --option=value only; paths, concurrency, sharding and file reporters are managed by affected_tests.',
      );
    }
  }
}

Future<int> runTimedTests({
  required String root,
  required List<String> command,
  required List<String> tests,
  required String timingsPath,
  required int shards,
  required int concurrency,
}) async {
  root = await Directory(root).resolveSymbolicLinks();
  final flutter = p.basenameWithoutExtension(command.first) == 'flutter';
  final version = await Process.run(command.first, [
    '--version',
    if (flutter) '--machine',
  ], workingDirectory: root);
  if (version.exitCode != 0) {
    stderr.write(version.stderr);
    return version.exitCode;
  }
  Object versionIdentity = '${version.stdout}${version.stderr}'.trim();
  if (flutter) {
    try {
      final data = jsonDecode(version.stdout as String) as Map<String, dynamic>;
      data.remove('flutterRoot');
      versionIdentity = data;
    } on FormatException catch (error) {
      stderr.writeln(
        'affected_tests: invalid Flutter version metadata: $error',
      );
      return 65;
    } on TypeError {
      stderr.writeln(
        'affected_tests: expected Flutter version metadata as a JSON object.',
      );
      return 65;
    }
  }
  final lock = File(p.join(root, 'pubspec.lock'));
  final environment = jsonEncode({
    'command': command,
    'runner_version': versionIdentity,
    'lockfile': await lock.exists() ? await lock.readAsString() : null,
  });
  final history = TimingHistory(
    File(p.isAbsolute(timingsPath) ? timingsPath : p.join(root, timingsPath)),
    environment,
  );
  final weights = await history.load();
  final groups = balanceTests(tests, weights, math.min(shards, concurrency));
  stderr.writeln(jsonEncode({'groups': groups, 'concurrency': concurrency}));
  if (groups.length > 1) {
    final prepared = await Process.run(command.first, [
      'test',
      '--version',
    ], workingDirectory: root);
    if (prepared.exitCode != 0) {
      stderr.write(prepared.stderr);
      return prepared.exitCode;
    }
  }
  final temp = await Directory.systemTemp.createTemp('affected_tests_reports_');
  try {
    final statuses = await Future.wait([
      for (var i = 0; i < groups.length; i++)
        () async {
          try {
            final process = await Process.start(
              command.first,
              [
                ...command.skip(1),
                '--concurrency=${concurrency ~/ groups.length + (i < concurrency % groups.length ? 1 : 0)}',
                '--file-reporter=json:${p.join(temp.path, '$i.json')}',
                ...groups[i],
              ],
              workingDirectory: root,
              mode: ProcessStartMode.inheritStdio,
            );
            final status = await process.exitCode;
            stderr.writeln(
              'affected_tests: group ${i + 1}/${groups.length} exited $status.',
            );
            return status;
          } on ProcessException catch (error) {
            stderr.writeln('affected_tests: group ${i + 1}: $error');
            return 65;
          }
        }(),
    ]);
    for (final status in statuses) {
      if (status != 0) return status;
    }
    final measured = <String, double>{};
    for (var i = 0; i < groups.length; i++) {
      final report = File(p.join(temp.path, '$i.json'));
      final timings = await report.exists()
          ? readTimings(await report.readAsString(), root)
          : null;
      if (timings == null) {
        stderr.writeln(
          'affected_tests: incomplete timing report; history unchanged.',
        );
        return 0;
      }
      measured.addAll(timings);
    }
    if (measured.isEmpty) return 0;
    try {
      await history.save(measured);
    } on FileSystemException catch (error) {
      stderr.writeln('affected_tests: cannot save timings: $error');
    }
    return 0;
  } finally {
    await temp.delete(recursive: true);
  }
}
