import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../run.dart' show benchmarkEnvironment, repetitions;
import '../test_results.dart';

const test = 'dart-lang/test';
const tools = 'dart-lang/tools';
const keysFix = '23cb6c3dc0c6ab6199b12f989ed804cd4341e96d';
const bloc = (repo: 'felangel/bloc', target: 'packages/bloc_test');
const checks = (repo: test, target: 'pkgs/checks');
const targets = {
  '57a02264a155b6146deffbce7c0f19a4d8b2bbb5': bloc,
  '99700429111dadd642c11853031aa0f606a379be': bloc,
  '078e69bb6d8aa215c5f77734732b3e46fcf15182': bloc,
  '5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e': checks,
  'cd776c8b24fb2856782490dac69bbb0381095687': checks,
  keysFix: (repo: tools, target: 'pkgs/cli_util'),
};
const siblingApp = 'packages/hydrated_bloc/example/lib/main.dart';
const oldDocs = 'docs/src/content/docs/linting/*.mdx';
const newDocs = 'docs/src/content/docs/lint/*.mdx';
final selector = p.absolute('build/mono77/selector');
typedef Json = Map<String, dynamic>;

ProcessResult execute(String cwd, String executable, List<String> args) =>
    Process.runSync(
      executable,
      args,
      workingDirectory: cwd,
      environment: benchmarkEnvironment,
      includeParentEnvironment: false,
    );

String run(String cwd, String executable, List<String> args) {
  final r = execute(cwd, executable, args);
  if (r.exitCode != 0) throw StateError('$args: ${r.stdout}\n${r.stderr}');
  return (r.stdout as String).trim();
}

(TestResults, int) suite(
  String root,
  List<String> files, {
  bool broken = false,
}) {
  final watch = Stopwatch()..start();
  final r = execute(root, Platform.resolvedExecutable, [
    'test',
    '-r',
    'json',
    if (broken) ...['--timeout', '2s'],
    ...files,
  ]);
  watch.stop();
  return (readTestResults(root, r, passes: !broken), watch.elapsedMilliseconds);
}

extension on TestResults {
  List<String> get sortedFailures => failures.toList()..sort();

  void verify(TestResults full, List<String> paths, int count) {
    if (passed == 0 ||
        passed != count ||
        jsonEncode(this.files) != jsonEncode(paths)) {
      throw StateError(
        'Expected $count passes in $paths, got $passed in ${this.files}',
      );
    }
    verifyOutcomes(full.outcomes, outcomes, paths.toSet());
  }

  Json report(int ms) => {
    'ms': ms,
    'passed': passed,
    'failed': sortedFailures,
    'files': this.files,
  };
}

const isolated = '--isolated-packages';

List<String> exclusions(List<String> ignore) => [
  for (final item in ignore) ...['--ignore', item],
];

Json plan(String root, List<String> args) =>
    jsonDecode(run(root, selector, ['select', '--base', 'HEAD^', ...args]))
        as Json;

List<String> files(Json data) => List<String>.from(
  ((data['packages'] as List<dynamic>).single as Json)['tests']
      as List<dynamic>,
);

Map<String, List<String>> variants(
  List<String> ignore, {
  List<String>? combinedIgnore,
}) => {
  'default': <String>[],
  'scoped': exclusions(ignore),
  'isolated': [isolated],
  'combined': [isolated, ...exclusions(combinedIgnore ?? ignore)],
};

Iterable<String> _sampleOrder(Iterable<String> modes) sync* {
  final order = modes.toList();
  for (var i = 0; i < repetitions; i++) {
    yield* i.isEven ? order : order.reversed;
  }
}

Map<String, Json> compare(String root, Map<String, List<String>> options) {
  final plans = <String, Json>{};
  final times = {for (final key in options.keys) key: <int>[]};
  for (final key in _sampleOrder(options.keys)) {
    final watch = Stopwatch()..start();
    final data = plan(root, options[key]!);
    times[key]!.add(watch.elapsedMilliseconds);
    if (jsonEncode(plans.putIfAbsent(key, () => data)) != jsonEncode(data)) {
      throw StateError('Unstable $key plan at $root');
    }
  }
  for (final key in plans.keys) {
    plans[key]!['planMs'] = times[key];
  }
  return plans;
}

ProcessResult _run(String root, List<String> flags, {bool broken = false}) =>
    execute(root, selector, [
      'run',
      '--base',
      'HEAD^',
      ...flags,
      '--',
      Platform.resolvedExecutable,
      'test',
      '-r',
      'json',
      if (broken) ...['--timeout', '2s'],
    ]);

Json _runPlan(ProcessResult result) =>
    jsonDecode((result.stderr as String).split('\n').first) as Json;

