import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../run.dart' show benchmarkEnvironment;

const bloc = 'felangel/bloc';
const test = 'dart-lang/test';
const tools = 'dart-lang/tools';
const siblingApp = 'packages/hydrated_bloc/example/lib/main.dart';
const oldDocs = 'docs/src/content/docs/linting/*.mdx';
const newDocs = 'docs/src/content/docs/lint/*.mdx';
const cases = [
  (bloc, '57a02264a155b6146deffbce7c0f19a4d8b2bbb5', [siblingApp]),
  (
    bloc,
    '99700429111dadd642c11853031aa0f606a379be',
    ['docs/astro.config.mjs', oldDocs, newDocs],
  ),
  (
    bloc,
    '078e69bb6d8aa215c5f77734732b3e46fcf15182',
    ['examples/flutter_counter/README.md'],
  ),
  (
    test,
    '5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e',
    ['pkgs/matcher/CHANGELOG.md'],
  ),
  (
    test,
    'cd776c8b24fb2856782490dac69bbb0381095687',
    ['pkgs/checks/CHANGELOG.md'],
  ),
  (
    tools,
    '23cb6c3dc0c6ab6199b12f989ed804cd4341e96d',
    ['pkgs/cli_util/CHANGELOG.md'],
  ),
];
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

Json suite(String root, List<String> files, {bool broken = false}) {
  final watch = Stopwatch()..start();
  final r = execute(root, Platform.resolvedExecutable, [
    'test',
    '-r',
    'json',
    if (broken) ...['--timeout', '2s'],
    ...files,
  ]);
  watch.stop();
  return suiteResult(r, watch.elapsedMilliseconds, broken: broken);
}

