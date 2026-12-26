import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  test(
    'exports and helpers select only dependent tests and leave Git untouched',
    () async {
      await repo.write('lib/leaf.dart', 'int value = 2;\n');
      final before = await repo.git(['status', '--porcelain']);
      final plan = await repo.plan();
      expect(plan['mode'], 'selected');
      expect(plan['tests'], ['test/leaf_test.dart']);
      expect(plan['total_tests'], 2);
      expect(plan['changed_files'], ['lib/leaf.dart']);
      expect(plan['base'], await repo.git(['rev-parse', 'baseline']));
      expect(plan['head'], await repo.git(['rev-parse', 'HEAD']));
      expect(await repo.git(['status', '--porcelain']), before);
    },
  );

  test(
    'includes committed, staged, unstaged, untracked tests and ignores ignored files',
    () async {
      await repo.write('lib/leaf.dart', 'int value = 3;\n');
      await repo.commit();
      await repo.write('test/staged_test.dart', 'void main() {}');
      await repo.git(['add', 'test/staged_test.dart']);
      await repo.write('test/other_test.dart', 'void main() { print(1); }');
      await repo.write('test/new test_test.dart', 'void main() {}');
      await repo.write('ignored.dart', 'invalid');
      final plan = await repo.plan();
      expect(plan['tests'], [
        'test/leaf_test.dart',
        'test/new test_test.dart',
        'test/other_test.dart',
        'test/staged_test.dart',
      ]);
      expect(plan['changed_files'], [
        'lib/leaf.dart',
        'test/new test_test.dart',
        'test/other_test.dart',
        'test/staged_test.dart',
      ]);
    },
  );

  test(
    'parts, all conditional branches, deferred imports and cycles retain dependents',
    () async {
      await repo.write(
        'lib/owner.dart',
        "library owner;\npart 'piece.dart';\n",
      );
      await repo.write('lib/piece.dart', 'part of owner;\nint piece = 1;');
      await repo.write('lib/io.dart', "import 'cycle.dart';");
      await repo.write('lib/cycle.dart', "import 'io.dart';");
      await repo.write('lib/web.dart', 'int web = 1;');
      await repo.write(
        'lib/conditional.dart',
        "export 'leaf.dart' if (dart.library.io) 'io.dart' if (dart.library.html) 'web.dart';",
      );
      await repo.write(
        'test/parts_test.dart',
        "import 'package:fixture/owner.dart'; void main() {}",
      );
      await repo.write(
        'test/condition_test.dart',
        "import 'package:fixture/conditional.dart' deferred as c; void main() {}",
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write(
        'lib/owner.dart',
        "library owner;\npart 'piece.dart';\nint extra = 2;",
      );
      await repo.write('lib/web.dart', 'int web = 2;');
      expect((await repo.plan())['tests'], [
        'test/condition_test.dart',
        'test/parts_test.dart',
      ]);
      for (final path in ['lib/io.dart', 'lib/cycle.dart', 'lib/piece.dart']) {
        await repo.git(['reset', '--hard', 'baseline']);
        final file = File(p.join(repo.path, path));
        await file.writeAsString('${await file.readAsString()}\n');
        expect((await repo.plan())['tests'], [
          path == 'lib/piece.dart'
              ? 'test/parts_test.dart'
              : 'test/condition_test.dart',
        ]);
      }
    },
  );

  test('uses the merge base rather than the requested branch tip', () async {
    final branch = await repo.git(['branch', '--show-current']);
    await repo.git(['checkout', '-qb', 'target']);
    await repo.write('lib/leaf.dart', 'int value = 5;');
    await repo.commit();
    await repo.git(['checkout', '-q', branch]);
    final result = await repo.call(['select', '--base', 'target']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final plan = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    expect(plan['base'], await repo.git(['rev-parse', 'baseline']));
    expect(plan['changed_files'], isEmpty);
  });

  test(
    'deletions and renames preserve both paths and require a full plan',
    () async {
      await repo.git(['mv', 'lib/leaf.dart', 'lib/renamed.dart']);
      var plan = await repo.plan();
      expect(plan['mode'], 'full');
      expect(plan['reason'], contains('rename'));
      expect(plan['changed_files'], ['lib/leaf.dart', 'lib/renamed.dart']);
      await repo.git(['reset', '--hard', 'baseline']);
      await File(p.join(repo.path, 'lib/leaf.dart')).delete();
      plan = await repo.plan();
      expect(plan['mode'], 'full');
      expect(plan['reason'], contains('delet'));
    },
  );

  test(
    'global inputs, unsupported roots, and unmapped source explain full plans',
    () async {
      for (final name in [
        'pubspec.lock',
        'assets/icon.png',
        'test/goldens/image.png',
        'lib/unmapped.dart',
      ]) {
        await repo.write(
          name,
          name == 'pubspec.lock'
              ? 'packages: {}'
              : name.endsWith('.dart')
              ? 'int unused = 1;'
              : 'input',
        );
        final plan = await repo.plan();
        expect(plan['mode'], 'full', reason: name);
        expect(plan['reason'], isNotEmpty);
        await File(p.join(repo.path, name)).delete();
      }
    },
  );

  test(
    'unresolved directives and local dependencies cannot silently select nothing',
    () async {
      for (final uri in [
        'missing.dart',
        'package:',
        'package:unknown/file.dart',
        'package:fixture/missing.dart',
      ]) {
        await repo.write('lib/leaf.dart', "import '$uri';");
        expect((await repo.plan())['reason'], contains('Unresolved'));
      }
      await repo.write('lib/leaf.dart', 'int value = 1;\n');
      await repo.write(
        'pubspec.lock',
        'packages:\n  neighbor:\n    source: path\n',
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      expect((await repo.plan())['reason'], contains('local dependency'));
      await repo.git(['rm', 'pubspec.lock']);
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      final configFile = File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      );
      final originalConfig = await configFile.readAsString();
      final config = jsonDecode(originalConfig) as Map<String, dynamic>;
      final neighbor = await Directory(p.join(repo.path, 'neighbor')).create();
      (config['packages'] as List).add({
        'name': 'neighbor',
        'rootUri': Directory(
          await neighbor.resolveSymbolicLinks(),
        ).uri.toString(),
        'packageUri': 'lib/',
        'languageVersion': '3.8',
      });
      await configFile.writeAsString(jsonEncode(config));
      expect((await repo.plan())['reason'], contains('local dependency'));
      await configFile.writeAsString(originalConfig);
      await neighbor.delete();
      if (!Platform.isWindows) {
        final link = Link(p.join(repo.path, 'lib/linked.dart'));
        await link.create('leaf.dart');
        await repo.commit();
        await repo.git(['tag', '-f', 'baseline']);
        expect((await repo.plan())['reason'], contains('symbolic link'));
        await repo.git(['rm', 'lib/linked.dart']);
        await repo.commit();
        await repo.git(['tag', '-f', 'baseline']);
      }
      await repo.write(
        'pubspec.yaml',
        'name: fixture\ndependencies:\n  neighbor:\n    path: ../neighbor\n',
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      final plan = await repo.plan();
      expect(plan['mode'], 'full');
      expect(plan['reason'], contains('local dependenc'));
    },
  );

  test(
    'invalid history, malformed source and missing package config exit 65 without JSON',
    () async {
      var result = await repo.call(['select', '--base', 'missing-ref']);
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
      await repo.write('lib/leaf.dart', '/// {@nodoc}\nint value = ;');
      result = await repo.call([
        'run',
        '--base',
        'baseline',
        '--allow-full',
        '--',
        Platform.resolvedExecutable,
        '--version',
      ]);
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
      await File(p.join(repo.path, 'lib/leaf.dart')).writeAsBytes([0xff]);
      expect((await repo.call(['select', '--base', 'baseline'])).exitCode, 65);
      await repo.write('lib/leaf.dart', 'int value = 1;');
      final configFile = File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      );
      final config =
          jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
      for (final package
          in (config['packages'] as List).cast<Map<String, dynamic>>()) {
        if (package['name'] == 'fixture') {
          package['rootUri'] = 'https://example.invalid/fixture/';
        }
      }
      await configFile.writeAsString(jsonEncode(config));
      expect((await repo.call(['select', '--base', 'baseline'])).exitCode, 65);
      await configFile.delete();
      expect((await repo.call(['select', '--base', 'baseline'])).exitCode, 65);
    },
  );

  test('packages large enough to parse in parallel keep their plans', () async {
    final padding = '// ${'x' * 60 * 1024}\n';
    for (var i = 0; i < 12; i++) {
      await repo.write('lib/large$i.dart', '${padding}int value$i = 1;\n');
      await repo.write(
        'test/large${i}_test.dart',
        "${padding}import 'package:fixture/large$i.dart';\nvoid main() {}\n",
      );
    }
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await repo.write('lib/large7.dart', 'int value7 = 2;\n');
    final plan = await repo.plan();
    expect(plan['mode'], 'selected');
    expect(plan['tests'], ['test/large7_test.dart']);

    await repo.write('lib/large7.dart', 'int value7 = ;\n');
    final result = await repo.call(['select', '--base', 'baseline']);
    expect(result.exitCode, 65);
    expect(result.stdout, isEmpty);
    expect(result.stderr, contains('Cannot parse lib/large7.dart'));
  });

  test('a Git failure wins over an invalid package or source', () async {
    final tree = await repo.git(['rev-parse', 'HEAD^{tree}']);
    final orphan = await repo.git(['commit-tree', tree, '-m', 'orphan']);
    Future<void> expectGitFailures() async {
      for (final options in <List<String>>[
        [],
        ['--workspace'],
      ]) {
        for (final (base, command) in [
          ('missing-ref', 'rev-parse'),
          (orphan, 'merge-base'),
        ]) {
          final result = await repo.call([
            'select',
            '--base',
            base,
            ...options,
          ]);
          expect(result.exitCode, 65);
          expect(result.stdout, isEmpty);
          expect(result.stderr, startsWith('affected_tests: FormatException'));
          expect(result.stderr, contains('Git $command:'));
        }
      }
    }

    await repo.write('lib/leaf.dart', 'int value = ;');
    await expectGitFailures();
    await File(p.join(repo.path, '.dart_tool/package_config.json')).delete();
    await expectGitFailures();
  });

  test(
    'implicitly loaded Flutter configuration and Dart fixtures require full plans',
    () async {
      final initial = await repo.git(['rev-parse', 'baseline']);
      for (final path in [
        'test/flutter_test_config.dart',
        'test/fixtures/input.dart',
      ]) {
        await repo.write(path, 'int input = 1;');
        await repo.write(
          'test/leaf_test.dart',
          "import '${path.substring(5)}'; void main() {}",
        );
        await repo.commit();
        await repo.git(['tag', '-f', 'baseline']);
        await repo.write(path, 'int input = 2;');
        expect((await repo.plan())['mode'], 'full', reason: path);
      }
      for (final config in [
        'test/flutter_test_config.dart',
        'flutter_test_config.dart',
      ]) {
        await repo.git(['reset', '--hard', initial]);
        await repo.write(config, "import 'package:fixture/setup.dart';");
        await repo.write('lib/setup.dart', 'int setup = 1;');
        await repo.write(
          'test/leaf_test.dart',
          "import 'package:fixture/setup.dart'; void main() {}",
        );
        await repo.write(
          'test/nested/flutter_test_config.dart',
          'void nestedSetup() {}',
        );
        await repo.write('test/nested/isolated_test.dart', 'void main() {}');
        await repo.write('test/child/pubspec.yaml', 'name: child');
        await repo.write('test/child/isolated_test.dart', 'void main() {}');
        await repo.commit();
        await repo.git(['tag', '-f', 'baseline']);
        await repo.write('lib/setup.dart', 'int setup = 2;');
        expect((await repo.plan())['tests'], [
          'test/leaf_test.dart',
          'test/other_test.dart',
        ], reason: config);
      }
    },
  );

  test('documentation warnings preserve source dependency selection', () async {
    await repo.write('lib/leaf.dart', '/// {@nodoc}\nint value = 2;');
    final plan = await repo.plan();
    expect(plan['mode'], 'selected');
    expect(plan['tests'], ['test/leaf_test.dart']);
    expect(plan['changed_files'], ['lib/leaf.dart']);
  });

  test('source parsing respects the owning package language version', () async {
    await repo.write('lib/leaf.dart', 'void consume(final int value) {}');
    expect((await repo.plan())['tests'], ['test/leaf_test.dart']);
    final configFile = File(
      p.join(repo.path, '.dart_tool/package_config.json'),
    );
    final config =
        jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
    for (final package
        in (config['packages'] as List).cast<Map<String, dynamic>>()) {
      if (package['name'] == 'fixture') package['languageVersion'] = '2.12';
    }
    await configFile.writeAsString(jsonEncode(config));
    await repo.write(
      'pubspec.yaml',
      'name: fixture\nenvironment:\n  sdk: ">=2.12.0 <4.0.0"\n',
    );
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await repo.write('lib/leaf.dart', '(int, int) value = (1, 2);');
    final result = await repo.call(['select', '--base', 'baseline']);
    expect(result.exitCode, 65);
    expect(result.stdout, isEmpty);
    expect(result.stderr, contains('Cannot parse lib/leaf.dart'));
  });

  test(
    'current Dart primary constructors remain selectable',
    () async {
      final configFile = File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      );
      final config =
          jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
      for (final package
          in (config['packages'] as List).cast<Map<String, dynamic>>()) {
        if (package['name'] == 'fixture') {
          package['languageVersion'] = Platform.version
              .split('.')
              .take(2)
              .join('.');
        }
      }
      await configFile.writeAsString(jsonEncode(config));
      await repo.write(
        'lib/leaf.dart',
        'class Point(final int x, final int y);',
      );
      final plan = await repo.plan();
      expect(plan['mode'], 'selected');
      expect(plan['tests'], ['test/leaf_test.dart']);
    },
    skip: int.parse(Platform.version.split('.')[1]) < 13
        ? 'Primary constructors require Dart 3.13.'
        : false,
  );

  test(
    'run skips empty plans, gates full plans and preserves literal arguments and exit status',
    () async {
      final recorder = File(p.join(repo.path, '.dart_tool', 'record.dart'));
      await recorder.writeAsString(
        "import 'dart:io'; import 'dart:convert'; void main(List<String> args) { File('record.json').writeAsStringSync(jsonEncode(args)); exit(23); }",
      );
      final command = [
        '--',
        Platform.resolvedExecutable,
        recorder.path,
        'one argument',
        r'$(echo unsafe)',
      ];
      var result = await repo.call(['run', '--base', 'baseline', ...command]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(File(p.join(repo.path, 'record.json')).existsSync(), isFalse);
      await repo.write('test/a space_test.dart', 'void main() {}');
      result = await repo.call(['run', '--base', 'baseline', ...command]);
      expect(result.exitCode, 23, reason: '${result.stderr}');
      expect(
        jsonDecode(await File(p.join(repo.path, 'record.json')).readAsString()),
        ['one argument', r'$(echo unsafe)', 'test/a space_test.dart'],
      );
      await File(p.join(repo.path, 'record.json')).delete();
      await repo.write('assets/data', 'changed');
      result = await repo.call(['run', '--base', 'baseline', ...command]);
      expect(result.exitCode, 65);
      expect(File(p.join(repo.path, 'record.json')).existsSync(), isFalse);
      result = await repo.call([
        'run',
        '--base',
        'baseline',
        '--allow-full',
        ...command,
      ]);
      expect(result.exitCode, 23);
      expect(
        jsonDecode(await File(p.join(repo.path, 'record.json')).readAsString()),
        ['one argument', r'$(echo unsafe)'],
      );
    },
  );

  test('usage errors exit 64', () async {
    for (final args in [
      <String>[],
      ['select'],
      ['select', '--base', 'baseline', '--head', 'HEAD'],
      ['run', '--base', 'baseline'],
      ['select', '--base', 'baseline', '--', 'dart'],
      ['run', '--base', 'baseline', '--explain', '--', 'dart'],
      ['run', '--base', 'baseline', '--shards', '2', '--', 'dart', 'test'],
      [
        'run',
        '--base',
        'baseline',
        '--timings',
        'x',
        '--concurrency',
        '0',
        '--',
        'dart',
        'test',
      ],
      ['select', '--base', 'baseline', '--timings', 'x'],
      for (final option in [
        '--concurrency=8',
        '-j8',
        '--total-shards=2',
        '--shard-index=0',
        '--file-reporter=json:x',
        'test/other_test.dart',
        'json',
      ])
        [
          'run',
          '--base',
          'baseline',
          '--timings',
          'x',
          '--',
          'dart',
          'test',
          option,
        ],
    ]) {
      expect((await repo.call(args)).exitCode, 64, reason: '$args');
    }
  });

  test('ambiguous and unrelated merge bases exit 65', () async {
    final tree = await repo.git(['rev-parse', 'HEAD^{tree}']);
    final a = await repo.git([
      'commit-tree',
      tree,
      '-p',
      'baseline',
      '-m',
      'a',
    ]);
    final b = await repo.git([
      'commit-tree',
      tree,
      '-p',
      'baseline',
      '-m',
      'b',
    ]);
    final left = await repo.git([
      'commit-tree',
      tree,
      '-p',
      a,
      '-p',
      b,
      '-m',
      'left',
    ]);
    final right = await repo.git([
      'commit-tree',
      tree,
      '-p',
      b,
      '-p',
      a,
      '-m',
      'right',
    ]);
    await repo.git(['reset', '--hard', left]);
    expect((await repo.call(['select', '--base', right])).exitCode, 65);
    final orphan = await repo.git(['commit-tree', tree, '-m', 'orphan']);
    expect((await repo.call(['select', '--base', orphan])).exitCode, 65);
  });

  test('nested package paths and execution use --root', () async {
    final root = p.join(repo.path, 'packages', 'fixture');
    await Directory(root).create(recursive: true);
    for (final name in ['lib', 'test', 'pubspec.yaml', '.dart_tool']) {
      final old = p.join(repo.path, name);
      if (await Directory(old).exists()) {
        await Directory(old).rename(p.join(root, name));
      } else {
        await File(old).rename(p.join(root, name));
      }
    }
    await repo.write('.gitignore', '.dart_tool/\n');
    final configFile = File(p.join(root, '.dart_tool/package_config.json'));
    final config =
        jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
    for (final package
        in (config['packages'] as List).cast<Map<String, dynamic>>()) {
      if (package['name'] == 'fixture') {
        package['rootUri'] = Directory(root).uri.toString();
      }
    }
    await configFile.writeAsString(jsonEncode(config));
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await repo.write('packages/fixture/lib/leaf.dart', 'int value = 2;');
    final result = await repo.call([
      'select',
      '--base',
      'baseline',
      '--root',
      root,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final plan = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    expect(plan['mode'], 'selected');
    expect(plan['tests'], ['test/leaf_test.dart']);
    expect(plan['changed_files'], ['packages/fixture/lib/leaf.dart']);
    expect((await repo.plan(['--root', root, '--explain']))['explanations'], {
      'test/leaf_test.dart': [
        'packages/fixture/test/leaf_test.dart',
        'packages/fixture/test/helper.dart',
        'packages/fixture/lib/barrel.dart',
        'packages/fixture/lib/leaf.dart',
      ],
    });
    final recorder = File(p.join(root, '.dart_tool', 'cwd.dart'));
    await recorder.writeAsString(
      "import 'dart:io'; void main() { print(Directory.current.path); }",
    );
    final run = await repo.call([
      'run',
      '--base',
      'baseline',
      '--root',
      root,
      '--',
      Platform.resolvedExecutable,
      recorder.path,
    ]);
    expect(run.exitCode, 0, reason: '${run.stderr}');
    expect(
      await FileSystemEntity.identical((run.stdout as String).trim(), root),
      isTrue,
    );
    await repo.write('outside.txt', 'input');
    final outside = await repo.call([
      'select',
      '--base',
      'baseline',
      '--root',
      root,
    ]);
    expect((jsonDecode(outside.stdout as String) as Map)['mode'], 'full');
  });

  test(
    'workspace package configuration in the parent requires a full plan',
    () async {
      await repo.write(
        'pubspec.yaml',
        'name: fixture\nresolution: workspace\n',
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      final workspace = await Directory.systemTemp.createTemp('dart_workspace');
      addTearDown(() => workspace.delete(recursive: true));
      await Directory(p.join(workspace.path, '.dart_tool')).create();
      await File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      ).rename(p.join(workspace.path, '.dart_tool/package_config.json'));
      final configFile = File(
        p.join(workspace.path, '.dart_tool/package_config.json'),
      );
      final config =
          jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
      final packageRoot = p.join(workspace.path, 'fixture');
      for (final package
          in (config['packages'] as List).cast<Map<String, dynamic>>()) {
        if (package['name'] == 'fixture') {
          package['rootUri'] = Directory(packageRoot).uri.toString();
        }
      }
      await configFile.writeAsString(jsonEncode(config));
      await repo.directory.rename(packageRoot);
      repo = Repo(Directory(packageRoot));
      final plan = await repo.plan();
      expect(plan['mode'], 'full');
      expect(plan['reason'], contains('workspace'));
    },
  );
}