Map<String, List<int>> measureRuns(
  String root,
  Map<String, List<String>> options,
  Map<String, Json> plans,
  Map<String, int> counts, {
  TestResults? full,
}) {
  final times = {for (final key in options.keys) key: <int>[]};
  for (final key in _sampleOrder(options.keys)) {
    final watch = Stopwatch()..start();
    final result = _run(root, options[key]!);
    watch.stop();
    final ms = watch.elapsedMilliseconds;
    final actual = _runPlan(result);
    final expected = Map.of(plans[key]!)..remove('planMs');
    if (result.exitCode != 0 || jsonEncode(actual) != jsonEncode(expected)) {
      throw StateError('Unexpected $key run at $root: ${result.stderr}');
    }
    final tests = files(expected);
    if (tests.isEmpty) {
      if (result.stdout != '') throw StateError('${result.stdout}');
    } else {
      final suite = readTestResults(root, result, passes: true);
      if (expected['mode'] == 'full') full ??= suite;
      suite.verify(full!, tests, counts[expected['mode']]!);
    }
    times[key]!.add(ms);
  }
  return times;
}

class Revision {
  Revision(
    this.head,
    this.target,
    this.total,
    String Function(List<String>) git,
  ) : base = git(['rev-parse', 'HEAD^']),
      changed = git(_diff).split('\x00')
        ..removeLast()
        ..sort();

  static const _diff = [
    'diff',
    '--name-only',
    '--no-renames',
    '-z',
    'HEAD^',
    '--',
  ];
  final String head, base, target;
  final int total;
  final List<String> changed;

  void checkInputs(Json plan) {
    final package = (plan['packages'] as List<dynamic>).single as Json;
    if (plan['head'] != head ||
        plan['base'] != base ||
        jsonEncode(plan['changed_files']) != jsonEncode(changed) ||
        package['root'] != target ||
        package['name'] != p.posix.basename(target) ||
        package['total_tests'] != total) {
      throw StateError('Unexpected inputs for $target at $head: $plan');
    }
  }

  void verify(
    Json actual,
    Json expected,
    List<String> tests, {
    List<dynamic>? isolatedFiles,
  }) {
    checkInputs(actual);
    if (actual['mode'] != expected['mode'] ||
        actual['reason'] != expected['reason'] ||
        jsonEncode(actual['isolated_files']) != jsonEncode(isolatedFiles) ||
        jsonEncode(files(actual)) != jsonEncode(tests)) {
      throw StateError(
        "Expected ${expected['mode']} with $tests (${expected['reason']}), isolated $isolatedFiles. Got $actual",
      );
    }
  }
}

