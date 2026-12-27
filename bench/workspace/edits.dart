import 'dart:convert';
import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;

import '../project.dart';
import '../replay.dart';

const repo = 'https://github.com/dart-lang/build.git';
const revision = '753028b3d7e56ce0e5b721ca17ad82cfdbdf785a';
final root = p.absolute('build/bench/.cache/build');
const collection = 'built_types/built_collection';
const value = 'built_types/built_value';
const config = 'build_config';
const packages = [collection, value, config];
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
  for (final path in packages) {
    if (!p.equals(p.fromUri(resolved[p.basename(path)]!.root), '$root/$path')) {
      throw StateError('Expected a local workspace member at $path.');
    }
  }
}

List<Edit> workspaceEdits(Set<String> files) => [
  Edit(
    'BuiltList.map',
    part,
    '_list.map(f)',
    '_list.skip(1).map(f)',
    expected: files.difference(unrelatedToList),
    failures:
        (jsonDecode(File('bench/workspace/failures.json').readAsStringSync())
                as List)
            .cast<String>(),
    flags: ['--workspace'],
  ),
  Edit(
    'independent package',
    independent,
    RegExp(r'$'),
    '\n',
    expected: files.where((file) => file.startsWith('$config/')).toSet(),
    failures: null,
    flags: ['--workspace'],
  ),
];
