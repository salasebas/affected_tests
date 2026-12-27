import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'replay.dart' hide main;

const expectedTests = 165;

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
  final reference =
      jsonDecode(
            File('bench/monorepo/history_expected.json').readAsStringSync(),
          )
          as Json;
  final expected = (reference['commits'] as List<dynamic>).cast<Json>();
  final all = (reference['files'] as List<dynamic>).cast<String>();
  for (final sha in commits) {
    git(['checkout', '-q', '--detach', sha]);
    if (git(['status', '--porcelain']).isNotEmpty ||
        git(['rev-parse', 'HEAD:$target']) != tree ||
        digest() != hash) {
      throw StateError('Drift at $sha');
    }
    stderr.writeln(sha);
    final revision = Revision(sha, target, all.length, git);
    if (revision.changed.isEmpty ||
        revision.changed.any((path) => path.startsWith('$target/'))) {
      throw StateError('Expected changes outside $target at $sha');
    }
    final isolatedFiles = revision.changed
        .where((path) => !reviewed.contains(path))
        .toList();
    final row = expected.singleWhere((entry) => entry['head'] == sha);
    final plans = compare(root, options);
    for (final MapEntry(:key, :value) in plans.entries) {
      final pinned = row[key] as Json;
      revision.verify(
        value,
        pinned,
        pinned['mode'] == 'full' ? all : const [],
        isolatedFiles:
            options[key]!.contains(isolated) && isolatedFiles.isNotEmpty
            ? isolatedFiles
            : null,
      );
    }
    final times = measureRuns(root, options, plans, const {
      'full': expectedTests,
    });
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
          'runMs': times[key]!,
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
