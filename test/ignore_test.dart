import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  Future<ProcessResult> select(List<String> patterns) => repo.call([
    'select',
    '--base',
    'baseline',
    for (final pattern in patterns) ...['--ignore', pattern],
  ]);
  Future<Map<String, dynamic>> plan(List<String> patterns) async {
    final result = await select(patterns);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  }

  test('ignored documents leave the Dart selection in place', () async {
    await repo.write('lib/leaf.dart', 'int value = 2;');
    await repo.write('README.md', 'changed');
    await repo.write('docs/guide.md', 'changed');
    await repo.write('apps/api/main.go', 'package main');
    final full = await repo.plan();
    expect(full['mode'], 'full');
    expect(full['ignored_files'], isEmpty);
    expect((await plan(['**.md']))['mode'], 'full');
    for (final pattern in ['{README,docs/*}.md', '**/*.md']) {
      expect((await plan([pattern]))['ignored_files'], [
        'README.md',
        'docs/guide.md',
      ], reason: pattern);
    }

    final selected = await plan(['**.md', 'apps/{api,web}/**']);
    expect(selected['mode'], 'selected');
    expect(selected['tests'], ['test/leaf_test.dart']);
    expect(selected['changed_files'], [
      'README.md',
      'apps/api/main.go',
      'docs/guide.md',
      'lib/leaf.dart',
    ]);
    expect(selected['ignored_files'], [
      'README.md',
      'apps/api/main.go',
      'docs/guide.md',
    ]);
  });

  test('--full-on wins when a path matches both options', () async {
    await repo.write('docs/guide.md', 'changed');
    final result = await repo.call([
      'select',
      '--base',
      'baseline',
      '--ignore',
      '**.md',
      '--full-on',
      'docs/**',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final full = jsonDecode(result.stdout as String) as Map;
    expect(full['mode'], 'full');
    expect(full['reason'], "docs/guide.md matches --full-on 'docs/**'.");
    expect(full['ignored_files'], ['docs/guide.md']);
  });

  test('a run with only ignored changes launches nothing', () async {
    await repo.write('README.md', 'changed');
    final result = await repo.call([
      'run',
      '--base',
      'baseline',
      '--ignore',
      '**.md',
      '--',
      Platform.resolvedExecutable,
      '--version',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, isEmpty);
    final selected = jsonDecode(result.stderr as String) as Map;
    expect(selected['mode'], 'selected');
    expect(selected['tests'], isEmpty);
    expect(selected['reason'], contains('Every changed file is ignored'));
  });

  test(
    'deletions and renames are ignored only when every side matches',
    () async {
      await repo.write('docs/old.md', 'a document long enough to be a rename');
      await repo.write('docs/gone.md', 'removed');
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.git(['rm', '-q', 'docs/gone.md']);
      expect((await plan([]))['reason'], contains('deletion'));
      expect((await plan(['docs/**']))['mode'], 'selected');

      await repo.git(['reset', '-q', '--hard', 'baseline']);
      await repo.git(['mv', 'docs/old.md', 'docs/new.md']);
      for (final pattern in ['docs/old.md', 'docs/new.md']) {
        final oneSide = await plan([pattern]);
        expect(oneSide['mode'], 'full', reason: pattern);
        expect(oneSide['reason'], contains('rename'));
        expect(oneSide['ignored_files'], [pattern]);
      }
      final both = await plan(['docs/**']);
      expect(both['mode'], 'selected');
      expect(both['ignored_files'], ['docs/new.md', 'docs/old.md']);
    },
  );

  test('patterns match repository paths, not the checkout location', () async {
    await repo.write('README.md', 'changed');
    final checkout = p.basename(repo.path);
    expect((await plan(['**/$checkout/**']))['mode'], 'full');
  });

  test('patterns that match protected inputs exit 65 without a plan', () async {
    await repo.write('pubspec.lock', 'packages: {}');
    await repo.write('dart_test.yaml', 'timeout: none');
    await repo.write('tool/setup.dart', 'void main() {}');
    await repo.write('nested/Pubspec.yaml', 'name: nested');
    await repo.write('test/flutter_test_config.dart', 'void setup() {}');
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    Future<void> expectProtected(String pattern) async {
      final result = await select([pattern]);
      expect(result.exitCode, 65, reason: pattern);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('matches a protected input'));
    }

    for (final pattern in [
      'lib/**',
      'tool/*',
      'pubspec.yaml',
      'nested/Pubspec.yaml',
      '*.lock',
      'dart_test.yaml',
      'test/flutter_test_config.dart',
    ]) {
      await expectProtected(pattern);
    }
    await repo.git(['rm', '-q', 'lib/barrel.dart']);
    await expectProtected('lib/barrel.dart');
  });

  test('directories linked into the package stay protected', () async {
    await Directory(p.join(repo.path, 'app')).create();
    for (final name in ['lib', 'pubspec.yaml', '.dart_tool']) {
      await repo.git(['mv', '-k', name, 'app/$name']);
    }
    await Directory(
      p.join(repo.path, '.dart_tool'),
    ).rename(p.join(repo.path, 'app/.dart_tool'));
    final configFile = File(
      p.join(repo.path, 'app/.dart_tool/package_config.json'),
    );
    final config = jsonDecode(await configFile.readAsString()) as Map;
    ((config['packages'] as List).last as Map)['rootUri'] = '../';
    await configFile.writeAsString(jsonEncode(config));
    await repo.git(['mv', 'test', 'shared']);
    await repo.git([
      'rm',
      '-qf',
      'shared/leaf_test.dart',
      'shared/helper.dart',
    ]);
    await repo.write('shared/flutter_test_config.dart', 'void setup() {}');
    await Link(p.join(repo.path, 'app/test')).create('../shared');
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    Future<void> expectProtected([String pattern = 'shared/**']) async {
      final result = await repo.call([
        'select',
        '--base',
        'baseline',
        '--root',
        'app',
        '--ignore',
        pattern,
      ]);
      expect(result.exitCode, 65, reason: '${result.stdout}');
      expect(result.stderr, contains('protected input'));
    }

    await repo.write('shared/other_test.dart', 'void main() { print(1); }');
    await expectProtected();
    await repo.git(['reset', '-q', '--hard', 'baseline']);
    for (final file in ['flutter_test_config.dart', 'other_test.dart']) {
      await File(p.join(repo.path, 'shared', file)).delete();
    }
    await expectProtected();

    await repo.git(['reset', '-q', '--hard', 'baseline']);
    await repo.git(['rm', '-q', '--cached', 'app/test']);
    await repo.write('.gitignore', '.dart_tool/\napp/test\n');
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await File(p.join(repo.path, 'shared/flutter_test_config.dart')).delete();
    await expectProtected('shared/flutter_test_config.dart');

    await repo.git(['reset', '-q', '--hard', 'baseline']);
    await repo.write('.gitignore', '.dart_tool/\napp/*\n');
    await repo.write('setup/config.dart', 'void setup() {}');
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await Link(
      p.join(repo.path, 'app/flutter_test_config.dart'),
    ).create('../setup/config.dart');
    await File(p.join(repo.path, 'setup/config.dart')).delete();
    await expectProtected('setup/**');
  }, testOn: '!windows');

  test('an ancestor package configuration stays protected', () async {
    await Directory(p.join(repo.path, 'app')).create();
    for (final name in ['lib', 'test', 'pubspec.yaml']) {
      await repo.git(['mv', name, 'app/$name']);
    }
    final configFile = File(
      p.join(repo.path, '.dart_tool/package_config.json'),
    );
    final config = jsonDecode(await configFile.readAsString()) as Map;
    ((config['packages'] as List).last as Map)['rootUri'] = '../app/';
    await configFile.writeAsString(jsonEncode(config));
    await repo.git(['add', '-f', '.dart_tool/package_config.json']);
    await repo.commit();
    final result = await repo.call([
      'select',
      '--base',
      'HEAD',
      '--root',
      'app',
      '--ignore',
      '.dart_tool/**',
    ]);
    expect(result.exitCode, 65, reason: '${result.stdout}');
    expect(result.stderr, contains('protected input'));
  });

  test('links resolve parent segments in filesystem order', () async {
    await repo.write('shared/subdir/keep', '');
    await repo.write('shared/tests.yaml', 'timeout: none');
    await Link(p.join(repo.path, 'alias')).create('shared/subdir');
    await Link(
      p.join(repo.path, 'dart_test.yaml'),
    ).create('alias/../tests.yaml');
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    for (final delete in [false, true]) {
      if (delete) {
        await File(p.join(repo.path, 'shared/tests.yaml')).delete();
      } else {
        await repo.write('shared/tests.yaml', 'timeout: 1s');
      }
      final result = await select(['shared/tests.yaml']);
      expect(result.exitCode, 65, reason: 'delete: $delete ${result.stdout}');
      expect(result.stderr, contains('protected input'));
    }

    await repo.git(['reset', '-q', '--hard', 'baseline']);
    await repo.write('gone/keep', '');
    await repo.write('tests.yaml', 'timeout: none');
    await Link(
      p.join(repo.path, 'dart_test.yaml'),
    ).update('gone/./../tests.yaml');
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await Directory(p.join(repo.path, 'gone')).delete(recursive: true);
    await File(p.join(repo.path, 'tests.yaml')).delete();
    final result = await select(['gone/**', 'tests.yaml']);
    expect(result.exitCode, 65, reason: '${result.stdout}');
    expect(result.stderr, contains('protected input: tests.yaml'));
  }, testOn: '!windows');

  test('a configuration found above the checkout stays protected', () async {
    final outer = await Directory.systemTemp.createTemp(
      'affected tests outer ',
    );
    addTearDown(() => outer.delete(recursive: true));
    final checkout = p.join(outer.path, 'checkout');
    final configFile = File(
      p.join(repo.path, '.dart_tool/package_config.json'),
    );
    final config = jsonDecode(await configFile.readAsString()) as Map;
    ((config['packages'] as List).last as Map)['rootUri'] = Directory(
      checkout,
    ).uri.toString();
    await repo.write('config/resolution.json', jsonEncode(config));
    await repo.commit();
    await repo.git(['clone', '-q', '.', checkout]);
    await Directory(p.join(outer.path, '.dart_tool')).create();
    await Link(
      p.join(outer.path, '.dart_tool/package_config.json'),
    ).create('../checkout/config/resolution.json');
    final result = await Repo(
      Directory(checkout),
    ).call(['select', '--base', 'HEAD', '--ignore', 'config/**']);
    expect(result.exitCode, 65, reason: '${result.stdout}');
    expect(result.stderr, contains('protected input'));
  }, testOn: '!windows');

  test('an unmerged document still requires a full plan', () async {
    await repo.write('README.md', 'base');
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    final branch = await repo.git(['branch', '--show-current']);
    await repo.git(['checkout', '-qb', 'other']);
    await repo.write('README.md', 'theirs');
    await repo.commit();
    await repo.git(['checkout', '-q', branch]);
    await repo.write('README.md', 'ours');
    await repo.commit();
    final merge = await Process.run('git', [
      'merge',
      'other',
    ], workingDirectory: repo.path);
    expect(merge.exitCode, 1);
    final conflicted = await plan(['**.md']);
    expect(conflicted['mode'], 'full');
    expect(conflicted['reason'], contains('unmerged path'));
  });

  test('a workspace manifest above the checkout stays protected', () async {
    final outer = await Directory.systemTemp.createTemp(
      'affected tests outer ',
    );
    addTearDown(() => outer.delete(recursive: true));
    final checkout = p.join(outer.path, 'checkout');
    final config =
        jsonDecode(
              await File(
                p.join(repo.path, '.dart_tool/package_config.json'),
              ).readAsString(),
            )
            as Map;
    ((config['packages'] as List).last as Map)['rootUri'] = '../checkout/';
    (config['packages'] as List).add({
      'name': 'outer',
      'rootUri': '../',
      'packageUri': 'lib/',
      'languageVersion': '3.8',
    });
    await repo.write(
      'pubspec.yaml',
      'name: fixture\nenvironment:\n  sdk: ^3.8.0\nresolution: workspace\n',
    );
    await repo.write(
      'metadata/root.yaml',
      'name: outer\nenvironment:\n  sdk: ^3.8.0\nworkspace:\n  - checkout\n',
    );
    await repo.commit();
    await repo.git(['clone', '-q', '.', checkout]);
    await Repo(
      outer,
    ).write('.dart_tool/package_config.json', jsonEncode(config));
    await Link(
      p.join(outer.path, 'pubspec.yaml'),
    ).create('checkout/metadata/root.yaml');
    final result = await Repo(Directory(checkout)).call([
      'select',
      '--base',
      'HEAD',
      '--workspace',
      '--ignore',
      'metadata/**',
    ]);
    expect(result.exitCode, 65, reason: '${result.stdout}');
    expect(result.stderr, contains('protected input'));
  }, testOn: '!windows');

  test('a file replaced by a submodule still requires a full plan', () async {
    await repo.write('vendor/readme', 'text');
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    final head = await repo.git(['rev-parse', 'HEAD']);
    await repo.git([
      'update-index',
      '--cacheinfo',
      '160000,$head,vendor/readme',
    ]);
    final replaced = await plan(['vendor/**']);
    expect(replaced['mode'], 'full');
    expect(replaced['reason'], contains('type change'));
  });

  test('links to an unavailable drive still protect sources', () async {
    final drive = [
      'Z',
      'Y',
      'X',
      'W',
    ].firstWhere((letter) => !Directory('$letter:\\').existsSync());
    await repo.git(['config', 'core.symlinks', 'true']);
    final link = Link(p.join(repo.path, 'tools/unavailable'));
    await link.create('$drive:\\missing', recursive: true);
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    expect(
      await repo.git(['ls-files', '--stage', 'tools/unavailable']),
      startsWith('120000 '),
    );
    final result = await select(['lib/leaf.dart']);
    expect(result.exitCode, 65, reason: '${result.stdout}');
    expect(result.stderr, contains('protected input: lib/leaf.dart'));
  }, testOn: 'windows');
}
