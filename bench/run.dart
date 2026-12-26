import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

const repetitions = 5;
const historyLength = 10;

class Project {
  const Project({
    required this.name,
    required this.repository,
    required this.revision,
    required this.package,
    required this.runner,
    required this.source,
    required this.before,
    required this.after,
    required this.test,
  });

  final String name;
  final String repository;
  final String revision;
  final String package;
  final String runner;
  final String source;
  final String before;
  final String after;
  final String test;

  String get checkout => p.absolute('build', 'bench', '.cache', name);
  String get root => p.normalize(p.join(checkout, package));
}

const streams = Project(
  name: 'stream_transform',
  repository: 'https://github.com/dart-lang/tools.git',
  revision: '23cb6c3dc0c6ab6199b12f989ed804cd4341e96d',
  package: 'pkgs/stream_transform',
  runner: 'dart',
  source: 'lib/src/where.dart',
  before: 'if (await test(element))',
  after: 'if (!await test(element))',
  test: 'test/async_where_test.dart',
);

const editor = Project(
  name: 'appflowy_editor',
  repository: 'https://github.com/AppFlowy-IO/appflowy-editor.git',
  revision: '01eccc6ee36bd07698bd80915289fe7070478cd2',
  package: '.',
  runner: 'flutter',
  source: 'lib/src/core/document/path.dart',
  before: '..add(last + 1);',
  after: '..add(last + 2);',
  test: 'test/core/document/path_test.dart',
);

final selector = p.absolute('build', 'bench', 'selector');

final benchmarkEnvironment = {
  for (final MapEntry(:key, :value) in Platform.environment.entries)
    if (!key.startsWith('GIT_')) key: value,
};

Future<ProcessResult> start(String executable, List<String> args, String cwd) =>
    Process.run(
      executable,
      args,
      workingDirectory: cwd,
      environment: benchmarkEnvironment,
      includeParentEnvironment: false,
    );

Future<String> run(String executable, List<String> args, String cwd) async {
  final result = await start(executable, args, cwd);
  if (result.exitCode != 0) {
    throw StateError(
      '$executable ${args.join(' ')}\n${result.stdout}\n${result.stderr}',
    );
  }
  return result.stdout as String;
}

Future<String> git(Project project, List<String> args) => run('git', [
  '--git-dir=${p.join(project.checkout, '.git')}',
  '--work-tree=${project.checkout}',
  ...args,
], project.checkout);

Future<void> fetch(Project project) async {
  if (!Directory(p.join(project.checkout, '.git')).existsSync()) {
    await Directory(project.checkout).create(recursive: true);
    await git(project, ['init', '--quiet']);
    if (project.package != '.') {
      await git(project, ['sparse-checkout', 'set', project.package]);
    }
  }
  final known = await start('git', [
    '--git-dir=${p.join(project.checkout, '.git')}',
    'cat-file',
    '-e',
    '${project.revision}^{commit}',
  ], project.checkout);
  if (known.exitCode != 0) {
    await git(project, [
      'fetch',
      '--quiet',
      '--depth=${historyLength + 1}',
      project.repository,
      project.revision,
    ]);
  }
}

Future<void> checkout(
  Project project,
  String revision, {
  String locks = 'bench/locks',
}) async {
  await git(project, ['checkout', '--quiet', '--force', '--detach', revision]);
  final manifest = await File(
    p.join(project.root, 'pubspec.yaml'),
  ).readAsString();
  final resolved = File(
    p.join(project.root, '.dart_tool', 'bench_resolved_pubspec.yaml'),
  );
  if (revision == project.revision) {
    await File(
      '$locks/${project.name}.lock',
    ).copy(p.join(project.root, 'pubspec.lock'));
    await run(project.runner, [
      'pub',
      'get',
      '--enforce-lockfile',
      '--no-example',
    ], project.root);
  } else if (!resolved.existsSync() ||
      await resolved.readAsString() != manifest) {
    await run(project.runner, ['pub', 'get'], project.root);
    await resolved.writeAsString(manifest);
  }
  await git(project, ['checkout', '--quiet', '--force', revision]);
  final status = await git(project, ['status', '--porcelain']);
  if (status.isNotEmpty) throw StateError('${project.name} is dirty:\n$status');
}

double median(List<double> values) =>
    (values.toList()..sort())[values.length ~/ 2];

