import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  Future<void> pubGet(String root) async {
    final result = await Process.run(Platform.resolvedExecutable, [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: p.join(repo.path, root));
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  const environment = 'environment:\n  sdk: ^3.8.0\n';
  const all = {
    '.': ['test/leaf_test.dart'],
    'packages/b': ['test/value_test.dart'],
    'packages/c': ['test/value_test.dart'],
  };
  const sources = {
    'lib/leaf.dart': "export 'package:b/value.dart';",
    'packages/b/lib/value.dart': "export 'package:c/value.dart';",
    'packages/b/test/value_test.dart':
        "import 'package:b/value.dart'; void main() {}",
    'packages/c/lib/value.dart': 'int value = 1;',
    'packages/c/test/value_test.dart':
        "import 'package:c/value.dart'; void main() {}",
  };

  test('follows imports across a Dart workspace', () async {
    await repo.baseline({
      ...sources,
      'pubspec.yaml':
          'name: fixture\n${environment}workspace:\n  - packages/b\n  - packages/c\n',
      for (final name in ['b', 'c'])
        'packages/$name/pubspec.yaml':
            'name: $name\n${environment}resolution: workspace\n',
      '.gitignore': '.dart_tool/\npubspec.lock\n',
    });
    await pubGet('.');
    await repo.write('packages/c/lib/value.dart', 'int value = 2;');
    expect(await repo.selected(['--workspace']), all);
    final explained = await repo.plan(['--workspace', '--explain']);
    expect(testsByRoot(explained), all);
    expect((explained['packages'] as List).last['explanations'], {
      'test/value_test.dart': [
        'packages/c/test/value_test.dart',
        'packages/c/lib/value.dart',
      ],
    });
    expect(await repo.selected(['--workspace', '--root', 'packages/b']), all);
    expect(await repo.selected(), {'.': all['.']});
    expect(await repo.selected(['--root', 'packages/b']), {
      'packages/b': all['packages/b'],
    });
  });

  test('follows path dependencies that each package resolves', () async {
    String manifest(String name, [String? dependency, String path = '']) =>
        'name: $name\n$environment'
        '${dependency == null ? '' : 'dependencies:\n  $dependency:\n    path: $path\n'}';
    await repo.baseline({
      ...sources,
      'pubspec.yaml': manifest('fixture', 'b', 'packages/b'),
      'packages/b/pubspec.yaml': manifest('b', 'c', '../c'),
      'packages/c/pubspec.yaml': manifest('c'),
      '.gitignore': '.dart_tool/\npubspec.lock\n',
    });
    await Future.wait(['.', 'packages/b', 'packages/c'].map(pubGet));
    await repo.write('packages/c/lib/value.dart', 'int value = 2;');
    expect(await repo.selected(['--workspace']), all);
    expect(await repo.selected(), {'.': all['.']});
  });

  test('selects only tests whose own resolution reaches the change', () async {
    await repo.baseline({
      'packages/c/pubspec.yaml': 'name: c\n',
      'packages/c/lib/value.dart': 'int value = 1;',
      'packages/d/pubspec.yaml': 'name: d\n',
      for (final test in ['test/leaf_test.dart', 'packages/d/test/d_test.dart'])
        test: "import 'package:c/value.dart'; void main() {}",
    });
    await repo.write('.dart_tool/hosted/c/lib/value.dart', 'int value = 1;');
    await repo.resolve({'fixture': '.', 'c': 'packages/c'});
    await repo.resolve({'c': 'packages/c'}, at: 'packages/c');
    await repo.resolve({
      'd': 'packages/d',
      'c': '.dart_tool/hosted/c',
    }, at: 'packages/d');
    await repo.write('packages/c/lib/value.dart', 'int value = 2;');
    expect(await repo.selected(['--workspace']), {
      '.': ['test/leaf_test.dart'],
      'packages/c': isEmpty,
      'packages/d': isEmpty,
    });
  });

  // https://github.com/felangel/bloc has several packages named example.
  test('packages can share a name', () async {
    const roots = ['one/example', 'two/example'];
    await repo.baseline({
      for (final root in roots) ...{
        '$root/pubspec.yaml': 'name: example\n',
        '$root/lib/value.dart': 'int value = 1;',
        '$root/test/value_test.dart':
            "import 'package:example/value.dart'; void main() {}",
      },
    });
    for (final root in roots) {
      await repo.resolve({'example': root}, at: root);
    }
    await repo.write('two/example/lib/value.dart', 'int value = 2;');
    expect(await repo.selected(['--workspace']), {
      '.': isEmpty,
      'one/example': isEmpty,
      'two/example': ['test/value_test.dart'],
    });
  });

  test('an unresolved package fails if it has tests, unless ignored', () async {
    await repo.baseline({
      'fixtures/app/pubspec.yaml': 'name: app\n',
      'docs/pubspec.yaml': 'name: docs\n',
      'fixtures/app/test/app_test.dart': 'void main() {}',
    });
    final result = await repo.call([
      'select',
      '--base',
      'baseline',
      '--workspace',
    ]);
    expect(result.exitCode, 65);
    expect(result.stdout, isEmpty);
    expect(result.stderr, contains(p.join('fixtures', 'app')));
    expect(await repo.selected(['--workspace', '--ignore', 'fixtures/**']), {
      '.': isEmpty,
    });
  });
}
