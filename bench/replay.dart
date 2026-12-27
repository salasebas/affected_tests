import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'project.dart';
import 'test_results.dart';

typedef Json = Map<String, dynamic>;

class Edit {
  Edit(
    this.name,
    this.path,
    this.before,
    this.after, {
    required this.failures,
    this.expected,
    this.flags = const [],
    this.chains = const {},
    this.loadErrors = false,
  });

  final String name, path, after;
  final Pattern before;
  final Iterable<String>? failures;
  final Set<String>? expected;
  final List<String> flags;
  final Map<String, List<String>> chains;
  final bool loadErrors;
}

Set<String> testFiles(String root) => Directory(p.join(root, 'test'))
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('_test.dart'))
    .map((f) => p.posix.joinAll(p.split(p.relative(f.path, from: root))))
    .toSet();

void verifyFailures(
  String label,
  Iterable<String> expected,
  Iterable<String> actual,
) {
  final missing = expected.toList();
  final extra = [
    for (final failure in actual)
      if (!missing.remove(failure)) failure,
  ];
  if (missing.isNotEmpty || extra.isNotEmpty) {
    throw StateError('$label missing failures: $missing, extra: $extra');
  }
}

void verifyInventory(
  TestResults baseline,
  TestResults suite, {
  Set<String> unloaded = const {},
}) {
  final remaining = Map.of(baseline.outcomes)
    ..removeWhere((test, _) => unloaded.contains(test.file));
  for (final MapEntry(key: test, value: count) in suite.outcomes.entries) {
    if (count == 1 &&
        suite.loadErrors.containsKey('${test.file}: ${test.name}')) {
      continue;
    }
    final clean = (
      file: test.file,
      name: test.name,
      line: test.line,
      column: test.column,
      status: test.status == 'skipped' ? 'skipped' : 'success',
    );
    remaining[clean] = (remaining[clean] ?? 0) - count;
  }
  remaining.removeWhere((_, count) => count == 0);
  if (remaining.isNotEmpty) {
    throw StateError('Clean minus edited test counts: $remaining');
  }
}

typedef Suite = Map<String, TestResults>;

class Replay {
  Replay(this.root, this.revision, this.runner, {this.members = const ['.']});

  final String root, revision, runner;
  final List<String> members;

  late final files = {
    for (final member in members)
      for (final file in testFiles(p.join(root, member)))
        p.posix.normalize(p.posix.join(member, file)),
  };

  Future<Suite> tests({
    Set<String>? selected,
    bool clean = false,
    bool loadErrors = false,
  }) async {
    final reports = <String, TestResults>{};
    for (final member in members) {
      final paths = {
        for (final path in selected ?? files)
          if (member == '.' || path.startsWith('$member/'))
            member == '.' ? path : path.substring(member.length + 1),
      };
      if (selected != null && paths.isEmpty) continue;
      final cwd = p.normalize(p.join(root, member));
      final result = await start(runner, [
        'test',
        if (runner == 'flutter') ...['--no-pub', '-j', '4'],
        '--reporter=json',
        if (selected != null) ...paths,
      ], cwd);
      final report = readTestResults(
        cwd,
        result,
        passes: clean ? true : null,
        allowLoadFailures: loadErrors,
      );
      if (report.files.length != paths.length ||
          !report.files.toSet().containsAll(paths)) {
        throw StateError('$member: expected $paths, ran ${report.files}');
      }
      reports[member] = report;
    }
    return reports;
  }

  List<String> failures(Suite suite) => [
    for (final MapEntry(key: member, value: report) in suite.entries)
      for (final failure in report.failures)
        member == '.' ? failure : '$member/$failure',
  ];

  Future<Json> compare(Edit edit, Suite clean) async {
    final file = File(p.join(root, edit.path));
    final original = await file.readAsString();
    final changed = original.replaceFirst(edit.before, edit.after);
    if (changed == original) throw StateError('Missing edit in ${edit.path}');
    await file.writeAsString(changed);
    try {
      final fullWatch = Stopwatch()..start();
      final full = await tests(loadErrors: edit.loadErrors);
      fullWatch.stop();
      final broken = failures(full);
      if (edit.failures != null && broken.isEmpty) {
        throw StateError('Defect passed the full suite');
      }
      verifyFailures('Full suite', edit.failures ?? [], broken);
      for (final member in members) {
        verifyInventory(
          clean[member]!,
          full[member]!,
          unloaded: edit.loadErrors ? edit.expected! : const {},
        );
      }
      final watch = Stopwatch()..start();
      final output = await run(selector, [
        'select',
        '--base',
        revision,
        ...edit.flags,
      ], root);
      final selectorMs = watch.elapsedMilliseconds;
      final plan = jsonDecode(output) as Json;
      if (plan['mode'] != 'selected') {
        throw StateError(
          'Unexpected ${plan['mode']} fallback: ${plan['reason']}',
        );
      }
      final packages = (plan['packages'] as List).cast<Json>();
      final changedPath = members.length == 1
          ? p.posix.normalize(
              p.posix.join(packages.single['root'] as String, edit.path),
            )
          : edit.path;
      if (plan['head'] != revision ||
          plan['base'] != revision ||
          (plan['changed_files'] as List).single != changedPath) {
        throw StateError('Expected only $changedPath at $revision, got $plan');
      }
      final selected = <String>{};
      for (final member in members) {
        final package = member == '.'
            ? packages.single
            : packages.singleWhere((pkg) => pkg['root'] == member);
        final paths = (package['tests'] as List).cast<String>();
        if (package['total_tests'] != clean[member]!.files.length ||
            paths.length != paths.toSet().length) {
          throw StateError('Unexpected inventory: $package');
        }
        selected.addAll(
          paths.map((path) => member == '.' ? path : '$member/$path'),
        );
      }
      final subset = await tests(
        selected: selected,
        loadErrors: edit.loadErrors,
      );
      watch.stop();
      verifyFailures('Selection', broken, failures(subset));
      if (edit.expected case final expected?) {
        if (selected.length != expected.length ||
            !selected.containsAll(expected)) {
          throw StateError(
            'Missing files: ${expected.difference(selected)}, extra: ${selected.difference(expected)}',
          );
        }
      }
      for (final MapEntry(key: path, value: chain) in edit.chains.entries) {
        final actual = packages.single['explanations'][path];
        if (jsonEncode(actual) != jsonEncode(chain)) {
          throw StateError('Expected $chain, got $actual');
        }
      }
      for (final MapEntry(key: member, value: report) in subset.entries) {
        verifyOutcomes(
          full[member]!.outcomes,
          report.outcomes,
          report.files.toSet(),
        );
      }
      if (edit.loadErrors) {
        for (final report in [full.values.single, subset.values.single]) {
          for (final failure in broken) {
            final message = report.loadErrors[failure]!.single;
            if (!message.contains('${edit.path}:') ||
                !message.contains('FutureOr<bool>') ||
                !message.contains(edit.after)) {
              throw StateError('Unexpected load error for $failure: $message');
            }
          }
        }
      }
      return {
        'revision': revision,
        'flags': edit.flags,
        'mode': plan['mode'],
        'selected': selected.length,
        'total': files.length,
        'selector_ms': selectorMs,
        'total_ms': watch.elapsedMilliseconds,
        'full_ms': fullWatch.elapsedMilliseconds,
        'failures': broken..sort(),
      };
    } finally {
      await file.writeAsString(original);
    }
  }
}
