import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

Future<void> createWorkspace(Repo repo) async {
  await repo.write('pubspec.yaml', '''
name: fixture
environment:
sdk: ^3.8.0
workspace:
  - packages/b package
  - packages/c
''');
  for (final entry in {'b': 'b package', 'c': 'c'}.entries) {
    final root = 'packages/${entry.value}';
    await repo.write('$root/pubspec.yaml', '''
name: ${entry.key}
environment:
sdk: ^3.8.0
resolution: workspace
''');
    await repo.write('$root/lib/value.dart', 'int value = 1;');
    await repo.write(
      '$root/test/value_test.dart',
      "import 'package:${entry.key}/value.dart'; void main() {}",
    );
  }
  await repo.write('lib/leaf.dart', "export 'package:b/value.dart';");
  await repo.write(
    'packages/b package/lib/value.dart',
    "export 'package:c/value.dart';",
  );
  final configFile = File(p.join(repo.path, '.dart_tool/package_config.json'));
  final config =
      jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
  for (final entry in {'b': 'b package', 'c': 'c'}.entries) {
    (config['packages'] as List).add({
      'name': entry.key,
      'rootUri': Directory(
        p.join(repo.path, 'packages', entry.value),
      ).uri.toString(),
      'packageUri': 'lib/',
      'languageVersion': '3.8',
    });
  }
  await configFile.writeAsString(jsonEncode(config));
  await repo.commit();
  await repo.git(['tag', '-f', 'baseline']);
}

Future<ProcessResult> selectWorkspace(Repo repo, List<String> extra) =>
    repo.call(['select', '--base', 'baseline', '--workspace', ...extra]);

List<dynamic> packages(ProcessResult result) {
  expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  return (jsonDecode(result.stdout as String) as Map)['packages'] as List;
}