Future<({Map<String, dynamic> plan, double ms})> select(
  Project project,
  String base,
) async {
  final times = <double>[];
  String? output;
  for (var i = 0; i < repetitions; i++) {
    final watch = Stopwatch()..start();
    final current = await run(selector, [
      'select',
      '--check-extensions',
      '--base',
      base,
      '--root',
      project.root,
    ], project.root);
    times.add(watch.elapsedMicroseconds / 1000);
    output ??= current;
    if (output != current) throw StateError('Unstable plan for $base');
  }
  final plan = jsonDecode(output!) as Map<String, dynamic>;
  final package = (plan['packages'] as List).single as Map<String, dynamic>;
  return (plan: {...plan, ...package}, ms: median(times));
}

typedef _Outcome = ({
  String file,
  String name,
  int? line,
  int? column,
  String status,
});

typedef TestRun = ({
  double ms,
  Set<String> failures,
  Map<String, List<String>> loadErrors,
  Map<_Outcome, int> outcomes,
});

Future<TestRun> runTests(
  String root,
  String runner,
  List<String> paths, {
  required int files,
  required bool? passes,
  bool allowLoadFailures = false,
}) async {
  final watch = Stopwatch()..start();
  final result = await start(runner, [
    'test',
    if (runner == 'flutter') ...['--no-pub', '-j', '4'],
    '--reporter=json',
    ...paths,
  ], root);
  final ms = watch.elapsedMicroseconds / 1000;
  final suites = <int, String>{};
  final tests = <int, Map<String, dynamic>>{};
  final failures = <String>{};
  final errors = <int, List<String>>{};
  final loadErrors = <String, List<String>>{};
  final outcomes = <_Outcome, int>{};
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
        outcomes[outcome] = (outcomes[outcome] ?? 0) + 1;
      case 'done':
        success = event['success'] as bool?;
    }
  }
  final ran = suites.values.toSet();
  if (success == null ||
      errors.isNotEmpty ||
      (passes != null && success != passes) ||
      tests.isNotEmpty ||
      ran.length != files ||
      !ran.containsAll(paths) ||
      success != (result.exitCode == 0) ||
      success != failures.isEmpty) {
    throw StateError(
      '$root: exit ${result.exitCode}, ${ran.length}/$files files, '
      'failures $failures\n${result.stderr}',
    );
  }
  return (
    ms: ms,
    failures: failures,
    loadErrors: loadErrors,
    outcomes: outcomes,
  );
}

Future<Map<String, Object?>> compare(
  Project project,
  String name,
  String path,
  String Function(String) edit, {
  required int pairs,
  required bool passes,
  required Set<String>? expected,
  Set<String>? expectedFailures,
  ({Set<String> keep, int total})? review,
}) async {
  final file = File(p.join(project.root, path));
  final original = await file.readAsString();
  final edited = edit(original);
  if (edited == original) throw StateError('$path no longer matches the edit.');
  await file.writeAsString(edited);
  try {
    final (:plan, :ms) = await select(project, project.revision);
    if (plan['mode'] != 'selected') {
      throw StateError(
        'Cannot compare $name with a ${plan['mode']} plan: ${plan['reason']}',
      );
    }
    final selected = (plan['tests'] as List).cast<String>();
    final actual = selected.toSet();
    if (actual.isEmpty) throw StateError('No tests selected for $name.');
    final total = plan['total_tests'] as int;
    if (review != null && total != review.total) {
      throw StateError(
        'Expected ${review.total} test files for $name, got $total.',
      );
    }
    final selectedTimes = <double>[];
    final completeTimes = <double>[];
    var failures = expectedFailures;
    Future<TestRun> measure(bool full) async {
      final result = await runTests(
        project.root,
        project.runner,
        full ? [] : selected,
        files: full ? total : selected.length,
        passes: full ? passes : null,
      );
      (full ? completeTimes : selectedTimes).add(result.ms);
      return result;
    }

    for (var i = 0; i < pairs; i++) {
      final first = await measure(i.isEven);
      final second = await measure(i.isOdd);
      final (suite, selection) = i.isEven ? (first, second) : (second, first);
      final full = suite.failures;
      final subset = selection.failures;
      if (failures != null &&
          (failures.length != full.length || !failures.containsAll(full))) {
        throw StateError(
          'Unexpected full suite failures for $name. '
          'Missing ${failures.difference(full)}, extra ${full.difference(failures)}',
        );
      }
      failures = full;
      if (full.length != subset.length || !full.containsAll(subset)) {
        throw StateError(
          'Missing failures: ${full.difference(subset)}; selected only: ${subset.difference(full)}',
        );
      }
      for (final test in {...suite.outcomes.keys, ...selection.outcomes.keys}) {
        if (actual.contains(test.file) &&
            suite.outcomes[test] != selection.outcomes[test]) {
          throw StateError(
            'Different outcomes for $test: full ${suite.outcomes[test] ?? 0}, '
            'selected ${selection.outcomes[test] ?? 0}',
          );
        }
      }
    }
    if (expected != null &&
        (actual.difference(expected).isNotEmpty ||
            expected.difference(actual).isNotEmpty)) {
      throw StateError(
        'Unexpected files: ${actual.difference(expected)}; missing: ${expected.difference(actual)}',
      );
    }
    return {
      'project': project.name,
      'case': name,
      'selected': selected.length,
      if (review != null)
        'extras': actual.difference(review.keep).toList()..sort(),
      'total': total,
      'mode': plan['mode'],
      'pairs': pairs,
      'selected_samples_ms': selectedTimes.map((v) => v.round()).toList(),
      'complete_samples_ms': completeTimes.map((v) => v.round()).toList(),
      'selector_ms': ms.round(),
      'selected_tests_ms': median(selectedTimes).round(),
      'complete_tests_ms': median(completeTimes).round(),
      'failures': failures!.toList()..sort(),
    };
  } finally {
    await file.writeAsString(original);
  }
}

