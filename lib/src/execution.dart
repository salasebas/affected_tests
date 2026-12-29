import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'timings.dart';

void validateTimedCommand(List<String> command) {
  final runner = p.basenameWithoutExtension(command.first);
  if (!const ['dart', 'flutter'].contains(runner) ||
      command.length < 2 ||
      command[1] != 'test') {
    throw const FormatException('Timing requires dart test or flutter test.');
  }
  for (final arg in command.skip(2)) {
    final option = arg.split('=').first;
    if (!arg.startsWith('--') ||
        arg == '--' ||
        const [
          '--total-shards',
          '--shard-index',
          '--shard-by-suite',
          '--file-reporter',
        ].contains(option)) {
      throw const FormatException(
        'Timed runs accept long flags and --option=value. Omit paths, sharding and file reporters.',
      );
    }
  }
}

Future<int> runTimedTests({
  required String root,
  required List<String> command,
  required List<String> tests,
  required String timingsPath,
}) async {
  root = await Directory(root).resolveSymbolicLinks();
  final flutter = p.basenameWithoutExtension(command.first) == 'flutter';
  final version = await Process.run(
    command.first,
    ['--version', if (flutter) '--machine'],
    workingDirectory: root,
    environment: flutter ? const {'FLUTTER_SUPPRESS_ANALYTICS': 'true'} : null,
  );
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
    sha256.convert(utf8.encode(environment)).toString(),
  );
  final weights = await history.load();
  final ordered = orderTests(tests, weights);
  final temp = await Directory.systemTemp.createTemp('affected_tests_reports_');
  try {
    final report = File(p.join(temp.path, 'report.json'));
    final process = await Process.start(
      command.first,
      [...command.skip(1), '--file-reporter=json:${report.path}', ...ordered],
      workingDirectory: root,
      mode: ProcessStartMode.inheritStdio,
    );
    final status = await process.exitCode;
    if (status != 0) return status;
    final measured = await report.exists()
        ? readTimings(await report.readAsString(), root)
        : null;
    if (measured == null) {
      stderr.writeln(
        'affected_tests: incomplete timing report; history unchanged.',
      );
      return 0;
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

List<String> orderTests(List<String> tests, Map<String, double> timings) {
  final known = [
    for (final file in tests)
      if (timings.containsKey(file)) timings[file]!,
  ]..sort();
  final middle = known.length ~/ 2;
  final fallback = known.isEmpty
      ? 1.0
      : math.max(
          1.0,
          known.length.isOdd
              ? known[middle]
              : (known[middle - 1] + known[middle]) / 2,
        );
  double cost(String file) => timings[file] ?? fallback;
  final ordered = tests.toList()
    ..sort((a, b) {
      final order = cost(b).compareTo(cost(a));
      return order == 0 ? a.compareTo(b) : order;
    });
  return ordered;
}
