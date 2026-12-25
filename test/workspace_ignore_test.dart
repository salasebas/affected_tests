import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';
import 'workspace_fixture.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());
  Future<void> workspace() => createWorkspace(repo);
  Future<ProcessResult> call([List<String> extra = const []]) =>
      repo.call(['select', '--base', 'baseline', '--workspace', ...extra]);
  const packages = workspacePackages;

  test('workspace ignores paths outside every resolved package', () async {
    await workspace();
    await repo.write('packages/c/lib/value.dart', 'int value = 2;');
    await repo.write('apps/api/main.go', 'package main');
    expect(
      (jsonDecode((await call()).stdout as String) as Map)['mode'],
      'full',
    );
    final result = await call(['--ignore', 'apps/api/**']);
    expect(packages(result).map((p) => p['tests']), [
      ['test/leaf_test.dart'],
      ['test/value_test.dart'],
      ['test/value_test.dart'],
    ]);
    final plan = jsonDecode(result.stdout as String) as Map;
    expect(plan['mode'], 'selected');
    expect(plan['changed_files'], [
      'apps/api/main.go',
      'packages/c/lib/value.dart',
    ]);
    expect(plan['ignored_files'], ['apps/api/main.go']);

    await repo.git(['checkout', '--', 'packages/c/lib/value.dart']);
    final ignored = await call(['--ignore', 'apps/api/**']);
    expect(packages(ignored).map((p) => p['tests']), everyElement(isEmpty));
    expect(
      (jsonDecode(ignored.stdout as String) as Map)['reason'],
      contains('Every changed file is ignored'),
    );
  });

  group('subsets with ignored paths', () {
    Future<ProcessResult> ignoring(String pattern) => call([
      '--root',
      'packages/b package',
      '--package',
      'packages/b package',
      '--ignore',
      pattern,
    ]);
    Future<void> expectProtected(String pattern) async {
      final result = await ignoring(pattern);
      expect(result.exitCode, 65, reason: '$pattern ${result.stdout}');
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('protected input'));
    }

    Future<void> expectFull(String pattern) async {
      final result = await ignoring(pattern);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final plan = jsonDecode(result.stdout as String) as Map;
      expect(plan['mode'], 'full', reason: pattern);
      expect(plan['ignored_files'], isEmpty);
    }

    Future<void> commitBaseline() async {
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
    }

    test('protect deleted siblings and repository-root packages', () async {
      await workspace();
      await File(p.join(repo.path, 'packages/c/lib/value.dart')).delete();
      await expectProtected('packages/c/**');
      await repo.git(['reset', '-q', '--hard', 'baseline']);
      await repo.write('lib/leaf.dart', 'int value = 1;');
      await repo.write(
        'packages/b package/lib/value.dart',
        "export 'package:fixture/leaf.dart';",
      );
      await commitBaseline();
      await repo.write('lib/leaf.dart', 'int value = 2;');
      await expectProtected('lib/**');
    });

    test('protect linked files and never ignore a changed link', () async {
      await workspace();
      final source = p.join(repo.path, 'packages/c/lib/value.dart');
      await File(source).delete();
      await repo.write('shared/one.dart', 'int value = 1;');
      await repo.write('shared/two.dart', 'int value = 2;');
      await repo.write('shared/tests.yaml', 'timeout: none');
      final current = Link(p.join(repo.path, 'current'));
      await current.create('shared/one.dart');
      await Link(source).create('../../../current');
      await Link(
        p.join(repo.path, 'packages/b package/dart_test.yaml'),
      ).create('../../shared/tests.yaml');
      await commitBaseline();
      await expectProtected('shared/one.dart');
      await expectProtected('shared/tests.yaml');
      await File(p.join(repo.path, 'shared/tests.yaml')).delete();
      await expectProtected('shared/tests.yaml');
      await repo.git(['checkout', '-q', '--', 'shared/tests.yaml']);
      await current.update('shared/two.dart');
      await expectFull('current');
      await repo.commit();
      await expectFull('current');
      await current.delete();
      await repo.write('current', 'int value = 3;');
      await expectProtected('current');
    }, testOn: '!windows');

    test('protect the manifests of unselected workspace members', () async {
      await workspace();
      await repo.write('packages/b package/lib/value.dart', 'int value = 1;');
      await commitBaseline();
      await expectProtected('packages/c/pubspec.yaml');
      await repo.write('packages/c/README.md', 'changed');
      final result = await ignoring('packages/c/*.md');
      expect((jsonDecode(result.stdout as String) as Map)['mode'], 'selected');
    });

    test('protect the missing manifest of an unselected member', () async {
      await workspace();
      await repo.write('pubspec.yaml', '''
name: fixture
environment:
  sdk: ^3.8.0
workspace:
  - packages/*
''');
      await repo.write('packages/b package/lib/value.dart', 'int value = 1;');
      await repo.git(['mv', 'packages/c/pubspec.yaml', 'member.yaml']);
      await Link(
        p.join(repo.path, 'packages/c/pubspec.yaml'),
      ).create('../../member.yaml');
      await commitBaseline();
      await File(p.join(repo.path, 'member.yaml')).delete();
      await expectProtected('member.yaml');
    }, testOn: '!windows');

    test('never ignore a retargeted package root', () async {
      await workspace();
      await repo.write(
        'packages/b package/lib/value.dart',
        "export 'package:linked/value.dart';",
      );
      for (final version in ['one', 'two']) {
        await repo.write('versions/$version/lib/value.dart', 'int value = 1;');
      }
      final current = Link(p.join(repo.path, 'current'));
      await current.create('versions/one');
      await Link(p.join(repo.path, 'linked')).create('current');
      final configFile = File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      );
      final config = jsonDecode(await configFile.readAsString()) as Map;
      (config['packages'] as List).add({
        'name': 'linked',
        'rootUri': '../linked',
        'packageUri': 'lib/',
        'languageVersion': '3.8',
      });
      await configFile.writeAsString(jsonEncode(config));
      await commitBaseline();
      await current.update('versions/two');
      await expectFull('current');
    }, testOn: '!windows');
  });
}