void main() {
  final cases =
      jsonDecode(File('bench/monorepo/results.json').readAsStringSync())
          as List<dynamic>;
  final byHead = {
    for (final row in cases.cast<Json>())
      (row['default'] as Json)['head'] as String: row,
  };
  if (cases.length != targets.length ||
      targets.entries.any((e) => byHead[e.key]?['repo'] != e.value.repo) ||
      byHead[keysFix]?['regression'] is! Json) {
    throw StateError(
      'Expected the six pinned commits and the keys regression.',
    );
  }
  final results = <Json>[];
  for (final MapEntry(key: sha, value: (:repo, :target)) in targets.entries) {
    final fixture = byHead[sha]!;
    final reference = fixture['default'] as Json;
    final ignore = (fixture['ignore'] as List<dynamic>).cast<String>();
    final dir = 'build/mono77/${sha.substring(0, 7)}';
    stderr.writeln(dir);
    String git(List<String> args) => run(dir, 'git', args);
    if (!Directory(dir).existsSync()) {
      Directory(dir).createSync(recursive: true);
      git(['init', '-q']);
      git(['fetch', '-q', '--depth=2', 'https://github.com/$repo.git', sha]);
      git(['checkout', '-q', '--detach', sha]);
    }
    final root = '$dir/$target';
    run(root, Platform.resolvedExecutable, ['pub', 'get', '--no-example']);
    final lock = File(
      File('$dir/pubspec.lock').existsSync()
          ? '$dir/pubspec.lock'
          : '$root/pubspec.lock',
    );
    String digest() => sha256.convert(lock.readAsBytesSync()).toString();
    final hash = digest();
    void check() {
      if (git(['rev-parse', 'HEAD']) != sha ||
          git(['status', '--porcelain']).isNotEmpty ||
          digest() != hash) {
        throw StateError('Checkout or lock drift in $dir');
      }
    }

    check();
    final all = files(reference);
    final revision = Revision(sha, target, all.length, git);
    revision.checkInputs(reference);
    final options = variants(ignore);
    final plans = compare(root, options);
    final baseline = plans['default']!;
    for (final MapEntry(:key, :value) in plans.entries) {
      final pinned = fixture[key] as Json;
      revision.verify(
        value,
        pinned,
        key == 'default'
            ? all
            : (pinned['files'] as List<dynamic>).cast<String>(),
        isolatedFiles: pinned['isolated_files'] as List<dynamic>?,
      );
    }
    final some = files(plans['scoped']!);
    final extra = <String, String>{};
    void probe(String label, List<String> patterns, [String? force]) {
      final args = [
        ...exclusions(patterns),
        if (force != null) ...['--full-on', force],
      ];
      final original = plan(root, args);
      final current = plan(root, [isolated, ...args]);
      final reason = (fixture['probes'] as Json)[label] as String;
      final expected = {'mode': 'full', 'reason': reason};
      revision.verify(original, expected, all);
      revision.verify(
        current,
        expected,
        all,
        isolatedFiles:
            (fixture['isolated'] as Json)['isolated_files'] as List<dynamic>?,
      );
      extra[label] = current['reason'] as String;
    }

    if (ignore.contains(siblingApp)) probe('force sibling', [], siblingApp);
    if (ignore.contains(oldDocs)) {
      for (final glob in [oldDocs, newDocs]) {
        probe('omit $glob', ignore.where((g) => g != glob).toList());
        probe('force $glob', ignore, glob);
      }
    }
    if (repo == test && ignore.first.contains('checks')) {
      probe('force examples', ignore, 'pkgs/checks/example/**');
    }
    if (ignore.first.startsWith('examples/')) {
      probe('force manifest', ignore, 'pubspec.yaml');
    }
    final fullMs = <int>[], selectedMs = <int>[];
    final counts = <String, int>{};
    TestResults? complete;
    void measure(bool subset) {
      final (result, ms) = suite(root, subset ? some : []);
      final name = subset ? 'selected' : 'full';
      if (!subset) complete ??= result;
      result.verify(
        complete!,
        subset ? some : all,
        (fixture['passed'] as Json)[name] as int,
      );
      counts[name] = result.passed;
      (subset ? selectedMs : fullMs).add(ms);
    }

    for (var i = 0; i < repetitions; i++) {
      final subset = some.isNotEmpty && some.length < all.length;
      if (subset && i.isOdd) measure(true);
      measure(false);
      if (subset && i.isEven) measure(true);
    }
    final times = measureRuns(root, options, plans, counts, full: complete);
    final row = <String, dynamic>{
      'repo': repo,
      'lock': p.relative(lock.path, from: dir),
      'sha256': hash,
      'ignore': ignore,
      'default': {...baseline, 'runMs': times['default']!},
      for (final key in ['scoped', 'isolated', 'combined'])
        key: {
          'mode': plans[key]!['mode'],
          'reason': plans[key]!['reason'],
          'files': files(plans[key]!),
          'isolated_files': ?plans[key]!['isolated_files'],
          'planMs': plans[key]!['planMs'],
          'runMs': times[key]!,
        },
      'probes': extra,
      'passed': counts,
      'fullMs': fullMs,
      'selectedMs': selectedMs,
    };
    results.add(row);
    if (sha == keysFix) {
      const path = 'pkgs/cli_util/lib/src/components/keys.dart';
      git(['restore', '--source=HEAD^', '--worktree', path]);
      try {
        final broken = plan(root, [isolated, ...exclusions(ignore)]);
        final regression = fixture['regression'] as Json;
        final pinned = regression['plan'] as Json;
        final selected = files(broken);
        final defect = Revision(sha, target, all.length, git);
        defect.checkInputs(pinned);
        defect.verify(broken, pinned, files(pinned));
        defect.verify(plan(root, exclusions(ignore)), pinned, files(pinned));
        defect.verify(plan(root, [isolated]), reference, all);
        final (full, fullTime) = suite(root, [], broken: true);
        final (subset, subsetTime) = suite(root, selected, broken: true);
        final failures = (regression['full'] as Json)['failed'];
        for (final (key, name, direct, expected, paths) in [
          ('default', 'full', full, reference, all),
          ('combined', 'selected', subset, pinned, selected),
        ]) {
          final count = (regression[name] as Json)['passed'] as int;
          direct.verify(full, paths, count);
          if (jsonEncode(direct.sortedFailures) != jsonEncode(failures)) {
            throw StateError('Unexpected $name failures: ${direct.failures}');
          }
          final result = _run(root, options[key]!, broken: true);
          defect.verify(_runPlan(result), expected, paths);
          final actual = readTestResults(root, result, passes: false);
          actual.verify(full, paths, count);
          if (actual.exitCode != direct.exitCode ||
              jsonEncode(actual.sortedFailures) != jsonEncode(failures)) {
            throw StateError(
              'Unexpected $key run: ${actual.exitCode} ${actual.failures}',
            );
          }
        }
        row['regression'] = {
          'plan': broken,
          'full': full.report(fullTime),
          'selected': subset.report(subsetTime),
        };
      } finally {
        git(['restore', '--worktree', path]);
      }
    }
    check();
    File('build/mono77/results.json').writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(results)}\n',
    );
  }
}
