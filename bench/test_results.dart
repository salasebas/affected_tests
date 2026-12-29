import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

typedef TestOutcome = ({
  String file,
  String name,
  int? line,
  int? column,
  String status,
});

typedef TestResults = ({
  int exitCode,
  int passed,
  List<String> files,
  List<String> failures,
  Map<String, List<String>> loadErrors,
  Map<TestOutcome, int> outcomes,
});

TestResults readTestResults(
  String root,
  ProcessResult result, {
  required bool? passes,
  bool allowLoadFailures = false,
  void Function(String file, String message)? onPrint,
}) {
  final suites = <int, String>{};
  final tests = <int, Map<String, dynamic>>{};
  final failures = <String>[];
  final errors = <int, List<String>>{};
  final loadErrors = <String, List<String>>{};
  final outcomes = <TestOutcome, int>{};
  var passed = 0;
  bool? success;
  for (final line in const LineSplitter().convert(result.stdout as String)) {
    if (!line.startsWith('{')) continue;
    final event = jsonDecode(line) as Map<String, dynamic>;
    switch (event['type']) {
      case 'suite':
        final suite = event['suite'] as Map<String, dynamic>;
        final path = p.join(root, suite['path'] as String);
        suites[suite['id'] as int] = p.posix.joinAll(
          p.split(p.relative(path, from: root)),
        );
      case 'testStart':
        final test = event['test'] as Map<String, dynamic>;
        tests[test['id'] as int] = test;
      case 'print' when onPrint != null && event['messageType'] == 'print':
        final test = tests[event['testID']]!;
        onPrint(suites[test['suiteID']]!, event['message'] as String);
      case 'error':
        (errors[event['testID'] as int] ??= []).add(event['error'] as String);
      case 'testDone':
        final id = event['testID'] as int;
        final test = tests.remove(id)!;
        final file = suites[test['suiteID']]!;
        final name = test['name'] as String;
        final identity = '$file: $name';
        final messages = errors.remove(id);
        final status = event['result'] as String;
        if (status != 'success') {
          if (name.startsWith('loading ')) {
            if (!allowLoadFailures || messages == null) {
              throw StateError('Test suite failed to load: $identity');
            }
            loadErrors[identity] = messages;
          }
          if (name == '(setUpAll)' || name == '(tearDownAll)') {
            throw StateError('Suite setup or teardown failed: $identity');
          }
          failures.add(identity);
        } else if (messages != null) {
          throw StateError('Inconsistent or retried test: $identity');
        }
        if (event['hidden'] == true) continue;
        final outcome = (
          file: file,
          name: name,
          line: (test['root_line'] ?? test['line']) as int?,
          column: (test['root_column'] ?? test['column']) as int?,
          status: event['skipped'] == true ? 'skipped' : status,
        );
        if (outcome.status == 'success') passed++;
        outcomes[outcome] = (outcomes[outcome] ?? 0) + 1;
      case 'done':
        success = event['success'] as bool?;
    }
  }
  if (success == null ||
      errors.isNotEmpty ||
      (passes != null && success != passes) ||
      tests.isNotEmpty ||
      success != (result.exitCode == 0) ||
      success != failures.isEmpty) {
    throw StateError(
      '$root: exit ${result.exitCode}, failures $failures\n${result.stderr}',
    );
  }
  return (
    exitCode: result.exitCode,
    passed: passed,
    files: suites.values.toList()..sort(),
    failures: failures,
    loadErrors: loadErrors,
    outcomes: outcomes,
  );
}

void verifyOutcomes(
  Map<TestOutcome, int> full,
  Map<TestOutcome, int> selected,
  Set<String> paths,
) {
  for (final test in {...full.keys, ...selected.keys}) {
    if (paths.contains(test.file) && full[test] != selected[test]) {
      throw StateError(
        'Different outcomes for $test: full ${full[test] ?? 0}, '
        'selected ${selected[test] ?? 0}',
      );
    }
  }
}
