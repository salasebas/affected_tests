import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../run.dart' show benchmarkEnvironment;

const bloc = 'felangel/bloc';
const test = 'dart-lang/test';
const tools = 'dart-lang/tools';
const oldDocs = 'docs/src/content/docs/linting/*.mdx';
const newDocs = 'docs/src/content/docs/lint/*.mdx';
const cases = [
  (
    bloc,
    '57a02264a155b6146deffbce7c0f19a4d8b2bbb5',
    ['packages/hydrated_bloc/example/lib/main.dart'],
  ),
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
final selector = p.absolute('build/selector');
typedef Json = Map<String, dynamic>;

String run(String cwd, String executable, List<String> args) {
  final r = Process.runSync(
    executable,
    args,
    workingDirectory: cwd,
    environment: benchmarkEnvironment,
    includeParentEnvironment: false,
  );
  if (r.exitCode != 0) throw StateError('$args: ${r.stdout}\n${r.stderr}');
  return (r.stdout as String).trim();
}

Json suite(String root, List<String> files, {bool broken = false}) {
  final watch = Stopwatch()..start();
  final r = Process.runSync(
    Platform.resolvedExecutable,
    [
      'test',
      '-r',
      'json',
      if (broken) ...['--timeout', '2s'],
      ...files,
    ],
    workingDirectory: root,
    environment: benchmarkEnvironment,
    includeParentEnvironment: false,
  );
  watch.stop();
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
    'ms': watch.elapsedMilliseconds,
    'passed': passed,
    'failed': failed..sort(),
    'files': suites.values.toList()..sort(),
  };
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
    Json plan(List<String> exclusions, [String? force]) =>
        jsonDecode(
              run(root, selector, [
                'select',
                '--base',
                'HEAD^',
                for (final item in exclusions) ...['--ignore', item],
                if (force != null) ...['--full-on', force],
              ]),
            )
            as Json;
    final baseline = plan([]);
    final scoped = plan(ignore);
    List<String> files(Json data) => List<String>.from(
      (((data['packages'] as List<dynamic>).single as Json)['tests'])
          as List<dynamic>,
    );
    final all = files(baseline);
    final some = files(scoped);
    if (baseline['mode'] != 'full') throw StateError('$baseline');
    final extra = <String, String>{};
    if (ignore.contains(oldDocs)) {
      for (final glob in [oldDocs, newDocs]) {
        extra['omit $glob'] =
            plan(ignore.where((g) => g != glob).toList())['reason'] as String;
        extra['force $glob'] = plan(ignore, glob)['reason'] as String;
      }
    }
    if (repo == test && ignore.first.contains('checks')) {
      extra['force examples'] =
          plan(ignore, 'pkgs/checks/example/**')['reason'] as String;
    }
    if (ignore.first.startsWith('examples/')) {
      extra['force manifest'] =
          plan(ignore, 'pubspec.yaml')['reason'] as String;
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
      final compare = some.isNotEmpty && some.length < all.length;
      if (compare && i.isOdd) measure(true);
      measure(false);
      if (compare && i.isEven) measure(true);
    }
    final row = <String, dynamic>{
      'repo': repo,
      'lock': p.relative(lock.path, from: dir),
      'sha256': hash,
      'default': baseline,
      'ignore': ignore,
      'mode': scoped['mode'],
      'reason': scoped['reason'],
      'files': some,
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
        final broken = plan(ignore);
        final selected = files(broken);
        if (broken['mode'] != 'selected' || selected.isEmpty) {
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
