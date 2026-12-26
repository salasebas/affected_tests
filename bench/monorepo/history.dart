import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'replay.dart' hide main;

const expectedTests = 165;

int measure(String root, List<String> args, Json plan) {
  final watch = Stopwatch()..start();
  final result = execute(root, selector, [
    'run',
    '--base',
    'HEAD^',
    ...args,
    '--',
    Platform.resolvedExecutable,
    'test',
    '-r',
    'json',
  ]);
  watch.stop();
  final ms = watch.elapsedMilliseconds;
  final actual =
      jsonDecode((result.stderr as String).split('\n').first) as Json;
  final expected = Map.of(plan)..remove('planMs');
  if (result.exitCode != 0 || jsonEncode(actual) != jsonEncode(expected)) {
    throw StateError('${result.stderr}');
  }
  if (actual['mode'] == 'full') {
    final suite = suiteResult(result, ms);
    if (suite['passed'] != expectedTests ||
        jsonEncode(suite['files']) != jsonEncode(files(plan))) {
      throw StateError('$suite');
    }
  } else if (result.stdout != '') {
    throw StateError('${result.stdout}');
  }
  return ms;
}

void main() {
  const dir = 'build/mono77/history';
  const head = '0869afe6a420f4a19d4c3c057863f3066c2dc824';
  const target = 'pkgs/cli_util';
  const root = '$dir/$target';
  String git(List<String> args) => run(dir, 'git', args);
  if (!Directory(dir).existsSync()) {
    Directory(dir).createSync(recursive: true);
    git(['init', '-q']);
    git(['fetch', '-q', '--depth=21', 'https://github.com/$tools.git', head]);
  }
  final commits = git(['rev-list', '--first-parent', '-20', head]).split('\n');
  if (commits.length != 20) throw StateError('Missing history');
  git(['checkout', '-q', '--detach', head]);
  final tree = git(['rev-parse', 'HEAD:$target']);
  run(root, Platform.resolvedExecutable, ['pub', 'get', '--no-example']);
  final lock = File('$root/pubspec.lock');
  String digest() => sha256.convert(lock.readAsBytesSync()).toString();
  final hash = digest();
  final rows = <Json>[];
  const ignore = [
    'pkgs/html/lib/dom.dart',
    'pkgs/html/test/dom_mutation_test.dart',
  ];
  const reviewed = [
    '.github/workflows/sigstore.yaml',
    '.github/workflows/boring.yaml',
    '.github/workflows/boring_binaries.yaml',
    'pkgs/boring/tool/regenerate_hashes.dart',
    'pkgs/sigstore/LICENSE',
    'pkgs/source_span/analysis_options.yaml',
  ];
  final options = variants(ignore, combinedIgnore: reviewed);
  List<String>? all;
  for (final sha in commits) {
    git(['checkout', '-q', '--detach', sha]);
    if (git(['status', '--porcelain']).isNotEmpty ||
        git(['rev-parse', 'HEAD:$target']) != tree ||
        digest() != hash) {
      throw StateError('Drift at $sha');
    }
    stderr.writeln(sha);
    final plans = compare(root, options);
    final data = plans['default']!;
    final changed = List<String>.from(data['changed_files'] as List<dynamic>);
    all ??= files(data);
    if (data['head'] != sha ||
        data['mode'] != 'full' ||
        changed.isEmpty ||
        changed.any((path) => path.startsWith('$target/'))) {
      throw StateError('$data');
    }
    for (final plan in plans.values) {
      final expected = plan['mode'] == 'full' ? all : <String>[];
      if (jsonEncode(files(plan)) != jsonEncode(expected)) {
        throw StateError('$plan');
      }
    }
    if (plans['combined']!['mode'] != 'selected') {
      throw StateError('${plans['combined']}');
    }
    const order = ['default', 'isolated', 'combined'];
    final times = {for (final key in order) key: <int>[]};
    for (var i = 0; i < 5; i++) {
      for (final key in i.isEven ? order : order.reversed) {
        times[key]!.add(measure(root, options[key]!, plans[key]!));
      }
    }
    if (digest() != hash || git(['status', '--porcelain']).isNotEmpty) {
      throw StateError('Drift after $sha');
    }
    rows.add({
      'head': sha,
      for (final MapEntry(:key, :value) in plans.entries)
        key: {
          'mode': value['mode'],
          'reason': value['reason'],
          'planMs': value['planMs'],
          'runMs': ?times[key],
        },
    });
  }
  git(['checkout', '-q', '--detach', head]);
  final result = {
    'repo': tools,
    'target': target,
    'tree': tree,
    'sha256': hash,
    'ignore': ignore,
    'files': all,
    'combinedIgnore': reviewed,
    'passed': expectedTests,
    'commits': rows,
  };
  File('build/mono77/history.json').writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(result)}\n',
  );
}
