import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'replay.dart' show Json, run, selector, suite, tools;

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
  List<String>? files;
  for (final sha in commits) {
    git(['checkout', '-q', '--detach', sha]);
    if (git(['status', '--porcelain']).isNotEmpty ||
        git(['rev-parse', 'HEAD:$target']) != tree ||
        digest() != hash) {
      throw StateError('Drift at $sha');
    }
    final data =
        jsonDecode(run(root, selector, ['select', '--base', 'HEAD^'])) as Json;
    final changed = List<String>.from(data['changed_files'] as List<dynamic>);
    final package = (data['packages'] as List<dynamic>).single as Json;
    final current = List<String>.from(package['tests'] as List<dynamic>);
    files ??= current;
    if (data['head'] != sha ||
        data['mode'] != 'full' ||
        changed.isEmpty ||
        changed.any((path) => path.startsWith('$target/')) ||
        jsonEncode(files) != jsonEncode(current)) {
      throw StateError('$data');
    }
    rows.add({'head': sha, 'reason': data['reason']});
  }
  git(['checkout', '-q', '--detach', head]);
  final times = <int>[];
  int? passed;
  for (var i = 0; i < 5; i++) {
    final result = suite(root, []);
    passed ??= result['passed'] as int;
    if (result['passed'] != passed ||
        jsonEncode(files) != jsonEncode(result['files']) ||
        digest() != hash) {
      throw StateError('$result');
    }
    times.add(result['ms'] as int);
  }
  final result = {
    'repo': tools,
    'target': target,
    'tree': tree,
    'sha256': hash,
    'mode': 'full',
    'files': files,
    'passed': passed,
    'fullMs': times,
    'commits': rows,
  };
  File('build/mono77/history.json').writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(result)}\n',
  );
}
