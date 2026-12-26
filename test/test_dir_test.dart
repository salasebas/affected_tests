import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  Future<void> baseline() async {
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
  }

  Future<void> integrationTests() async {
    await repo.write('lib/other.dart', 'int other = 1;');
    await repo.write('lib/feature.dart', 'int feature = 1;');
    await repo.write(
      'integration_test/feature_test.dart',
      "import 'package:fixture/feature.dart'; void main() {}",
    );
    await repo.write(
      'integration_test/helper_test.dart',
      "import '../test/helper.dart'; void main() {}",
    );
    await repo.write(
      'test/other_test.dart',
      "import 'package:fixture/other.dart'; void main() {}",
    );
    await baseline();
  }

  Future<Map<String, dynamic>> integrationPlan([
    List<String> extra = const [],
  ]) => repo.plan(['--test-dir', 'integration_test', ...extra]);

  Future<String> recorder() async {
    final file = File(p.join(repo.path, '.dart_tool', 'print.dart'));
    await file.writeAsString('void main(List<String> args) => print(args);');
    return file.path;
  }

  test('a renamed test directory gets the same plans as test/', () async {
    await repo.git(['mv', 'test', 'tests']);
    await baseline();
    await repo.write('lib/leaf.dart', 'int value = 2;');
    final plan = await repo.plan(['--test-dir', 'tests']);
    expect(plan['mode'], 'selected');
    expect(plan['tests'], ['tests/leaf_test.dart']);
    expect(plan['total_tests'], 2);
    await repo.git(['reset', '--hard', 'baseline']);
    await repo.write('tests/other_test.dart', 'void main() { print(1); }');
    expect((await repo.plan(['--test-dir', 'tests']))['tests'], [
      'tests/other_test.dart',
    ]);
    expect((await repo.plan())['mode'], 'full');
  });

  test('integration tests are selected through imports and helpers', () async {
    await integrationTests();
    for (final entry in {
      'lib/feature.dart': 'integration_test/feature_test.dart',
      'integration_test/feature_test.dart':
          'integration_test/feature_test.dart',
      'test/helper.dart': 'integration_test/helper_test.dart',
      'lib/leaf.dart': 'integration_test/helper_test.dart',
    }.entries) {
      final file = File(p.join(repo.path, entry.key));
      await file.writeAsString('${await file.readAsString()}\n');
      final plan = await integrationPlan();
      expect(plan['mode'], 'selected', reason: '${plan['reason']}');
      expect(plan['tests'], [entry.value], reason: entry.key);
      expect(plan['total_tests'], 2);
      await repo.git(['reset', '--hard', 'baseline']);
    }
  });

  test('a change only the other directory reaches selects nothing', () async {
    await integrationTests();
    for (final (directory, paths) in [
      ('integration_test', ['lib/other.dart', 'test/other_test.dart']),
      ('test', ['lib/feature.dart', 'integration_test/feature_test.dart']),
    ]) {
      for (final path in paths) {
        final file = File(p.join(repo.path, path));
        await file.writeAsString('${await file.readAsString()}\n');
        final plan = await repo.plan(['--test-dir', directory]);
        expect(plan['mode'], 'selected', reason: '${plan['reason']}');
        expect(plan['tests'], isEmpty, reason: path);
        expect(plan['reason'], contains('Only tests outside $directory/'));
        await repo.git(['reset', '--hard', 'baseline']);
      }
    }
  });

  test('inputs that no test reaches still require a full plan', () async {
    await integrationTests();
    for (final path in [
      'lib/unmapped.dart',
      'integration_test/unmapped.dart',
      'integration_test/flutter_test_config.dart',
      'integration_test/fixtures/data.dart',
      'integration_test/data.json',
      'test_driver/driver.dart',
      'pubspec.lock',
    ]) {
      await repo.write(path, path == 'pubspec.lock' ? 'packages: {}' : '');
      for (final directory in ['test', 'integration_test']) {
        final plan = await repo.plan(['--test-dir', directory]);
        expect(plan['mode'], 'full', reason: '$directory: $path');
        expect(
          plan['tests'],
          everyElement(startsWith('$directory/')),
          reason: path,
        );
        expect(plan['tests'], hasLength(2));
      }
      await File(p.join(repo.path, path)).delete();
    }
  });

  test('Flutter test configuration retains integration tests', () async {
    await integrationTests();
    await repo.write(
      'integration_test/flutter_test_config.dart',
      "import 'package:fixture/other.dart';",
    );
    await baseline();
    await repo.write('lib/other.dart', 'int other = 2;');
    expect((await integrationPlan())['tests'], [
      'integration_test/feature_test.dart',
      'integration_test/helper_test.dart',
    ]);
  });

  test('unresolved imports matter only to the tests that reach them', () async {
    await integrationTests();
    await repo.write(
      'integration_test/broken_test.dart',
      "import 'missing.dart'; void main() {}",
    );
    await baseline();
    await repo.write('lib/other.dart', 'int other = 2;');
    final standard = await repo.plan();
    expect(standard['mode'], 'selected');
    expect(standard['tests'], ['test/other_test.dart']);
    expect((await integrationPlan())['reason'], contains('Unresolved import'));
    await repo.write(
      'test/helper.dart',
      "import '../integration_test/broken_test.dart';",
    );
    expect((await repo.plan())['reason'], contains('Unresolved import'));
  });

  test(
    'a run passes selected files, or the directory for a full plan',
    () async {
      await integrationTests();
      final print = await recorder();
      Future<ProcessResult> run(String directory, [String? allow]) =>
          repo.call([
            'run',
            '--base',
            'baseline',
            '--test-dir',
            directory,
            ?allow,
            '--',
            Platform.resolvedExecutable,
            print,
            'literal',
          ]);
      await repo.write('lib/feature.dart', 'int feature = 2;');
      final selected = await run('integration_test');
      expect(selected.exitCode, 0, reason: '${selected.stderr}');
      expect(
        (selected.stdout as String).trim(),
        '[literal, integration_test/feature_test.dart]',
      );
      await repo.write('assets/icon.png', '');
      for (final entry in {
        'integration_test': '[literal, integration_test]',
        'test': '[literal]',
      }.entries) {
        final full = await run(entry.key, '--allow-full');
        expect(full.exitCode, 0, reason: '${full.stderr}');
        expect((full.stdout as String).trim(), entry.value);
      }
    },
  );

  test('an invalid or missing directory fails without a plan', () async {
    await repo.write('file', '');
    await repo.write('Mixed/a_test.dart', 'void main() {}');
    if (!Platform.isWindows) {
      await Link(p.join(repo.path, 'linked')).create('test');
      await Link(p.join(repo.path, 'dangling')).create('absent');
    }
    for (final (name, code) in [
      ('', 64),
      ('.', 64),
      ('..', 64),
      ('lib', 64),
      ('tests/', 64),
      ('test/unit', 64),
      (r'test\unit', 64),
      ('test?slow', 64),
      ('test#slow', 64),
      ('test%20', 64),
      ('test:slow', 64),
      ('-tests', 64),
      ('missing', 65),
      ('file', 65),
      ('mixed', 65),
      if (!Platform.isWindows) ('linked', 65),
      if (!Platform.isWindows) ('dangling', 65),
    ]) {
      for (final extra in [
        <String>[],
        if (code == 65) ['--workspace'],
      ]) {
        final result = await repo.call([
          'select',
          '--base',
          'baseline',
          '--test-dir=$name',
          ...extra,
        ]);
        expect(result.exitCode, code, reason: '$name $extra ${result.stderr}');
        expect(result.stdout, isEmpty);
      }
    }
    final timed = await repo.call([
      'run',
      '--base',
      'baseline',
      '--test-dir',
      'integration_test',
      '--timings',
      'timings.json',
      '--',
      'flutter',
      'test',
    ]);
    expect(timed.exitCode, 64);
    expect(timed.stderr, contains('--timings supports only --test-dir test'));
  });

  test('--ignore and --explain follow the selected directory', () async {
    await integrationTests();
    await repo.write('integration_test/notes.md', '');
    await repo.write('lib/leaf.dart', 'int value = 2;');
    final plan = await integrationPlan(['--ignore', '**.md', '--explain']);
    expect(plan['ignored_files'], ['integration_test/notes.md']);
    expect(plan['explanations'], {
      'integration_test/helper_test.dart': [
        'integration_test/helper_test.dart',
        'test/helper.dart',
        'lib/barrel.dart',
        'lib/leaf.dart',
      ],
    });
    final protected = await repo.call([
      'select',
      '--base',
      'baseline',
      '--test-dir',
      'integration_test',
      '--ignore',
      'integration_test/**',
    ]);
    expect(protected.exitCode, 65);
    expect(protected.stdout, isEmpty);
    expect(protected.stderr, contains('protected input'));
  });

  test(
    '--ignore protects sources that a link in the directory leads to',
    () async {
      await integrationTests();
      await repo.write('shared/linked.dart', '');
      await Link(
        p.join(repo.path, 'integration_test/shared'),
      ).create('../shared');
      await baseline();
      await repo.write('shared/linked.dart', 'int changed = 1;');
      final result = await repo.call([
        'select',
        '--base',
        'baseline',
        '--test-dir',
        'integration_test',
        '--ignore',
        'shared/**',
      ]);
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('protected input: shared/linked.dart'));
    },
    testOn: '!windows',
  );

  test('--workspace skips packages without the directory', () async {
    await integrationTests();
    await repo.write(
      'pubspec.yaml',
      'name: fixture\nenvironment:\n  sdk: ^3.8.0\nworkspace: [packages/b]\n',
    );
    await repo.write(
      'packages/b/pubspec.yaml',
      'name: b\nenvironment:\n  sdk: ^3.8.0\nresolution: workspace\n',
    );
    await repo.write('packages/b/lib/b.dart', 'int b = 1;');
    await repo.write('packages/b/lib/unit.dart', 'int unit = 1;');
    await repo.write(
      'packages/b/test/b_test.dart',
      "import 'package:b/unit.dart'; void main() {}",
    );
    await repo.write('lib/feature.dart', "export 'package:b/b.dart';");
    final config = File(p.join(repo.path, '.dart_tool/package_config.json'));
    final content =
        jsonDecode(await config.readAsString()) as Map<String, dynamic>;
    (content['packages'] as List).add({
      'name': 'b',
      'rootUri': Directory(p.join(repo.path, 'packages/b')).uri.toString(),
      'packageUri': 'lib/',
      'languageVersion': '3.8',
    });
    await config.writeAsString(jsonEncode(content));
    await baseline();

    Future<List<Object?>> tests() async {
      final plan = await integrationPlan(['--workspace']);
      expect(plan['mode'], 'selected', reason: '${plan['reason']}');
      return [for (final package in plan['packages'] as List) package['tests']];
    }

    await repo.write('packages/b/lib/b.dart', 'int b = 2;');
    expect(await tests(), [
      ['integration_test/feature_test.dart'],
      isEmpty,
    ]);
    await repo.git(['reset', '--hard', 'baseline']);
    await repo.write('packages/b/lib/unit.dart', 'int unit = 2;');
    expect(await tests(), [isEmpty, isEmpty]);

    await repo.write('assets/icon.png', '');
    final full = await repo.call([
      'run',
      '--base',
      'baseline',
      '--workspace',
      '--test-dir',
      'integration_test',
      '--allow-full',
      '--',
      Platform.resolvedExecutable,
      await recorder(),
    ]);
    expect(full.exitCode, 0, reason: '${full.stderr}');
    expect((full.stdout as String).trim(), '[integration_test]');
  });

  test(
    'a test/ link to another test directory does not hide its changes',
    () async {
      await repo.write('test/leaf_test.dart', 'void main() {}');
      await repo.git(['mv', 'test', 'integration_test']);
      await Link(p.join(repo.path, 'test')).create('integration_test');
      await baseline();
      await repo.write('integration_test/other_test.dart', 'void main() { }');
      for (final extra in [
        <String>[],
        ['--workspace'],
      ]) {
        expect((await repo.plan(extra))['mode'], 'full', reason: '$extra');
      }
    },
    testOn: '!windows',
  );

  Future<void> nestedPackage(String root) async {
    await repo.write(
      '$root/pubspec.yaml',
      'name: child\nenvironment:\n  sdk: ^3.8.0\n',
    );
    await repo.write('$root/lib/child.dart', 'int child = 1;');
    final config =
        jsonDecode(
              await File(
                p.join(repo.path, '.dart_tool/package_config.json'),
              ).readAsString(),
            )
            as Map<String, dynamic>;
    (config['packages'] as List).add({
      'name': 'child',
      'rootUri': Directory(p.join(repo.path, root)).uri.toString(),
      'packageUri': 'lib/',
      'languageVersion': '3.8',
    });
    await repo.write(
      '$root/.dart_tool/package_config.json',
      jsonEncode(config),
    );
  }

  test('a package nested in the selected directory hides no change', () async {
    await nestedPackage('test/child');
    for (final test in ['integration_test/a_test.dart', 'e2e/b_test.dart']) {
      await repo.write(
        'test/child/$test',
        "import '../lib/child.dart'; void main() {}",
      );
    }
    await baseline();
    Future<void> expectFull(String path) async {
      final file = File(p.join(repo.path, path));
      await file.writeAsString('${await file.readAsString()}\n');
      final plan = await repo.plan(['--workspace']);
      expect(plan['mode'], 'full', reason: path);
      await repo.git(['reset', '--hard', 'baseline']);
    }

    Future<void> expectChildChangeSelects(List<List<String>> tests) async {
      await repo.write('test/child/lib/child.dart', 'int child = 2;');
      final plan = await repo.plan(['--workspace']);
      expect(plan['mode'], 'selected');
      expect((plan['packages'] as List).map((p) => (p as Map)['tests']), tests);
      await repo.git(['reset', '--hard', 'baseline']);
    }

    const outerTests = [
      'test/child/e2e/b_test.dart',
      'test/child/integration_test/a_test.dart',
    ];
    await expectFull('test/child/integration_test/a_test.dart');
    await expectChildChangeSelects([outerTests, []]);
    await repo.write(
      'test/child/test/consumer_test.dart',
      "import '../integration_test/a_test.dart'; void main() {}",
    );
    await baseline();
    await expectFull('test/child/integration_test/a_test.dart');
    await repo.write(
      'integration_test/outer_test.dart',
      "import '../test/child/lib/child.dart'; void main() {}",
    );
    await baseline();
    await expectFull('test/child/lib/child.dart');
  });

  test('a test/ link to another package does not hide its changes', () async {
    await nestedPackage('packages/child');
    await repo.write(
      'packages/child/integration_test/a_test.dart',
      'void main() {}',
    );
    await repo.write(
      'packages/child/test/consumer_test.dart',
      "import '../integration_test/a_test.dart'; void main() {}",
    );
    await repo.git(['rm', '-qr', 'test']);
    await Link(
      p.join(repo.path, 'test'),
    ).create('packages/child/integration_test');
    await baseline();
    await repo.write(
      'packages/child/integration_test/a_test.dart',
      'void main() { }',
    );
    expect((await repo.plan(['--workspace']))['mode'], 'full');
  }, testOn: '!windows');

  test(
    'a full workspace run skips only packages without the directory',
    () async {
      final print = await recorder();
      Future<String> run() async {
        final result = await repo.call([
          'run',
          '--base',
          'baseline',
          '--workspace',
          '--test-dir',
          'tests',
          '--allow-full',
          '--',
          Platform.resolvedExecutable,
          print,
        ]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        return (result.stdout as String).trim();
      }

      await nestedPackage('packages/child');
      await repo.write('dart_test.yaml', 'filename: "*_spec.dart"');
      await repo.write('tests/cart_spec.dart', 'void main() {}');
      expect(await run(), '[tests]');
      await Directory(p.join(repo.path, 'tests')).delete(recursive: true);
      await repo.write('packages/child/tests/a_test.dart', 'void main() {}');
      expect(await run(), '[tests]');
    },
  );

  test(
    '--workspace rejects a package whose directory differs in case',
    () async {
      await nestedPackage('packages/child');
      await repo.write('tests/a_test.dart', 'void main() {}');
      await repo.write('packages/child/Tests/b_test.dart', 'void main() {}');
      final result = await repo.call([
        'select',
        '--base',
        'baseline',
        '--workspace',
        '--test-dir',
        'tests',
      ]);
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('with this exact name'));
    },
  );

  test('a package nested in a named directory keeps its tests', () async {
    await nestedPackage('tests/child');
    await repo.write(
      'pubspec.yaml',
      'name: fixture\nenvironment:\n  sdk: ^3.8.0\nworkspace: [tests/child]\n',
    );
    await repo.write(
      'tests/child/pubspec.yaml',
      'name: child\nenvironment:\n  sdk: ^3.8.0\nresolution: workspace\n',
    );
    await File(
      p.join(repo.path, 'tests/child/.dart_tool/package_config.json'),
    ).rename(p.join(repo.path, '.dart_tool/package_config.json'));
    await repo.write('tests/shared.dart', 'int shared = 1;');
    await repo.write('tests/unrelated_test.dart', 'void main() {}');
    for (final test in [
      'tests/a_test.dart',
      'tests/child/b_test.dart',
      'tests/child/test/c_test.dart',
      'tests/child/tests/d_test.dart',
    ]) {
      final shared = p.posix.relative(
        'tests/shared.dart',
        from: p.posix.dirname(test),
      );
      await repo.write(test, "import '$shared'; void main() {}");
    }
    await baseline();
    Future<Map<String, dynamic>> plan() =>
        repo.plan(['--workspace', '--test-dir', 'tests']);

    await repo.write('tests/shared.dart', 'int shared = 2;');
    final selected = await plan();
    expect(selected['mode'], 'selected');
    expect((selected['packages'] as List).map((p) => (p as Map)['tests']), [
      [
        'tests/a_test.dart',
        'tests/child/b_test.dart',
        'tests/child/test/c_test.dart',
      ],
      ['tests/d_test.dart'],
    ]);
    await repo.git(['reset', '--hard', 'baseline']);

    await repo.write('tests/child/test/c_test.dart', 'void main() {}');
    expect((await plan())['mode'], 'full');
  });

  for (final directory in ['test', 'tests']) {
    test('tests in $directory/ with a separate resolution require a full '
        'plan', () async {
      final child = '$directory/child';
      await nestedPackage(child);
      for (final copy in ['packages/c', '.dart_tool/hosted/c']) {
        await repo.write(
          '$copy/pubspec.yaml',
          'name: c\nenvironment:\n  sdk: ^3.8.0\n',
        );
        await repo.write('$copy/lib/value.dart', 'int value = 1;');
      }
      for (final MapEntry(key: root, value: copy) in {
        '.': 'packages/c',
        child: '.dart_tool/hosted/c',
      }.entries) {
        final file = File(
          p.join(repo.path, root, '.dart_tool/package_config.json'),
        );
        final config =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        (config['packages'] as List).add({
          'name': 'c',
          'rootUri': Directory(p.join(repo.path, copy)).uri.toString(),
          'packageUri': 'lib/',
          'languageVersion': '3.8',
        });
        await file.writeAsString(jsonEncode(config));
      }
      await repo.write(
        'packages/c/.dart_tool/package_config.json',
        await File(
          p.join(repo.path, '.dart_tool/package_config.json'),
        ).readAsString(),
      );
      const consumer = "import 'package:c/value.dart'; void main() {}";
      await repo.write('$directory/a_test.dart', consumer);
      await repo.write('$child/$directory/b_test.dart', consumer);
      await baseline();
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      final plan = await repo.plan(['--workspace', '--test-dir', directory]);
      expect(plan['mode'], 'full');
      expect(plan['reason'], contains('resolves its dependencies separately'));
    });
  }

  for (final directory in ['test', 'tests']) {
    test('a package in $directory/fixtures/ requires a full plan', () async {
      await nestedPackage('$directory/fixtures/child');
      await repo.write(
        '$directory/a_test.dart',
        "import 'fixtures/child/lib/child.dart'; void main() {}",
      );
      await baseline();
      await repo.write(
        '$directory/fixtures/child/lib/child.dart',
        'int child = 2;',
      );
      final plan = await repo.plan(['--workspace', '--test-dir', directory]);
      expect(plan['mode'], 'full');
      expect(plan['reason'], startsWith('Global input'));
    });
  }
}