Future<
  ({
    Set<String> tests,
    Set<String> keep,
    Set<String> regression,
    Set<String> control,
  })
>
_pathExpectations(Set<String> files) async {
  final failures =
      jsonDecode(await File('bench/path_failures.json').readAsString()) as Map;
  final regression = (failures['regression'] as List).cast<String>().toSet();
  final control = {
    ...regression,
    ...(failures['throw_only'] as List).cast<String>(),
  };
  Set<String> failureFiles(Set<String> failures) =>
      failures.map((identity) => identity.split(': ').first).toSet();
  final failed = failureFiles(regression);
  final observed = failureFiles(control);
  final unreviewed = files.toSet();
  void record(String file) {
    if (!unreviewed.remove(file)) {
      throw StateError('Unknown or repeated AppFlowy test: $file');
    }
  }

  for (final file in await File('bench/path_unrelated.txt').readAsLines()) {
    record(file);
  }
  final rows = await File('bench/path_review.tsv').readAsLines();
  if (rows.first !=
      'file\tclassification\tthrow\tfirst_edge\tfilter_match\tevidence\treason\tselected') {
    throw StateError('Unexpected header in bench/path_review.tsv');
  }
  final expected = <String>{};
  for (final row in rows.skip(1)) {
    final [file, classification, threw, _, _, _, _, selected] = row.split('\t');
    record(file);
    final positive = switch ((classification, threw, selected)) {
      ('required' || 'reaches' || 'uncertain', 'yes', 'yes') => true,
      ('unrelated', '-', 'yes' || '-') => false,
      _ => throw StateError(
        'Invalid review for $file: $classification, $threw, $selected',
      ),
    };
    if (positive != observed.contains(file) ||
        (classification == 'required') != failed.contains(file)) {
      throw StateError('Review and observed failures disagree for $file');
    }
    if (selected == 'yes') expected.add(file);
  }
  if (unreviewed.isNotEmpty || !expected.containsAll(observed)) {
    throw StateError(
      'Unreviewed tests: $unreviewed, missing failures: ${observed.difference(expected)}',
    );
  }
  return (
    tests: expected,
    keep: observed,
    regression: regression,
    control: control,
  );
}

Future<List<Map<String, Object?>>> history(Project project) async {
  final commits = LineSplitter.split(
    await git(project, [
      'rev-list',
      '--first-parent',
      '--reverse',
      '--max-count=$historyLength',
      project.revision,
    ]),
  );
  final rows = <Map<String, Object?>>[];
  for (final commit in commits) {
    await checkout(project, commit);
    final (:plan, :ms) = await select(project, '$commit^');
    rows.add({
      'project': project.name,
      'commit': commit,
      'mode': plan['mode'],
      'reason': plan['reason'],
      'selected': (plan['tests'] as List).length,
      'total': plan['total_tests'],
      'selector_ms': ms.round(),
    });
  }
  return rows;
}

