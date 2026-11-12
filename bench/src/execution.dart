import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

Future<ProcessResult> command(
  String executable,
  List<String> args,
  String cwd, {
  bool allowFailure = false,
}) async {
  final result = await Process.run(executable, args, workingDirectory: cwd);
  if (!allowFailure && result.exitCode != 0) {
    throw StateError(
      '$executable ${args.join(' ')}\n${result.stdout}\n${result.stderr}',
    );
  }
  return result;
}

Future<({double ms, int exitCode, Set<String> failures})> runTests(
  String runner,
  List<String> args,
  String root, {
  required bool shouldPass,
}) async {
  final watch = Stopwatch()..start();
  final result = await command(runner, args, root, allowFailure: true);
  watch.stop();
  final names = <int, String>{};
  final suites = <int, String>{};
  final failures = <String>{};
  for (final line in const LineSplitter().convert(result.stdout as String)) {
    if (!line.startsWith('{')) continue;
    final event = jsonDecode(line) as Map<String, dynamic>;
    if (event['type'] == 'suite') {
      final suite = event['suite'] as Map<String, dynamic>;
      final suitePath = suite['path'] as String;
      final uri = Uri.parse(suitePath);
      final path = uri.scheme == 'file' ? uri.toFilePath() : suitePath;
      suites[suite['id'] as int] = p.isAbsolute(path)
          ? p.relative(path, from: root)
          : path;
    }
    if (event['type'] == 'testStart') {
      final test = event['test'] as Map<String, dynamic>;
      names[test['id'] as int] = '${suites[test['suiteID']]}: ${test['name']}';
    }
    if (event['type'] == 'testDone' &&
        event['result'] != 'success' &&
        event['skipped'] != true) {
      failures.add(names[event['testID']] ?? 'unknown test');
    }
  }
  if ((result.exitCode == 0) != shouldPass ||
      (!shouldPass && failures.isEmpty)) {
    throw StateError(
      'Unexpected test result (${result.exitCode}):\n${result.stdout}\n${result.stderr}',
    );
  }
  return (
    ms: watch.elapsedMicroseconds / 1000,
    exitCode: result.exitCode,
    failures: failures,
  );
}
