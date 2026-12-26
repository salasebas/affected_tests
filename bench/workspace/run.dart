import 'dart:convert';
import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;

import '../run.dart' show run, runTests;

const repo = 'https://github.com/dart-lang/build.git';
const revision = '753028b3d7e56ce0e5b721ca17ad82cfdbdf785a';
final root = p.absolute('build/workspace75/build');
const collection = 'built_types/built_collection';
const value = 'built_types/built_value';
const config = 'build_config';
const packages = {collection: 13, value: 30, config: 2};
const part = '$collection/lib/src/list/built_list.dart';
const independent = '$config/lib/src/input_set.dart';
const unrelatedToList = {
  '$collection/test/internal/copy_on_write_list_test.dart',
  '$collection/test/internal/copy_on_write_map_test.dart',
  '$collection/test/internal/copy_on_write_set_test.dart',
  '$collection/test/map/map_builder_test.dart',
  '$value/test/built_value_test.dart',
  '$value/test/json_object_test.dart',
  '$config/test/build_config_test.dart',
  '$config/test/errors_test.dart',
};

Future<void> prepare() async {
  if (!Directory('$root/.git').existsSync()) {
    await Directory(root).create(recursive: true);
    await run('git', ['init', '-q'], root);
    await run('git', ['fetch', '--depth=1', repo, revision], root);
    await run('git', ['checkout', '--detach', revision], root);
  }
  if ((await run('git', ['rev-parse', 'HEAD'], root)).trim() != revision ||
      (await run('git', ['status', '--porcelain'], root)).isNotEmpty) {
    throw StateError('Expected a clean checkout of $revision in $root.');
  }
  await File('bench/workspace/build.lock').copy('$root/pubspec.lock');
  await run('dart', ['pub', 'get', '--enforce-lockfile'], root);
  final resolved = await loadPackageConfig(
    File('$root/.dart_tool/package_config.json'),
  );
  for (final path in packages.keys) {
    if (!p.equals(p.fromUri(resolved[p.basename(path)]!.root), '$root/$path')) {
      throw StateError('Expected a local workspace member at $path.');
    }
  }
}

Future<({int ms, Set<String> failures})> measure(
  Set<String>? selected, {
  required bool defect,
}) async {
  var ms = 0.0;
  final failures = <String>{};
  for (final MapEntry(key: path, value: total) in packages.entries) {
    final tests = [
      for (final file in selected ?? <String>{})
        if (file.startsWith('$path/')) file.substring(path.length + 1),
    ];
    if (selected != null && tests.isEmpty) continue;
    final result = await runTests(
      '$root/$path',
      'dart',
      tests,
      files: selected == null ? total : tests.length,
      passes: selected == null ? !defect || path == config : null,
    );
    ms += result.ms;
    failures.addAll(result.failures.map((name) => '$path/$name'));
  }
  return (ms: ms.round(), failures: failures);
}

Future<Map<String, Object>> compare(String edit, Set<String> files) async {
  final defect = edit == part;
  final requiredFiles = defect
      ? files.difference(unrelatedToList)
      : files.where((file) => file.startsWith('$config/')).toSet();
  final file = File('$root/$edit');
  final original = await file.readAsString();
  final changed = defect
      ? original.replaceFirst('_list.map(f)', '_list.skip(1).map(f)')
      : '$original\n';
  if (changed == original) throw StateError('Edit did not apply to $edit.');
  await file.writeAsString(changed);
  try {
    final plan =
        jsonDecode(
              await run(p.absolute('build/selector'), [
                'select',
                '--base',
                revision,
                '--workspace',
                '--explain',
              ], root),
            )
            as Map<String, dynamic>;
    if (plan['mode'] != 'selected' ||
        (plan['changed_files'] as List).single != edit) {
      throw StateError(
        'Unexpected plan for $edit: ${plan['mode']} ${plan['reason']}',
      );
    }
    final selected = <String>{};
    final extras = <String, Object?>{};
    for (final member
        in (plan['packages'] as List).cast<Map<String, dynamic>>()) {
      final path = member['root'] as String;
      if (!packages.containsKey(path)) continue;
      for (final test in (member['tests'] as List).cast<String>()) {
        final name = '$path/$test';
        selected.add(name);
        if (!requiredFiles.contains(name)) {
          extras[name] = (member['explanations'] as Map)[test];
        }
      }
    }
    final fullTimes = <int>[];
    final selectedTimes = <int>[];
    final failures = <bool, Set<String>>{};
    for (var i = 0; i < 5; i++) {
      for (final full in i.isEven ? [true, false] : [false, true]) {
        final result = await measure(full ? null : selected, defect: defect);
        (full ? fullTimes : selectedTimes).add(result.ms);
        final previous = failures[full] ??= result.failures;
        if (previous.length != result.failures.length ||
            !previous.containsAll(result.failures)) {
          throw StateError(
            'Unstable failures for full=$full: $previous vs ${result.failures}',
          );
        }
      }
    }
    final missing = failures[true]!.difference(failures[false]!);
    final omitted = requiredFiles.difference(selected);
    if (missing.isNotEmpty ||
        omitted.isNotEmpty ||
        extras.isNotEmpty ||
        !failures[true]!.containsAll(failures[false]!)) {
      throw StateError(
        'Missing failures $missing, omitted files $omitted, extras $extras, failures $failures',
      );
    }
    return {
      'edit': edit,
      'mode': plan['mode'] as String,
      'required': requiredFiles.length,
      'selected': selected.toList()..sort(),
      'extras': extras,
      'missing_failures': missing.toList(),
      'full_failures': failures[true]!.toList()..sort(),
      'selected_failures': failures[false]!.toList()..sort(),
      'selected_runner_ms': selectedTimes,
      'full_runner_ms': fullTimes,
    };
  } finally {
    await file.writeAsString(original);
  }
}

Future<void> main() async {
  await prepare();
  final files = LineSplitter.split(
    await run('git', [
      'ls-files',
      for (final path in packages.keys) '$path/test',
    ], root),
  ).where((path) => path.endsWith('_test.dart')).toSet();
  final baseline = await measure(null, defect: false);
  final results = {
    'revision': revision,
    'dart': Platform.version,
    'selector': (await run('git', [
      'log',
      '-1',
      '--format=%H',
      '--',
      'bin',
      'lib',
      'pubspec.yaml',
    ], Directory.current.path)).trim(),
    'baseline_files': files.length,
    'baseline_ms': baseline.ms,
    'baseline_failures': baseline.failures.toList(),
    'cases': [await compare(part, files), await compare(independent, files)],
  };
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(results));
}
