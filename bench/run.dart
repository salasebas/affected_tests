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

Future<({double ms, Set<String> failures})> runTests(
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
  final tests = <int, String>{};
  final failures = <String>{};
  final finished = <int>{};
  final errors = <int>{};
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
        tests[test['id'] as int] =
            '${suites[test['suiteID']]}: ${test['name']}';
      case 'error':
        errors.add(event['testID'] as int);
      case 'testDone':
        final id = event['testID'] as int;
        finished.add(id);
        if (event['result'] != 'success') {
          final identity = tests[id]!;
          if ((!allowLoadFailures && identity.contains(': loading ')) ||
              identity.contains(': (setUpAll)') ||
              identity.contains(': (tearDownAll)')) {
            throw StateError('Suite setup or teardown failed: $identity');
          }
          failures.add(identity);
        } else if (errors.contains(id)) {
          throw StateError('Inconsistent or retried test: ${tests[id]}');
        }
        errors.remove(id);
      case 'done':
        success = event['success'] as bool?;
    }
  }
  final ran = suites.values.toSet();
  if (success == null ||
      errors.isNotEmpty ||
      (passes != null && success != passes) ||
      finished.length != tests.length ||
      ran.length != files ||
      !ran.containsAll(paths) ||
      success != (result.exitCode == 0) ||
      success != failures.isEmpty) {
    throw StateError(
      '$root: exit ${result.exitCode}, ${ran.length}/$files files, '
      'failures $failures\n${result.stderr}',
    );
  }
  return (ms: ms, failures: failures);
}

Future<Map<String, Object?>> compare(
  Project project,
  String name,
  String path,
  String Function(String) edit, {
  required int pairs,
  required bool passes,
  required Set<String>? expected,
}) async {
  final file = File(p.join(project.root, path));
  final original = await file.readAsString();
  final edited = edit(original);
  if (edited == original) throw StateError('$path no longer matches the edit.');
  await file.writeAsString(edited);
  try {
    final (:plan, :ms) = await select(project, project.revision);
    final selected = (plan['tests'] as List).cast<String>();
    if (plan['mode'] != 'selected') {
      throw StateError('Unexpected $name plan: $plan');
    }
    final total = plan['total_tests'] as int;
    final selectedTimes = <double>[];
    final completeTimes = <double>[];
    Set<String>? failures;
    Future<Set<String>> measure(bool full) async {
      if (!full && selected.isEmpty) return {};
      final result = await runTests(
        project.root,
        project.runner,
        full ? [] : selected,
        files: full ? total : selected.length,
        passes: full ? passes : null,
      );
      (full ? completeTimes : selectedTimes).add(result.ms);
      return result.failures;
    }

    for (var i = 0; i < pairs; i++) {
      final first = await measure(i.isEven);
      final second = await measure(i.isOdd);
      final (full, subset) = i.isEven ? (first, second) : (second, first);
      if (failures != null &&
          (failures.length != full.length || !failures.containsAll(full))) {
        throw StateError('Unstable full suite for $name: $failures and $full');
      }
      failures = full;
      if (full.length != subset.length || !full.containsAll(subset)) {
        throw StateError(
          'Missing failures: ${full.difference(subset)}; selected only: ${subset.difference(full)}',
        );
      }
    }
    final actual = selected.toSet();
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
        expected: project == streams
            ? {streams.test}
            : files.difference({
                ...await File('bench/path_unrelated.txt').readAsLines(),
                'test/core/document/attributes_test.dart',
                'test/service/shortcut_event/keybinding_test.dart',
              }),
      ),
      if (project == editor)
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
