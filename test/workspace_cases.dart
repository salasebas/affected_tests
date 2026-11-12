part of 'cli_test.dart';

void workspaceCases(Repo Function() currentRepo) {
  late Repo repo;
  setUp(() => repo = currentRepo());

  Future<void> workspace() async {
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
    final configFile = File(
      p.join(repo.path, '.dart_tool/package_config.json'),
    );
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

  Future<ProcessResult> call([List<String> extra = const []]) =>
      repo.call(['select', '--base', 'baseline', '--workspace', ...extra]);
  List<dynamic> packages(ProcessResult result) {
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    return (jsonDecode(result.stdout as String) as Map)['packages'] as List;
  }

  test(
    'workspace retains transitive package tests and package-relative paths',
    () async {
      await workspace();
      await repo.write('packages/c/lib/value.dart', 'int value = 2;');
      final before = await repo.git(['status', '--porcelain']);
      final result = await call();
      packages(result);
      final plan = jsonDecode(result.stdout as String) as Map;
      expect(plan['mode'], 'selected');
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
    'workspace rejects malformed metadata and stale workspace membership',
    () async {
      await workspace();
      final configFile = File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      );
      final original = await configFile.readAsString();
      final config = jsonDecode(original) as Map;
      (config['packages'] as List).removeWhere(
        (dynamic entry) => (entry as Map)['name'] == 'c',
      );
      await configFile.writeAsString(jsonEncode(config));
      expect((await call()).exitCode, 65);
      await configFile.writeAsString(original);
      await repo.write('pubspec.lock', 'not a lock');
      expect((await call()).exitCode, 65);
      await File(p.join(repo.path, 'pubspec.lock')).delete();
      await repo.write(
        'pubspec.yaml',
        (await File(
          p.join(repo.path, 'pubspec.yaml'),
        ).readAsString()).replaceFirst('packages/c', 'packages/*'),
      );
      final result = await call();
      expect(result.exitCode, 0);
      expect((jsonDecode(result.stdout as String) as Map)['mode'], 'full');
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
}
