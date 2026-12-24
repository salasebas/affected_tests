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

  test('hosted package behind a symbolic link keeps workspace edges', () async {
    final hosted = await Directory.systemTemp.createTemp('hosted_link');
    addTearDown(() => hosted.delete(recursive: true));
    for (final MapEntry(key: name, value: content) in {
      'barrel.dart': "export '../leaf.dart';",
      'leaf.dart': "export 'package:fixture/leaf.dart';",
    }.entries) {
      final file = File(p.join(hosted.path, 'bridge/lib', name));
      await file.parent.create(recursive: true);
      await file.writeAsString(content);
    }
    final link = await Link(
      p.join(hosted.path, 'link'),
    ).create(p.join(hosted.path, 'bridge'));
    final configFile = File(
      p.join(repo.path, '.dart_tool/package_config.json'),
    );
    final config =
        jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
    (config['packages'] as List).add({
      'name': 'bridge',
      'rootUri': Directory(link.path).uri.toString(),
      'packageUri': 'lib/',
      'languageVersion': '3.8',
    });
    await configFile.writeAsString(jsonEncode(config));
    await repo.write(
      'test/bridge_test.dart',
      "import 'package:bridge/barrel.dart'; void main() {}",
    );
    await baseline();
    await repo.write('lib/leaf.dart', 'int value = 2;');
    final result = await repo.call([
      'select',
      '--base',
      'baseline',
      '--workspace',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final plan = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    expect(plan['mode'], 'selected', reason: '${plan['reason']}');
    expect(((plan['packages'] as List).single as Map)['tests'], [
      'test/bridge_test.dart',
      'test/leaf_test.dart',
    ]);
  }, testOn: '!windows');

  for (final packageUri in ['lib/', 'lib//']) {
    test('nested packages at $packageUri resolve from every owner', () async {
      await repo.write(
        'pubspec.yaml',
        'name: fixture\nenvironment:\n  sdk: ^3.8.0\ndependencies:\n  child:\n    path: lib/child\n',
      );
      await repo.write(
        'lib/child/pubspec.yaml',
        'name: child\nenvironment:\n  sdk: ^3.8.0\n',
      );
      final configFile = File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      );
      final config =
          jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
      (config['packages'] as List).add({
        'name': 'child',
        'rootUri': Directory(p.join(repo.path, 'lib/child')).uri.toString(),
        'packageUri': packageUri,
        'languageVersion': '3.8',
      });
      await configFile.writeAsString(jsonEncode(config));
      await repo.write(
        'lib/child/.dart_tool/package_config.json',
        jsonEncode({
          'configVersion': 2,
          'packages': [
            {
              'name': 'child',
              'rootUri': '../',
              'packageUri': 'lib/',
              'languageVersion': '3.8',
            },
          ],
        }),
      );
      await repo.write(
        'lib/child/lib/loaded.dart',
        "export '../../../shared.dart';",
      );
      await repo.write('lib/child/lib/shared.dart', 'int shared = 1;');
      await repo.write('lib/shared.dart', 'int shared = 1;');
      await repo.write(
        'test/loaded_test.dart',
        "import 'package:child/loaded.dart'; void main() => print(shared);",
      );
      await repo.write(
        'test/direct_test.dart',
        "import 'package:child/shared.dart'; void main() {}",
      );
      await baseline();
      await repo.write('lib/child/lib/shared.dart', 'int renamed = 1;');
      final result = await repo.call([
        'select',
        '--base',
        'baseline',
        '--workspace',
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final plan = jsonDecode(result.stdout as String) as Map<String, dynamic>;
      expect(plan['mode'], 'selected', reason: '${plan['reason']}');
      expect((plan['packages'] as List).map((p) => (p as Map)['tests']), [
        ['test/direct_test.dart', 'test/loaded_test.dart'],
        <String>[],
      ]);
    });
  }

  for (final workspace in [false, true]) {
    final mode = workspace ? 'with --workspace' : 'in one package';

    Future<({Object? mode, Object? reason, Object? tests})> plan() async {
      final result = await repo.call([
        'select',
        '--base',
        'baseline',
        if (workspace) '--workspace',
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final plan = jsonDecode(result.stdout as String) as Map<String, dynamic>;
      return (
        mode: plan['mode'],
        reason: plan['reason'],
        tests: workspace
            ? ((plan['packages'] as List).single as Map)['tests']
            : plan['tests'],
      );
    }

    Future<void> expectSelected(List<String> tests) async {
      final actual = await plan();
      expect(actual.mode, 'selected', reason: '${actual.reason}');
      expect(actual.tests, tests);
    }

    for (final MapEntry(key: kind, value: directive) in {
      'import': "import '../../../core/c.dart';",
      'export': "export '../../../core/c.dart';",
      'part': "part '../../../core/c.dart';",
      'conditional import':
          "import '../../leaf.dart' if (dart.library.html) '../../../core/c.dart';",
    }.entries) {
      test('$kind climbing past lib/ stays in the package $mode', () async {
        final header = kind == 'part' ? "part of '../a/b/p.dart';\n" : '';
        await repo.write('lib/a/b/p.dart', directive);
        await repo.write('lib/core/c.dart', '${header}int core = 1;');
        await repo.write(
          'test/p_test.dart',
          "import 'package:fixture/a/b/p.dart'; void main() {}",
        );
        await baseline();
        await repo.write('lib/core/c.dart', '${header}int core = 2;');
        await expectSelected(['test/p_test.dart']);
      });
    }

    test('package root behind a symbolic link resolves $mode', () async {
      final links = await Directory.systemTemp.createTemp('linked_root');
      addTearDown(() => links.delete(recursive: true));
      final link = await Link(p.join(links.path, 'root')).create(repo.path);
      final configFile = File(
        p.join(repo.path, '.dart_tool/package_config.json'),
      );
      final config =
          jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
      (config['packages'] as List).cast<Map<String, dynamic>>().singleWhere(
        (package) => package['name'] == 'fixture',
      )['rootUri'] = Directory(
        link.path,
      ).uri.toString();
      await configFile.writeAsString(jsonEncode(config));
      await repo.write('lib/barrel.dart', "export '../../leaf.dart';");
      await baseline();
      await repo.write('lib/leaf.dart', 'int value = 2;');
      await expectSelected(['test/leaf_test.dart']);
    }, testOn: '!windows');

    test('missing targets and extra ../ in tests stay full $mode', () async {
      for (final (path, uri) in [
        ('lib/barrel.dart', '../../missing.dart'),
        ('test/helper.dart', '../../lib/barrel.dart'),
      ]) {
        await repo.write(path, "export '$uri';");
        final actual = await plan();
        expect(actual.mode, 'full');
        expect(actual.reason, contains('Unresolved import'));
        expect(actual.reason, contains(uri));
        await repo.git(['reset', '--hard', 'baseline']);
      }
    });

    test('empty path segments require a full plan $mode', () async {
      await repo.write('lib/loaded.dart', "export '../../test/shared.dart';");
      await repo.write('lib/test/shared.dart', 'int shared = 1;');
      await repo.write('test/shared.dart', 'int shared = 1;');
      await repo.write(
        'test/path_test.dart',
        "import '../lib//loaded.dart'; void main() => print(shared);",
      );
      await repo.write(
        'test/shared_test.dart',
        "import 'shared.dart'; void main() {}",
      );
      await baseline();
      await repo.write('test/shared.dart', 'int renamed = 1;');
      final actual = await plan();
      expect(actual.mode, 'full');
      expect(actual.reason, contains('../lib//loaded.dart'));
    });

    test('imports through a symbolic link require a full plan $mode', () async {
      await repo.write('lib/loaded.dart', "export '../../test/shared.dart';");
      await repo.write('lib/test/shared.dart', 'int shared = 1;');
      await repo.write('test/shared.dart', 'int shared = 1;');
      await Link(
        p.join(repo.path, 'tools/deep/loaded.dart'),
      ).create('../../lib/loaded.dart', recursive: true);
      await repo.write(
        'test/path_test.dart',
        "import '../tools/deep/loaded.dart'; void main() => print(shared);",
      );
      await repo.write(
        'test/shared_test.dart',
        "import 'shared.dart'; void main() {}",
      );
      await baseline();
      await repo.write('test/shared.dart', 'int renamed = 1;');
      final actual = await plan();
      expect(actual.mode, 'full');
      expect(actual.reason, contains('../tools/deep/loaded.dart'));
    }, testOn: '!windows');

    for (final linked in [false, true]) {
      final access = linked ? 'linked from outside Git' : 'in the repository';
      test('an ignored deletion cannot hide a target $access $mode', () async {
        const root = 'packages/app';
        var target = 'tools/shared.dart';
        var climb = '../../../';
        if (linked) {
          final outside = await Directory.systemTemp.createTemp('outside_');
          addTearDown(() => outside.delete(recursive: true));
          await Link(
            p.join(outside.path, 'alias.dart'),
          ).create(p.join(repo.path, target));
          target = '${p.basename(outside.path)}/alias.dart';
          climb = '../../../../';
        }
        await repo.write(
          '$root/pubspec.yaml',
          'name: app\nenvironment:\n  sdk: ^3.8.0\n',
        );
        await repo.write(
          '$root/.dart_tool/package_config.json',
          jsonEncode({
            'configVersion': 2,
            'packages': [
              {
                'name': 'app',
                'rootUri': '../',
                'packageUri': 'lib/',
                'languageVersion': '3.8',
              },
            ],
          }),
        );
        await repo.write('$root/lib/loaded.dart', "export '$climb$target';");
        await repo.write('$root/lib/$target', 'int shared = 1;');
        await repo.write('tools/shared.dart', 'int shared = 1;');
        await repo.write(
          '$root/test/path_test.dart',
          "import '../lib/loaded.dart'; void main() => print(shared);",
        );
        await baseline();
        await File(p.join(repo.path, 'tools/shared.dart')).delete();
        final result = await repo.call([
          'select',
          '--base',
          'baseline',
          '--root',
          root,
          '--ignore',
          'tools/**',
          if (workspace) ...['--workspace', '--package', root],
        ]);
        expect(result.exitCode, 65, reason: '${result.stdout}');
        expect(result.stderr, contains('protected input: tools/shared.dart'));
      }, testOn: linked ? '!windows' : null);
    }

    test('deep missing targets are not link cycles $mode', () async {
      final target = '${'d/' * 100}leaf.dart';
      await repo.write('lib/barrel.dart', "export '../$target';");
      await repo.write('lib/$target', 'int value = 1;');
      await baseline();
      await repo.write('lib/$target', 'int value = 2;');
      final result = await repo.call([
        'select',
        '--base',
        'baseline',
        '--ignore',
        'docs/**',
        if (workspace) '--workspace',
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('"test/leaf_test.dart"'));
      expect(result.stdout, contains('"mode":"selected"'));
    }, testOn: '!windows');

    test('libraries loaded by path keep their disk targets $mode', () async {
      await repo.write('lib/loaded.dart', "export '../test/shared.dart';");
      await repo.write('lib/test/shared.dart', 'int shared = 1;');
      await repo.write('test/shared.dart', 'int shared = 1;');
      await repo.write(
        'test/path_test.dart',
        "import '../lib/loaded.dart'; void main() {}",
      );
      await repo.write(
        'test/package_test.dart',
        "import 'package:fixture/loaded.dart'; void main() {}",
      );
      await repo.write(
        'test/shared_test.dart',
        "import 'shared.dart'; void main() {}",
      );
      await baseline();
      for (final (path, direct) in [
        ('test/shared.dart', ['test/shared_test.dart']),
        ('lib/test/shared.dart', <String>[]),
      ]) {
        await repo.write(path, 'int shared = 2;');
        await expectSelected([
          'test/package_test.dart',
          'test/path_test.dart',
          ...direct,
        ]);
        await repo.git(['reset', '--hard', 'baseline']);
      }
    });
  }
}