Json suiteResult(ProcessResult r, int ms, {bool broken = false}) {
  final suites = <int, String>{};
  final names = <int, String>{};
  final failed = <String>[];
  var passed = 0;
  bool? success;
  for (final line in const LineSplitter().convert(r.stdout as String)) {
    if (!line.startsWith('{')) continue;
    final event = jsonDecode(line) as Json;
    switch (event['type']) {
      case 'suite':
        final s = event['suite'] as Json;
        suites[s['id'] as int] = s['path'] as String;
      case 'testStart':
        final t = event['test'] as Json;
        names[t['id'] as int] = '${suites[t['suiteID']]}: ${t['name']}';
      case 'testDone':
        if (event['result'] != 'success') {
          failed.add(names[event['testID']]!);
        } else if (event['hidden'] == false && event['skipped'] == false) {
          passed++;
        }
      case 'done':
        success = event['success'] as bool;
    }
  }
  if (success != !broken ||
      (r.exitCode == 0) == broken ||
      failed.isEmpty == broken ||
      passed == 0) {
    throw StateError('${r.stdout}\n${r.stderr}');
  }
  return {
    'ms': ms,
    'passed': passed,
    'failed': failed..sort(),
    'files': suites.values.toList()..sort(),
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

Map<String, Json> compare(String root, Map<String, List<String>> options) {
  final plans = <String, Json>{};
  final times = {for (final key in options.keys) key: <int>[]};
  for (var i = 0; i < 5; i++) {
    final order = options.keys.toList();
    for (final key in i.isEven ? order : order.reversed) {
      final watch = Stopwatch()..start();
      final data = plan(root, options[key]!);
      times[key]!.add(watch.elapsedMilliseconds);
      if (jsonEncode(plans.putIfAbsent(key, () => data)) != jsonEncode(data)) {
        throw StateError('Unstable $key plan at $root');
      }
    }
  }
  for (final key in plans.keys) {
    plans[key]!['planMs'] = times[key];
  }
  return plans;
}

void main() {
  final results = <Json>[];
  for (final (repo, sha, ignore) in cases) {
    final dir = 'build/mono77/${sha.substring(0, 7)}';
    stderr.writeln(dir);
    String git(List<String> args) => run(dir, 'git', args);
    if (!Directory(dir).existsSync()) {
      Directory(dir).createSync(recursive: true);
      git(['init', '-q']);
      git(['fetch', '-q', '--depth=2', 'https://github.com/$repo.git', sha]);
      git(['checkout', '-q', '--detach', sha]);
    }
    final target = switch (repo) {
      bloc => 'packages/bloc_test',
      test => 'pkgs/checks',
      _ => 'pkgs/cli_util',
    };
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
    final plans = compare(root, variants(ignore));
    final baseline = plans['default']!;
    final scoped = plans['scoped']!;
    final all = files(baseline);
    final some = files(scoped);
    final sibling = ignore.contains(siblingApp);
    void verify(Json actual, Json expected) {
      if (actual['mode'] != expected['mode'] ||
          jsonEncode(files(actual)) != jsonEncode(files(expected))) {
        throw StateError('$actual != $expected');
      }
    }

    if (baseline['head'] != sha || baseline['mode'] != 'full') {
      throw StateError('$baseline');
    }
    verify(plans['isolated']!, sibling ? scoped : baseline);
    verify(plans['combined']!, scoped);
    if ((sibling || ignore.contains(oldDocs)) && some.isNotEmpty) {
      throw StateError('$scoped');
    }
    final extra = <String, String>{};
    void probe(String label, List<String> patterns, [String? force]) {
      final args = [
        ...exclusions(patterns),
        if (force != null) ...['--full-on', force],
      ];
      final original = plan(root, args);
      final current = plan(root, [isolated, ...args]);
      verify(original, baseline);
      verify(current, baseline);
      final reason = current['reason'] as String;
      if (reason != original['reason'] ||
          (force != null && !reason.contains("--full-on '$force'"))) {
        throw StateError('$original $current');
      }
      extra[label] = reason;
    }

    if (sibling) probe('force sibling', [], siblingApp);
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
    void measure(bool subset) {
      final result = suite(root, subset ? some : []);
      final name = subset ? 'selected' : 'full';
      final count = result['passed'] as int;
      if (jsonEncode(result['files']) != jsonEncode(subset ? some : all) ||
          counts.putIfAbsent(name, () => count) != count) {
        throw StateError('$result');
      }
      (subset ? selectedMs : fullMs).add(result['ms'] as int);
    }

    for (var i = 0; i < 5; i++) {
      final subset = some.isNotEmpty && some.length < all.length;
      if (subset && i.isOdd) measure(true);
      measure(false);
      if (subset && i.isEven) measure(true);
    }
    final row = <String, dynamic>{
      'repo': repo,
      'lock': p.relative(lock.path, from: dir),
      'sha256': hash,
      'ignore': ignore,
      'default': baseline,
      for (final key in ['scoped', 'isolated', 'combined'])
        key: {
          'mode': plans[key]!['mode'],
          'reason': plans[key]!['reason'],
          'files': files(plans[key]!),
          'isolated_files': ?plans[key]!['isolated_files'],
          'planMs': plans[key]!['planMs'],
        },
      'probes': extra,
      'passed': counts,
      'fullMs': fullMs,
      'selectedMs': selectedMs,
    };
    results.add(row);
    if (repo == tools) {
      const path = 'pkgs/cli_util/lib/src/components/keys.dart';
      git(['restore', '--source=HEAD^', '--worktree', path]);
      try {
        final broken = plan(root, [isolated, ...exclusions(ignore)]);
        verify(broken, plan(root, exclusions(ignore)));
        verify(plan(root, [isolated]), baseline);
        final selected = files(broken);
        if (broken['mode'] != 'selected' ||
            selected.length != 1 ||
            selected.single != 'test/keys_test.dart') {
          throw StateError('$broken');
        }
        final full = suite(root, [], broken: true);
        final subset = suite(root, selected, broken: true);
        final failures = full['failed'] as List<String>;
        if (failures.length != 5 ||
            failures.any(
              (name) => !name.startsWith('test/keys_test.dart: keys '),
            ) ||
            jsonEncode(failures) != jsonEncode(subset['failed']) ||
            jsonEncode(full['files']) != jsonEncode(all) ||
            jsonEncode(subset['files']) != jsonEncode(selected)) {
          throw StateError('$full $subset');
        }
        row['regression'] = {'plan': broken, 'full': full, 'selected': subset};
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
