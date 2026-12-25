import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  late String cache;
  setUp(() async {
    repo = currentRepo();
    final directory = await Directory.systemTemp.createTemp('hosted_cache');
    addTearDown(() => directory.delete(recursive: true));
    cache = await directory.resolveSymbolicLinks();
  });

  Future<void> resolve(
    Map<String, ({String manifest, String library})> packages, {
    String? at,
  }) async {
    final configFile = File(
      p.join(repo.path, '.dart_tool/package_config.json'),
    );
    final config =
        jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
    final lock = StringBuffer('packages:\n');
    for (final MapEntry(key: name, value: package) in packages.entries) {
      final root = Directory(p.join(at ?? cache, name));
      await Directory(p.join(root.path, 'lib')).create(recursive: true);
      await File(
        p.join(root.path, 'pubspec.yaml'),
      ).writeAsString('name: $name\n${package.manifest}');
      await File(
        p.join(root.path, 'lib/$name.dart'),
      ).writeAsString(package.library);
      (config['packages'] as List).add({
        'name': name,
        'rootUri': root.uri.toString(),
        'packageUri': 'lib/',
        'languageVersion': '3.8',
      });
      lock.write('  $name:\n    source: hosted\n');
    }
    await configFile.writeAsString(jsonEncode(config));
    await repo.write('.gitignore', '.dart_tool/\n.pub-cache/\n');
    await repo.write('pubspec.lock', '$lock');
    await repo.write(
      'test/other_test.dart',
      "import 'package:direct/direct.dart';\nvoid main() {}\n",
    );
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await repo.write('lib/leaf.dart', 'int value = 2;\n');
  }

  const both = ['test/leaf_test.dart', 'test/other_test.dart'];
  const importsBack = (
    manifest: 'dependencies:\n  fixture: any\n',
    library: "export 'package:fixture/leaf.dart';\n",
  );

  Future<void> expectBothTests(String dependency) async {
    final plan = await repo.plan();
    expect(plan['mode'], 'full');
    expect(
      plan['reason'],
      'Dependency $dependency depends on fixture. '
      'Use --workspace to follow its imports.',
    );
    expect(plan['tests'], both);
    final workspace = await repo.plan(['--workspace']);
    expect(workspace['mode'], 'selected', reason: '${workspace['reason']}');
    expect(((workspace['packages'] as List).single as Map)['tests'], both);
  }

  test('a dependency that imports the target back keeps its tests', () async {
    await resolve({'direct': importsBack});
    await expectBothTests('direct');
  });

  test('a second dependency that imports the target back does too', () async {
    await resolve({
      'direct': (
        manifest: 'dependencies:\n  indirect: any\n',
        library: "export 'package:indirect/indirect.dart';\n",
      ),
      'indirect': importsBack,
    });
    await expectBothTests('indirect');
  });

  test('so does a dependency in a cache inside the repository', () async {
    await resolve({
      'direct': importsBack,
    }, at: p.join(await repo.directory.resolveSymbolicLinks(), '.pub-cache'));
    await expectBothTests('direct');
  });

  test('dependencies that do not depend on the target stay selected', () async {
    await resolve({
      'direct': (
        manifest:
            'dependencies:\n  indirect: any\n'
            'dev_dependencies:\n  fixture: any\n',
        library: "export 'package:indirect/indirect.dart';\n",
      ),
      'indirect': (manifest: '', library: 'int indirect = 1;\n'),
    });
    final plan = await repo.plan();
    expect(plan['mode'], 'selected', reason: '${plan['reason']}');
    expect(plan['tests'], ['test/leaf_test.dart']);
  });

  test('an invalid dependency manifest exits 65 without a plan', () async {
    await resolve({'direct': importsBack});
    final manifest = File(p.join(cache, 'direct/pubspec.yaml'));
    Future<void> expectFailure() async {
      final result = await repo.call(['select', '--base', 'baseline']);
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('direct'));
    }

    for (final content in [
      'name: direct\ndependencies: fixture\n',
      "name: direct\ndependencies:\n  'fixture ': any\n",
      'name: direct\ndependencies:\n  fixture: []\n',
      'name: direct\ndependencies:\n  direct: any\n',
      'name: unrelated\n',
    ]) {
      await manifest.writeAsString(content);
      await expectFailure();
    }
    await manifest.delete();
    await expectFailure();
  });

  test('a tracked file behind a dependency manifest is protected', () async {
    await resolve({'direct': (manifest: '', library: 'int direct = 1;\n')});
    await repo.git(['checkout', '-q', '.']);
    await repo.write('metadata/direct.yaml', 'name: direct\n');
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    final manifest = p.join(cache, 'direct/pubspec.yaml');
    await File(manifest).delete();
    await Link(manifest).create(p.join(repo.path, 'metadata/direct.yaml'));
    await repo.write('metadata/direct.yaml', 'name: direct\nversion: 1.0.0\n');
    final result = await repo.call([
      'select',
      '--base',
      'baseline',
      '--ignore',
      'metadata/**',
    ]);
    expect(result.exitCode, 65);
    expect(result.stdout, isEmpty);
    expect(result.stderr, contains('protected input'));
  }, skip: Platform.isWindows ? 'Links need extra privileges.' : false);
}
