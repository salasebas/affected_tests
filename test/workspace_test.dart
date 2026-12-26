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

  test(
    'workspace retains transitive package tests and package-relative paths',
    () async {
      await workspace();
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      final before = await repo.git(['status', '--porcelain']);
      final result = await call();
      final plan = jsonDecode(result.stdout as String) as Map;
      expect(plan['mode'], 'selected', reason: jsonEncode(plan));
      expect(plan['changed_files'], ['packages/c/lib/value.dart']);
      expect(plan['total_tests'], 4);
      final selected = packages(result);
      expect(selected.map((p) => p['name']), ['fixture', 'b', 'c']);
      expect(selected.map((p) => p['tests']), [
        ['test/leaf_test.dart'],
        ['test/value_test.dart'],
        ['test/value_test.dart'],
      ]);
      expect(selected.map((p) => p['root']), [
        '.',
        'packages/b package',
        'packages/c',
      ]);
      expect(await repo.git(['status', '--porcelain']), before);
      expect(packages(await call(['--root', 'packages/b package'])), selected);
    },
  );

  test('a change selects only tests whose own resolution reaches it', () async {
    for (final root in ['packages/c', 'packages/d', '.dart_tool/hosted/c']) {
      final name = p.basename(root);
      await repo.write(
        '$root/pubspec.yaml',
        'name: $name\nenvironment:\n  sdk: ^3.8.0\n',
      );
      await repo.write('$root/lib/value.dart', 'int value = 1;');
    }
    Future<void> resolve(String root, Map<String, String> roots) => repo.write(
      p.join(root, '.dart_tool/package_config.json'),
      jsonEncode({
        'configVersion': 2,
        'packages': [
          for (final MapEntry(key: name, value: path) in roots.entries)
            {
              'name': name,
              'rootUri': Directory(p.join(repo.path, path)).uri.toString(),
              'packageUri': 'lib/',
              'languageVersion': '3.8',
            },
        ],
      }),
    );
    await resolve('.', {'fixture': '.', 'c': 'packages/c'});
    await resolve('packages/c', {'c': 'packages/c'});
    await resolve('packages/d', {
      'd': 'packages/d',
      'c': '.dart_tool/hosted/c',
    });
    const consumer = "import 'package:c/value.dart'; void main() {}";
    await repo.write('test/leaf_test.dart', consumer);
    await repo.write('packages/d/test/value_test.dart', consumer);
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await repo.write('packages/c/lib/value.dart', 'int value = 2;');
    final result = await call();
    final selected = packages(result);
    expect((jsonDecode(result.stdout as String) as Map)['mode'], 'selected');
    expect(
      {for (final p in selected) p['name']: p['tests']},
      {
        'fixture': ['test/leaf_test.dart'],
        'c': isEmpty,
        'd': isEmpty,
      },
    );
  });

  test('--full-on matches repository paths in another package', () async {
    await workspace();
    await repo.write('packages/c/lib/value.dart', 'int value = 2;');
    final arguments = ['--root', 'packages/b package', '--full-on'];
    final unmatched = await call([...arguments, 'lib/value.dart']);
    packages(unmatched);
    expect((jsonDecode(unmatched.stdout as String) as Map)['mode'], 'selected');
    final matched = await call([...arguments, 'packages/c/**']);
    expect(packages(matched).map((p) => p['tests']), [
      ['test/leaf_test.dart', 'test/other_test.dart'],
      ['test/value_test.dart'],
      ['test/value_test.dart'],
    ]);
    final plan = jsonDecode(matched.stdout as String) as Map;
    expect(plan['mode'], 'full');
    expect(
      plan['reason'],
      "packages/c/lib/value.dart matches --full-on 'packages/c/**'.",
    );
  });

  test(
    'workspace explanations cross packages with repository-relative chains',
    () async {
      await workspace();
      Future<Map<String, dynamic>> plan([List<String> extra = const []]) =>
          repo.plan(['--workspace', ...extra]);
      Iterable<dynamic> explanations(Map<String, dynamic> plan) =>
          (plan['packages'] as List).map((p) => (p as Map)['explanations']);
      expect(
        explanations(await plan(['--explain'])),
        everyElement(<String, dynamic>{}),
      );
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      final explained = await plan(['--explain']);
      expect(explanations(explained), [
        {
          'test/leaf_test.dart': [
            'test/leaf_test.dart',
            'test/helper.dart',
            'lib/barrel.dart',
            'lib/leaf.dart',
            'packages/b package/lib/value.dart',
            'packages/c/lib/value.dart',
          ],
        },
        {
          'test/value_test.dart': [
            'packages/b package/test/value_test.dart',
            'packages/b package/lib/value.dart',
            'packages/c/lib/value.dart',
          ],
        },
        {
          'test/value_test.dart': [
            'packages/c/test/value_test.dart',
            'packages/c/lib/value.dart',
          ],
        },
      ]);
      for (final package in explained['packages'] as List) {
        (package as Map).remove('explanations');
      }
      expect(await plan(), explained);
      await repo.write('shared.yaml', 'changed');
      final full = await plan(['--explain']);
      expect(full['mode'], 'full');
      expect(full, await plan());
    },
  );

  test(
    'workspace execution visits each owning directory and preserves failure',
    () async {
      await workspace();
      final recorder = File(p.join(repo.path, '.dart_tool/record.dart'));
      await recorder.writeAsString(
        "import 'dart:io'; import 'dart:convert'; void main(List<String> args) { File('.dart_tool/record.json').parent.createSync(recursive: true); File('.dart_tool/record.json').writeAsStringSync(jsonEncode(args)); if (Directory.current.path.endsWith('b package')) exit(23); }",
      );
      Future<ProcessResult> run([List<String> extra = const []]) => repo.call([
        'run',
        '--base',
        'baseline',
        '--workspace',
        ...extra,
        '--',
        Platform.resolvedExecutable,
        recorder.path,
        'literal argument',
      ]);
      expect((await run()).exitCode, 0);
      expect(
        await File(p.join(repo.path, '.dart_tool/record.json')).exists(),
        isFalse,
      );
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      expect((await run()).exitCode, 23);
      for (final root in ['.', 'packages/b package', 'packages/c']) {
        expect(
          jsonDecode(
            await File(
              p.join(repo.path, root, '.dart_tool/record.json'),
            ).readAsString(),
          ),
          [
            'literal argument',
            root == '.' ? 'test/leaf_test.dart' : 'test/value_test.dart',
          ],
        );
      }
      await repo.write('shared-config.yaml', 'changed');
      expect((await run()).exitCode, 65);
      expect((await run(['--allow-full'])).exitCode, 23);
      for (final root in ['.', 'packages/b package', 'packages/c']) {
        expect(
          jsonDecode(
            await File(
              p.join(repo.path, root, '.dart_tool/record.json'),
            ).readAsString(),
          ),
          ['literal argument'],
        );
      }
    },
  );

  test(
    'workspace follows conditional exports, parts and package cycles',
    () async {
      await workspace();
      await repo.write(
        'packages/c/lib/value.dart',
        "export 'package:b/value.dart'; part '../../b package/lib/piece.dart';",
      );
      await repo.write(
        'packages/b package/lib/piece.dart',
        'part of "../../c/lib/value.dart"; int value = 1;',
      );
      await repo.write(
        'packages/b package/lib/value.dart',
        "export 'value_io.dart' if (dart.library.html) 'package:c/value.dart';",
      );
      await repo.write(
        'packages/b package/lib/value_io.dart',
        'int value = 1;',
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write(
        'packages/b package/lib/piece.dart',
        'part of "../../c/lib/value.dart"; int value = 2;',
      );
      expect(packages(await call()).map((p) => (p['tests'] as List).length), [
        1,
        1,
        1,
      ]);
    },
  );

  test(
    'workspace global and unknown inputs stay full, missing members fail',
    () async {
      await workspace();
      for (final path in [
        'pubspec.yaml',
        'packages/c/pubspec.yaml',
        'packages/c/pubspec_overrides.yaml',
        'packages/c/test/assets/input.dart',
        'shared.yaml',
      ]) {
        final file = File(p.join(repo.path, path));
        await repo.write(
          path,
          '${await file.exists()
              ? await file.readAsString()
              : path.endsWith('.dart')
              ? 'int value = 1;'
              : path.endsWith('pubspec_overrides.yaml')
              ? '{}'
              : ''}\n',
        );
        final result = await call();
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(
          (jsonDecode(result.stdout as String) as Map)['mode'],
          'full',
          reason: path,
        );
        expect(
          packages(result).expand((p) => p['tests'] as List),
          hasLength(4),
        );
        await repo.git(['reset', '--hard', 'baseline']);
        if (await file.exists() &&
            !['pubspec.yaml', 'packages/c/pubspec.yaml'].contains(path)) {
          await file.delete();
        }
      }
      await Directory(p.join(repo.path, 'packages/c')).delete(recursive: true);
      final result = await call();
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
    },
  );
  test(
    'separate path resolutions retain A to B to C and reject missing metadata',
    () async {
      await workspace();
      await repo.write(
        'lib/leaf.dart',
        "export 'package:b/value.dart'; void consume(final int value) {}",
      );
      await repo.write(
        'pubspec.yaml',
        'name: fixture\nenvironment:\n  sdk: ^3.8.0\ndependencies:\n  b:\n    path: packages/b package\n',
      );
      await repo.write(
        'packages/b package/pubspec.yaml',
        'name: b\nenvironment:\n  sdk: ^3.8.0\ndependencies:\n  c:\n    path: ../c\n',
      );
      await repo.write(
        'packages/c/pubspec.yaml',
        'name: c\nenvironment:\n  sdk: ^3.8.0\n',
      );
      for (final root in ['.', 'packages/b package', 'packages/c']) {
        final result = await Process.run(Platform.resolvedExecutable, [
          'pub',
          'get',
        ], workingDirectory: p.join(repo.path, root));
        expect(result.exitCode, 0, reason: '${result.stderr}');
      }
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      expect(packages(await call()).map((p) => (p['tests'] as List).length), [
        1,
        1,
        1,
      ]);
      expect(
        packages(
          await call(['--root', 'packages/c', '--package', '.']),
        ).map((p) => (p['tests'] as List).length),
        [1, 1, 1],
      );
      final external = await Directory.systemTemp.createTemp('hosted_fixture');
      addTearDown(() => external.delete(recursive: true));
      final bConfig = File(
        p.join(repo.path, 'packages/b package/.dart_tool/package_config.json'),
      );
      final bData = jsonDecode(await bConfig.readAsString()) as Map;
      (bData['packages'] as List).add({
        'name': 'fixture',
        'rootUri': external.uri.toString(),
        'packageUri': 'lib/',
      });
      await bConfig.writeAsString(jsonEncode(bData));
      expect(packages(await call()).map((p) => (p['tests'] as List).length), [
        1,
        1,
        1,
      ]);
      await bConfig.writeAsString('{}');
      expect((await call()).exitCode, 65);
    },
  );

  test(
    'tests of a package nested in test/ run from the outer package',
    () async {
      await repo.write(
        'pubspec.yaml',
        'name: fixture\nenvironment:\n  sdk: ^3.8.0\nworkspace: [test/nested]\n',
      );
      await repo.write(
        'test/nested/pubspec.yaml',
        'name: nested\nenvironment:\n  sdk: ^3.8.0\nresolution: workspace\n',
      );
      final configFile = File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      );
      final config =
          jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
      (config['packages'] as List).add({
        'name': 'nested',
        'rootUri': Directory(p.join(repo.path, 'test/nested')).uri.toString(),
        'packageUri': 'lib/',
        'languageVersion': '3.8',
      });
      await configFile.writeAsString(jsonEncode(config));
      await repo.write('test/leaf_test.dart', '''
import 'package:fixture/leaf.dart';
import 'package:test/test.dart';
void main() => test('leaf', () => expect(value, isPositive));
''');
      for (final path in [
        'nested_test.dart',
        'lib/library_test.dart',
        'integration_test/device_test.dart',
        'test/own_test.dart',
      ]) {
        await repo.write('test/nested/$path', '''
import 'package:fixture/leaf.dart';
import 'package:test/test.dart';
void main() => test('nested', () => expect(value, 1));
''');
      }
      await repo.write('test/nested/unrelated_test.dart', 'void main() {}');
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('lib/leaf.dart', 'int value = 2;');

      final result = await call();
      expect(packages(result).map((p) => p['tests']), [
        [
          'test/leaf_test.dart',
          'test/nested/integration_test/device_test.dart',
          'test/nested/lib/library_test.dart',
          'test/nested/nested_test.dart',
        ],
        ['test/own_test.dart'],
      ]);
      final plan = jsonDecode(result.stdout as String) as Map;
      expect(plan['mode'], 'selected');
      expect(plan['total_tests'], 7);
    },
  );

  test('independent nested packages keep their own language version', () async {
    await repo.write(
      'pubspec.yaml',
      'name: fixture\nenvironment:\n  sdk: ">=2.12.0 <4.0.0"\n',
    );
    await repo.write(
      'packages/child/pubspec.yaml',
      'name: child\nenvironment:\n  sdk: ^3.8.0\n',
    );
    await repo.write(
      'packages/child/lib/value.dart',
      '(int, int) value = (1, 2);',
    );
    await repo.write(
      'packages/child/test/value_test.dart',
      "import 'package:child/value.dart'; void main() {}",
    );
    for (final root in ['.', 'packages/child']) {
      final result = await Process.run(Platform.resolvedExecutable, [
        'pub',
        'get',
      ], workingDirectory: p.join(repo.path, root));
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await repo.write(
      'packages/child/lib/value.dart',
      '(int, int) value = (2, 3);',
    );
    final result = await call(['--package', 'packages/child']);
    final selected = packages(result);
    expect((jsonDecode(result.stdout as String) as Map)['mode'], 'selected');
    expect(selected.map((group) => group['tests']), [
      <String>[],
      ['test/value_test.dart'],
    ]);
  });

  test(
    'workspace rejects malformed metadata and stale workspace membership',
    () async {
      await workspace();
      await repo.write('pubspec.lock', 'not a lock');
      expect((await call()).exitCode, 65);
      await File(p.join(repo.path, 'pubspec.lock')).delete();
      await repo.write(
        'pubspec.yaml',
        (await File(
          p.join(repo.path, 'pubspec.yaml'),
        ).readAsString()).replaceFirst('packages/c', 'packages/*'),
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      final globPlan = await call(['--package', '.']);
      expect(
        (jsonDecode(globPlan.stdout as String) as Map)['mode'],
        'selected',
      );
      expect(packages(globPlan).map((p) => (p['tests'] as List).length), [
        1,
        1,
        1,
      ]);
      await repo.write(
        'pubspec.yaml',
        'name: fixture\nworkspace:\n  - "packages/[bad"\n',
      );
      expect((await call()).exitCode, 65);
    },
  );
  test(
    'workspace external path dependencies cannot become empty selected plans',
    () async {
      await workspace();
      final external = await Directory.systemTemp.createTemp(
        'external_package',
      );
      addTearDown(() => external.delete(recursive: true));
      await File(
        p.join(external.path, 'pubspec.yaml'),
      ).writeAsString('name: external\n');
      await Directory(p.join(external.path, 'lib')).create();
      await repo.write(
        'pubspec.yaml',
        '${await File(p.join(repo.path, 'pubspec.yaml')).readAsString()}dependencies:\n  external:\n    path: ${external.path.replaceAll(p.separator, "/")}\n',
      );
      final configFile = File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      );
      final config = jsonDecode(await configFile.readAsString()) as Map;
      (config['packages'] as List).add({
        'name': 'external',
        'rootUri': external.uri.toString(),
        'packageUri': 'lib/',
      });
      await configFile.writeAsString(jsonEncode(config));
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      final result = await call();
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final plan = jsonDecode(result.stdout as String) as Map;
      expect(plan['mode'], 'full');
      expect(plan['reason'], contains('outside the Git repository'));
    },
  );
  test(
    'integration tests cover only the sources that their package resolves',
    () async {
      await workspace();
      final external = await Directory.systemTemp.createTemp('hosted_c');
      addTearDown(() => external.delete(recursive: true));
      await Directory(p.join(external.path, 'lib')).create();
      await File(
        p.join(external.path, 'lib/value.dart'),
      ).writeAsString('int value = 100;');
      await repo.write(
        'pubspec.yaml',
        'name: fixture\nenvironment:\n  sdk: ^3.8.0\n',
      );
      await repo.write('lib/leaf.dart', 'int value = 1;');
      await repo.write('packages/b package/lib/value.dart', 'int value = 1;');
      await repo.write(
        'packages/b package/integration_test/c_test.dart',
        "import 'package:c/value.dart'; void main() {}",
      );
      await repo.write('packages/c/test/value_test.dart', 'void main() {}');
      for (final entry in {'b': 'b package', 'c': 'c'}.entries) {
        await repo.write(
          'packages/${entry.value}/pubspec.yaml',
          'name: ${entry.key}\nenvironment:\n  sdk: ^3.8.0\n',
        );
      }
      final config = await File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      ).readAsString();
      await repo.write('packages/c/.dart_tool/package_config.json', config);
      Future<Map<dynamic, dynamic>> planFor(Uri resolved) async {
        final content = jsonDecode(config) as Map<String, dynamic>;
        (content['packages'] as List).cast<Map<String, dynamic>>().singleWhere(
          (entry) => entry['name'] == 'c',
        )['rootUri'] = resolved
            .toString();
        await repo.write(
          'packages/b package/.dart_tool/package_config.json',
          jsonEncode(content),
        );
        final result = await call();
        expect(result.exitCode, 0, reason: '${result.stderr}');
        return jsonDecode(result.stdout as String) as Map;
      }

      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      final local = await planFor(
        Directory(p.join(repo.path, 'packages/c')).uri,
      );
      expect(local['mode'], 'selected', reason: '${local['reason']}');
      final hosted = await planFor(external.uri);
      expect(hosted['mode'], 'full');
      expect(hosted['reason'], contains('Unmapped source change'));
    },
  );

  test(
    'consumer resolution applies inside local and hosted dependencies',
    () async {
      await workspace();
      final external = await Directory.systemTemp.createTemp(
        'dependency_context',
      );
      addTearDown(() => external.delete(recursive: true));
      await Directory(p.join(external.path, 'lib')).create();
      await File(
        p.join(external.path, 'pubspec.yaml'),
      ).writeAsString('name: c\n');
      await File(
        p.join(external.path, 'lib/value.dart'),
      ).writeAsString('int value = 100;');
      await repo.write(
        'packages/b package/pubspec.yaml',
        'name: b\ndependencies:\n  c: ^1.0.0\n',
      );
      await repo.write(
        'pubspec.yaml',
        'name: fixture\nenvironment:\n  sdk: ^3.8.0\ndependencies:\n  b:\n    path: packages/b package\ndependency_overrides:\n  c:\n    path: packages/c\n',
      );
      await repo.write(
        'packages/c/pubspec.yaml',
        'name: c\nenvironment:\n  sdk: ^3.8.0\n',
      );
      final rootConfig =
          jsonDecode(
                await File(
                  p.join(repo.path, '.dart_tool/package_config.json'),
                ).readAsString(),
              )
              as Map<String, dynamic>;
      await repo.write(
        'packages/c/.dart_tool/package_config.json',
        jsonEncode(rootConfig),
      );
      final bConfig =
          jsonDecode(jsonEncode(rootConfig)) as Map<String, dynamic>;
      for (final entry
          in (bConfig['packages'] as List).cast<Map<String, dynamic>>()) {
        if (entry['name'] == 'c') entry['rootUri'] = external.uri.toString();
      }
      await repo.write(
        'packages/b package/.dart_tool/package_config.json',
        jsonEncode(bConfig),
      );
      Future<void> verifyRuntime() async {
        final client = File(p.join(repo.path, '.dart_tool/client.dart'));
        await client.writeAsString(
          "import 'package:fixture/leaf.dart'; void main() { print(value); }",
        );
        for (final entry in {'.': '2', 'packages/b package': '100'}.entries) {
          final process = await Process.run(Platform.resolvedExecutable, [
            '--packages=${p.join(repo.path, entry.key, '.dart_tool/package_config.json')}',
            client.path,
          ], workingDirectory: repo.path);
          expect(process.exitCode, 0, reason: '${process.stderr}');
          expect((process.stdout as String).trim(), entry.value);
        }
      }

      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      await verifyRuntime();
      var result = await call();
      expect((jsonDecode(result.stdout as String) as Map)['mode'], 'selected');
      expect(packages(result).map((p) => p['tests']), [
        ['test/leaf_test.dart'],
        <String>[],
        ['test/value_test.dart'],
      ]);
      await repo.write('packages/c/lib/value.dart', 'int value = 1;');
      final bridge = await Directory(p.join(external.path, 'bridge')).create();
      await Directory(p.join(bridge.path, 'lib')).create();
      await File(
        p.join(bridge.path, 'pubspec.yaml'),
      ).writeAsString('name: bridge\ndependencies:\n  c: any\n');
      await File(
        p.join(bridge.path, 'lib/value.dart'),
      ).writeAsString("export 'package:c/value.dart';");
      for (final config in [rootConfig, bConfig]) {
        (config['packages'] as List).add({
          'name': 'bridge',
          'rootUri': bridge.uri.toString(),
          'packageUri': 'lib/',
        });
      }
      await repo.write(
        '.dart_tool/package_config.json',
        jsonEncode(rootConfig),
      );
      await repo.write(
        'packages/b package/.dart_tool/package_config.json',
        jsonEncode(bConfig),
      );
      await repo.write(
        'packages/b package/lib/value.dart',
        "export 'package:bridge/value.dart';",
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      await verifyRuntime();
      result = await call();
      expect((jsonDecode(result.stdout as String) as Map)['mode'], 'selected');
      expect(packages(result).map((p) => p['tests']), [
        ['test/leaf_test.dart'],
        <String>[],
        ['test/value_test.dart'],
      ]);
      await repo.write(
        'packages/b package/lib/local.dart',
        "export 'package:c/value.dart';",
      );
      await repo.write(
        'packages/b package/lib/value.dart',
        "export 'local.dart'; export 'package:bridge/value.dart';",
      );
      await repo.write('packages/c/lib/value.dart', 'int value = 1;');
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      expect(
        packages(await call(['--explain'])).map((p) => p['explanations']),
        [
          {
            'test/leaf_test.dart': [
              'test/leaf_test.dart',
              'test/helper.dart',
              'lib/barrel.dart',
              'lib/leaf.dart',
              'packages/b package/lib/value.dart',
              '../${p.basename(external.path)}/bridge/lib/value.dart',
              'packages/c/lib/value.dart',
            ],
          },
          <String, dynamic>{},
          {
            'test/value_test.dart': [
              'packages/c/test/value_test.dart',
              'packages/c/lib/value.dart',
            ],
          },
        ],
      );
    },
  );

  test(
    'an ignored pub cache inside the repository never owns runnable tests',
    () async {
      await workspace();
      await repo.write('.gitignore', '.dart_tool/\n.pub-cache/\n');
      await repo.write('.pub-cache/vendor/pubspec.yaml', 'name: vendor\n');
      await repo.write('.pub-cache/vendor/lib/value.dart', 'int value = 1;');
      await repo.write(
        '.pub-cache/vendor/test/vendor_test.dart',
        "import 'package:missing/value.dart'; void main() {}",
      );
      final file = File(p.join(repo.path, '.dart_tool/package_config.json'));
      final config = jsonDecode(await file.readAsString()) as Map;
      (config['packages'] as List).add({
        'name': 'vendor',
        'rootUri': Directory(
          p.join(repo.path, '.pub-cache/vendor'),
        ).uri.toString(),
        'packageUri': 'lib/',
      });
      await file.writeAsString(jsonEncode(config));
      await repo.write(
        'lib/leaf.dart',
        "export 'package:b/value.dart'; import 'package:vendor/value.dart';",
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('test/other_test.dart', 'void main() { print(1); }');
      final result = await call();
      expect((jsonDecode(result.stdout as String) as Map)['mode'], 'selected');
      expect(packages(result).map((p) => p['name']), ['fixture', 'b', 'c']);
      expect(packages(result).expand((p) => p['tests'] as List), [
        'test/other_test.dart',
      ]);
    },
  );

  test(
    'workspace reads only dependencies that can reach a local package',
    () async {
      await workspace();
      final file = File(p.join(repo.path, '.dart_tool/package_config.json'));
      final config = jsonDecode(await file.readAsString()) as Map;
      Future<void> vendor(String name, String manifest, String library) async {
        await repo.write('vendor/$name/pubspec.yaml', 'name: $name\n$manifest');
        await repo.write('vendor/$name/lib/value.dart', library);
        (config['packages'] as List).add({
          'name': name,
          'rootUri': Directory(
            p.join(repo.path, 'vendor', name),
          ).uri.toString(),
          'packageUri': 'lib/',
        });
      }

      await vendor('direct', 'dependencies:\n  indirect: any\n', '''
export 'package:indirect/value.dart';
''');
      await vendor('indirect', '', 'not Dart;;');
      await file.writeAsString(jsonEncode(config));
      await repo.write(
        'test/other_test.dart',
        "import 'package:direct/value.dart'; void main() {}",
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      final result = await call(['--package', '.']);
      expect((jsonDecode(result.stdout as String) as Map)['mode'], 'selected');
      expect(packages(result).first['tests'], ['test/leaf_test.dart']);

      await repo.write(
        'vendor/indirect/pubspec.yaml',
        'name: indirect\ndependencies:\n  c: any\n',
      );
      await repo.write(
        'vendor/indirect/lib/value.dart',
        "export 'package:c/value.dart';",
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('packages/c/lib/value.dart', 'int value = 3;');
      expect(packages(await call(['--package', '.'])).first['tests'], [
        'test/leaf_test.dart',
        'test/other_test.dart',
      ]);
    },
  );

  test(
    'workspace rejects ambiguous package scope and timed execution usage',
    () async {
      for (final args in [
        ['select', '--base', 'baseline', '--package', '.'],
        [
          'run',
          '--base',
          'baseline',
          '--workspace',
          '--timings',
          't',
          '--',
          'dart',
          'test',
        ],
      ]) {
        final result = await repo.call(args);
        expect(result.exitCode, 64);
        expect(result.stdout, isEmpty);
      }
      final help = await repo.call(['--help']);
      expect(help.stdout, contains('disables repository discovery'));
    },
  );
  test(
    'filesystem workspace globs reject members absent from resolution',
    () async {
      await workspace();
      await repo.write(
        'pubspec.yaml',
        'name: fixture\nworkspace:\n  - packages/*\n',
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      final file = File(p.join(repo.path, '.dart_tool/package_config.json'));
      final config = jsonDecode(await file.readAsString()) as Map;
      (config['packages'] as List).removeWhere(
        (dynamic entry) => (entry as Map)['name'] == 'c',
      );
      await file.writeAsString(jsonEncode(config));
      await repo.write('packages/b package/lib/value.dart', 'int value = 2;');
      final result = await call(['--package', '.']);
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
    },
  );

  test(
    'explicit members inspect shared workspace metadata without running siblings',
    () async {
      await workspace();
      final external = await Directory.systemTemp.createTemp(
        'workspace_external',
      );
      addTearDown(() => external.delete(recursive: true));
      await File(
        p.join(external.path, 'pubspec.yaml'),
      ).writeAsString('name: external\n');
      await Directory(p.join(external.path, 'lib')).create();
      final file = File(p.join(repo.path, '.dart_tool/package_config.json'));
      final config = jsonDecode(await file.readAsString()) as Map;
      (config['packages'] as List).add({
        'name': 'external',
        'rootUri': external.uri.toString(),
        'packageUri': 'lib/',
      });
      await file.writeAsString(jsonEncode(config));
      await repo.write(
        'pubspec.yaml',
        '${await File(p.join(repo.path, 'pubspec.yaml')).readAsString()}dependency_overrides:\n  external:\n    path: ${external.path.replaceAll(p.separator, "/")}\n',
      );
      await repo.write(
        'packages/c/pubspec.yaml',
        'name: c\nresolution: workspace\ndependencies:\n  external: ^1.0.0\n',
      );
      await repo.write(
        'pubspec.lock',
        'packages:\n  external:\n    source: path\n',
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      Future<ProcessResult> scoped() =>
          call(['--root', 'packages/c', '--package', 'packages/c']);
      final result = await scoped();
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect((jsonDecode(result.stdout as String) as Map)['mode'], 'full');
      expect(packages(result).map((p) => p['name']), ['c']);
      expect((jsonDecode(result.stdout as String) as Map)['total_tests'], 1);
      await repo.write('pubspec_overrides.yaml', 'broken: [');
      var invalid = await scoped();
      expect(invalid.exitCode, 65);
      expect(invalid.stdout, isEmpty);
      await File(p.join(repo.path, 'pubspec_overrides.yaml')).delete();
      await repo.write(
        'pubspec.yaml',
        (await File(
          p.join(repo.path, 'pubspec.yaml'),
        ).readAsString()).replaceFirst('name: fixture', 'name: renamed'),
      );
      invalid = await scoped();
      expect(invalid.exitCode, 65);
      expect(invalid.stdout, isEmpty);
    },
  );

  test('effective path overrides replace superseded dependency paths', () async {
    await workspace();
    final original = await Directory.systemTemp.createTemp('original_b');
    addTearDown(() async {
      if (await original.exists()) await original.delete(recursive: true);
    });
    await File(
      p.join(original.path, 'pubspec.yaml'),
    ).writeAsString('name: b\nenvironment:\n  sdk: ^3.8.0\n');
    await repo.write(
      'pubspec.yaml',
      'name: fixture\nenvironment:\n  sdk: ^3.8.0\ndependencies:\n  b:\n    path: ${original.path.replaceAll(p.separator, "/")}\ndependency_overrides:\n  b:\n    path: packages/b package\n',
    );
    await repo.write(
      'packages/b package/pubspec.yaml',
      'name: b\nenvironment:\n  sdk: ^3.8.0\n',
    );
    await repo.write('packages/b package/lib/value.dart', 'int value = 1;');
    for (final root in ['.', 'packages/b package']) {
      final prepared = await Process.run(Platform.resolvedExecutable, [
        'pub',
        'get',
      ], workingDirectory: p.join(repo.path, root));
      expect(prepared.exitCode, 0, reason: '${prepared.stderr}');
    }
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    await repo.write('packages/b package/lib/value.dart', 'int value = 2;');
    var result = await call(['--package', '.']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect((jsonDecode(result.stdout as String) as Map)['mode'], 'selected');
    expect(packages(result).map((p) => p['name']), ['fixture', 'b']);
    expect(packages(result).map((p) => (p['tests'] as List).length), [1, 1]);
    await original.delete(recursive: true);
    result = await call(['--package', '.']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect((jsonDecode(result.stdout as String) as Map)['mode'], 'selected');
  });
  test('workspace override files replace the declared member list', () async {
    await workspace();
    await repo.write('pubspec_overrides.yaml', 'workspace:\n  - packages/c\n');
    final file = File(p.join(repo.path, '.dart_tool/package_config.json'));
    final config = jsonDecode(await file.readAsString()) as Map;
    (config['packages'] as List).removeWhere(
      (dynamic entry) => (entry as Map)['name'] == 'b',
    );
    await file.writeAsString(jsonEncode(config));
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
    final result = await call(['--package', '.']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect((jsonDecode(result.stdout as String) as Map)['mode'], 'full');
    expect(packages(result).map((p) => p['name']), ['fixture', 'c']);
  });
  test(
    'full workspace commands visit packages with no discovered test files',
    () async {
      await workspace();
      await Directory(
        p.join(repo.path, 'packages/c/test'),
      ).delete(recursive: true);
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      final recorder = File(p.join(repo.path, '.dart_tool/full_runner.dart'));
      await recorder.writeAsString(
        "import 'dart:io'; void main() { print(Directory.current.resolveSymbolicLinksSync()); }",
      );
      Future<ProcessResult> run() => repo.call([
        'run',
        '--base',
        'baseline',
        '--workspace',
        '--allow-full',
        '--',
        Platform.resolvedExecutable,
        recorder.path,
      ]);
      final clean = await run();
      expect(clean.exitCode, 0);
      expect(clean.stdout, isEmpty);
      await repo.write('shared-input.yaml', 'changed');
      final result = await run();
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(const LineSplitter().convert(result.stdout as String), [
        await Directory(repo.path).resolveSymbolicLinks(),
        await Directory(
          p.join(repo.path, 'packages/b package'),
        ).resolveSymbolicLinks(),
        await Directory(p.join(repo.path, 'packages/c')).resolveSymbolicLinks(),
      ]);
    },
  );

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
}