void report(
  List<Map<String, Object?>> plans,
  List<Map<String, Object?>> tests,
) {
  stdout.writeln('| Commit | Plan | Files | Selector |');
  stdout.writeln('| --- | --- | ---: | ---: |');
  for (final row in plans) {
    stdout.writeln(
      '| `${(row['commit'] as String).substring(0, 7)}` | ${row['mode']} | '
      '${row['selected']}/${row['total']} | ${row['selector_ms']} ms |',
    );
  }
  stdout.writeln('\n| Case | Files | Selector + tests | Complete suite |');
  stdout.writeln('| --- | ---: | ---: | ---: |');
  String seconds(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';
  for (final row in tests) {
    if (row['case'] == 'baseline') continue;
    final workflow =
        (row['selector_ms'] as int) + (row['selected_tests_ms'] as int);
    stdout.writeln(
      '| ${row['project']}, ${row['case']} | '
      '${row['selected']}/${row['total']} | ${seconds(workflow)} | '
      '${seconds(row['complete_tests_ms'] as int)} |',
    );
  }
}

Future<void> main(List<String> arguments) async {
  final suites = arguments.contains('--suites');
  if (arguments.length != (suites ? 1 : 0)) {
    stderr.writeln('Usage: dart run bench/run.dart [--suites]');
    exitCode = 64;
    return;
  }
  final watch = Stopwatch()..start();
  await Directory(p.dirname(selector)).create(recursive: true);
  await Future.wait([
    run(Platform.resolvedExecutable, [
      'compile',
      'exe',
      'bin/affected_tests.dart',
      '-o',
      selector,
    ], Directory.current.path),
    fetch(streams),
    fetch(editor),
  ]);

  final plans = await history(editor);
  await checkout(streams, streams.revision);
  final tests = <Map<String, Object?>>[];
  for (final project in [streams, if (suites) editor]) {
    final files = Directory(p.join(project.root, 'test'))
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('_test.dart'))
        .map((f) => p.relative(f.path, from: project.root))
        .toSet();
    final baseline = await runTests(
      project.root,
      project.runner,
      [],
      files: files.length,
      passes: true,
    );
    stderr.writeln('${project.name} baseline passed (${files.length} files)');
    final path = project == editor ? await _pathExpectations(files) : null;
    final review = path == null ? null : (keep: path.keep, total: files.length);
    tests.addAll([
      {
        'project': project.name,
        'case': 'baseline',
        'total': files.length,
        'complete_tests_ms': baseline.ms.round(),
      },
      await compare(
        project,
        'test edit',
        project.test,
        (source) => '$source\n',
        pairs: project == streams ? repetitions : 1,
        passes: true,
        expected: {project.test},
      ),
      await compare(
        project,
        'regression',
        project.source,
        (source) => source.replaceFirst(project.before, project.after),
        pairs: project == streams ? repetitions : 1,
        passes: false,
        expected: path?.tests ?? {streams.test},
        expectedFailures: path?.regression,
        review: review,
      ),
      if (path != null) ...[
        await compare(
          editor,
          'next throws',
          editor.source,
          (source) => source.replaceFirst(
            RegExp(r'  Path get next \{.*?\n  \}', dotAll: true),
            "  Path get next {\n    throw StateError('next');\n  }",
          ),
          pairs: 1,
          passes: false,
          expected: path.tests,
          expectedFailures: path.control,
          review: review,
        ),
        await compare(
          project,
          'leaf',
          'lib/src/render/toolbar/toolbar_item_widget.dart',
          (s) => s.replaceFirst(
            'item.iconBuilder!(isHighlight)',
            'item.iconBuilder!(false)',
          ),
          pairs: 1,
          passes: false,
          expected: {'test/render/toolbar/toolbar_item_widget_test.dart'},
        ),
      ],
    ]);
  }

  final project = Directory.current.path;
  final selectorCommit = await run('git', [
    'log',
    '-1',
    '--format=%H',
    '--',
    'bin',
    'lib',
    'pubspec.yaml',
  ], project);
  final flutter = await run('flutter', ['--version'], project);
  final output = File(p.join('build', 'bench', 'results.json'));
  final results = const JsonEncoder.withIndent('  ').convert({
    'selector': selectorCommit.trim(),
    'dart': Platform.version,
    'flutter': const LineSplitter().convert(flutter).first,
    'plans': plans,
    'tests': tests,
  });
  await output.writeAsString('$results\n');
  report(plans, tests);
  stderr.writeln('Wrote ${output.path} in ${watch.elapsed.inSeconds} s.');
}
