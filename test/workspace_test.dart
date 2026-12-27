import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  Future<void> pubGet(String root, {String? pubCache}) async {
    final result = await Process.run(
      Platform.resolvedExecutable,
      ['pub', 'get', '--offline'],
      workingDirectory: p.join(repo.path, root),
      environment: {'PUB_CACHE': ?pubCache},
    );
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
  const isolated = ['--root', 'packages/b', '--isolated-packages'];

  test('only skips an independent package with explicit isolation', () async {
    await repo.write('packages/b/lib/value.dart', 'int value = 1;');
    await repo.git(['mv', 'pubspec.yaml', 'packages/b/pubspec.yaml']);
    await repo.baseline({
      'packages/b/pubspec.yaml': 'name: b\n',
      'packages/b/test/value_test.dart':
          "import '../lib/value.dart'; void main() {}",
      'packages/c/pubspec.yaml': 'name: c\n',
      'packages/c/lib/value.dart': 'int value = 1;',
      'packages/c/CHANGELOG.md': 'First release',
    });
    await repo.write('packages/c/CHANGELOG.md', 'Next release');
    await repo.write('packages/c/pubspec.yaml', 'name: c\nversion: 1.0.0\n');
    await repo.git([
      'mv',
      'packages/c/lib/value.dart',
      'packages/c/lib/new.dart',
    ]);
    // Pub discards a cached resolution if a local dependency disappears.
    // https://github.com/dart-lang/pub/blob/6e13d03a741ea3242dda7e7a3d25ad5acbbeae9e/lib/src/entrypoint.dart#L1250-L1272
    await repo.resolve({
      'b': 'packages/b',
      'c': 'packages/old_c',
    }, at: 'packages/b');
    await repo.expectFull('packages/c/', isolated);

    await repo.resolve({'b': 'packages/b'}, at: 'packages/b');
    await repo.expectFull('packages/c/', ['--root', 'packages/b']);
    final plan = await repo.plan(isolated);
    expect(plan['mode'], 'selected');
    expect(plan['isolated_files'], plan['changed_files']);
    expect(testsByRoot(plan), {'packages/b': isEmpty});
    for (final name in ['value', 'new']) {
      await repo.expectFull('--full-on', [
        ...isolated,
        '--full-on',
        'packages/c/lib/$name.dart',
      ]);
    }
    await repo.write('packages/b/lib/value.dart', 'int value = 2;');
    expect(await repo.selected(isolated), {'packages/b': all['packages/b']});

    await repo.resolve({'c': 'packages/c'}, at: 'packages/c');
    const workspace = ['--workspace', '--isolated-packages'];
    expect(await repo.selected(workspace), {
      'packages/b': all['packages/b'],
      'packages/c': isEmpty,
    });
    await repo.write('packages/c/test/cart_spec.dart', 'void main() {}');
    await repo.expectFull('packages/c/', workspace);
  });

  // https://github.com/fluttercandies/fjs/blob/dda7f8f2d293a8930d26f0979cc6a6897bec5f42/tool/check_minimum_flutter_compatibility.sh#L60-L105
  // https://github.com/OpenFlutter/fluwx/blob/c2eac94b6e4ca22e374cd5e6a0539be24e08b52c/packages/fluwx_no_pay/lib/src
  // https://github.com/OpenFlutter/fluwx/blob/c2eac94b6e4ca22e374cd5e6a0539be24e08b52c/packages/fluwx_no_pay/example/lib/main.dart
  for (final suffix in ['', 'lib/src', 'lib/src/value.dart']) {
    final link = p.join('packages/linked', suffix);
    test('isolation keeps changes to a dependency linked at $link', () async {
      const file = 'packages/c/lib/src/value.dart';
      const unrelated = 'packages/d/lib/value.dart';
      const manifest = 'name: c\n$environment';
      await repo.write(file, 'int value = 1;');
      final target = p.join(repo.path, 'packages/c', suffix);
      await Link(p.join(repo.path, link)).create(target, recursive: true);
      await repo.baseline({
        'packages/b/pubspec.yaml':
            'name: b\n${environment}dependencies:\n  c:\n    path: ../linked\n',
        'packages/b/test/value_test.dart':
            "import 'package:c/src/value.dart'; void main() {}",
        'packages/c/pubspec.yaml': manifest,
        'packages/d/pubspec.yaml': 'name: d\n',
        if (suffix.isNotEmpty) 'packages/linked/pubspec.yaml': manifest,
        '.gitignore': '.dart_tool/\npubspec.lock\n',
      });
      await pubGet('packages/b');
      await repo.write(file, 'int value = 2;');
      await repo.write(unrelated, 'int value = 3;');
      final plan = await repo.plan(isolated);
      expect(testsByRoot(plan), {'packages/b': all['packages/b']});
      expect(plan['reason'], contains(file));
      expect(plan['isolated_files'], [unrelated]);
    }, testOn: '!windows');
  }

  // https://github.com/shiguredo/sora-flutter-sdk/blob/35aa8f711cca3d10ac8cc0fd5e6d25d339d29bf4/sora_sdk/pubspec.yaml
  // https://github.com/shiguredo/sora-flutter-sdk/blob/35aa8f711cca3d10ac8cc0fd5e6d25d339d29bf4/e2e_test_app/pubspec.yaml#L29-L30
  test('isolation keeps the target of a linked dependency manifest', () async {
    const file = 'packages/c/pubspec.yaml';
    const manifest = 'name: c\n$environment';
    await repo.git(['rm', 'pubspec.yaml']);
    await Link(
      p.join(repo.path, 'packages/linked/pubspec.yaml'),
    ).create('../c/pubspec.yaml', recursive: true);
    await repo.baseline({
      '.gitignore': '.dart_tool/\npubspec.lock\n',
      'packages/b/pubspec.yaml':
          'name: b\n${environment}dependencies:\n  c:\n    path: ../linked\n',
      'packages/b/test/value_test.dart': 'void main() {}',
      file: manifest,
    });
    await repo.write(file, '${manifest}version: 1.0.0\n');
    await Future.wait(['packages/b', 'packages/c'].map(pubGet));
    await repo.expectFull(file, ['--workspace', '--isolated-packages']);
  }, testOn: '!windows');

  // https://dart.dev/tools/pub/dependencies#path-packages
  // https://github.com/alifarahani1998/flutter-vpn-v2ray/blob/82edcb1abeb974a109ce27560d3a3f80a1ec191c/pubspec.lock#L198-L204
  for (final isolate in [false, true]) {
    final scenario = isolate ? 'with package isolation' : 'with a local alias';
    test('follows a link in an external path dependency $scenario', () async {
      const file = 'packages/c/lib/value.dart';
      final temp = await Directory.systemTemp.createTemp('outside_');
      addTearDown(() => temp.delete(recursive: true));
      final cache = p.join(temp.path, 'pub-cache');
      final outside = Repo(
        Directory(p.join(isolate ? temp.path : cache, 'outside')),
      );
      await outside.write('pubspec.yaml', 'name: outside\n$environment');
      await outside.write('lib/shared.dart', "export 'linked.dart';");
      final target = p.join(repo.path, file);
      await Link(p.join(outside.path, 'lib/linked.dart')).create(target);
      if (!isolate) {
        await Link(
          p.join(repo.path, 'packages/b/lib/alias.dart'),
        ).create(target, recursive: true);
      }
      await repo.git(['rm', 'pubspec.yaml']);
      await repo.baseline({
        '.gitignore': '.dart_tool/\npubspec.lock\n',
        'packages/b/pubspec.yaml':
            'name: b\n${environment}dependencies:\n  outside:\n    path: ${outside.path}\n',
        'packages/b/test/value_test.dart':
            "import 'package:outside/shared.dart'; "
            "void main() { if (value != 1) throw StateError('value'); }",
        if (!isolate)
          'packages/b/test/alias_test.dart':
              "import '../lib/alias.dart'; void main() {}",
        'packages/c/pubspec.yaml': 'name: c\n$environment',
        file: 'int value = 1;',
      });
      await Future.wait([
        for (final root in ['packages/b', 'packages/c'])
          pubGet(root, pubCache: cache),
      ]);
      await repo.write(file, 'int value = 2;');
      final flags = ['--workspace', if (isolate) '--isolated-packages'];
      final plan = await repo.plan(flags);
      expect(testsByRoot(plan)['packages/b'], contains('test/value_test.dart'));
      expect(plan['isolated_files'], isNull);

      if (isolate) {
        await repo.reset();
        await repo.git(['mv', file, 'packages/c/lib/renamed.dart']);
        final renamed = await repo.plan(flags);
        expect(testsByRoot(renamed)['packages/b'], all['packages/b']);
        expect(renamed['mode'], 'full');
        expect(renamed['reason'], contains('Unresolved import'));
      }
    }, testOn: '!windows');
  }

  // https://github.com/SimpleSoftwareOrg/ai_rules_dart/blob/72e962bf54cf7a76682b00830affdfb46a4de878/dart/private/tools/fix_runner_test.dart#L150-L175
  test('isolation keeps changes to a link behind a staged source', () async {
    const file = 'packages/c/lib/value.dart';
    final link = Link(p.join(repo.path, file));
    await link.create(p.join(repo.path, 'lib/leaf.dart'), recursive: true);
    await Link(
      p.join(repo.path, 'packages/b/lib/value.dart'),
    ).create(link.path, recursive: true);
    await repo.baseline({
      'packages/b/pubspec.yaml': 'name: b\n',
      'packages/b/test/value_test.dart':
          "import '../lib/value.dart'; void main() {}",
      'packages/c/pubspec.yaml': 'name: c\n',
      'lib/other.dart': 'int value = 2;',
    });
    await repo.resolve({'b': 'packages/b'}, at: 'packages/b');
    await link.update(p.join(repo.path, 'lib/other.dart'));
    await repo.expectFull(file, isolated);

    await link.delete();
    await repo.write(file, 'int value = 3;');
    await repo.expectFull(file, isolated);
  }, testOn: '!windows');

  test('keeps runtime examples, shared inputs and assets in scope', () async {
    await repo.baseline({
      ...sources,
      for (final name in ['b', 'c']) ...{
        'packages/$name/pubspec.yaml': 'name: $name\n',
        'packages/$name/example/pubspec.yaml': 'name: example\n',
        'packages/$name/example/lib/main.dart': 'void main() {}',
      },
    });
    await repo.resolve({'fixture': '.', 'b': 'packages/b', 'c': 'packages/c'});
    await repo.write(
      'packages/c/example/lib/main.dart',
      'void main() => print(1);',
    );
    expect(await repo.selected(isolated), {'packages/b': isEmpty});
    for (final path in [
      'packages/b/example/lib/main.dart',
      'packages/c/example/assets/icon.png',
      'packages/c/example/pubspec.yaml',
      'packages/c/CHANGELOG.md',
      'pubspec.yaml',
    ]) {
      await repo.write(path, 'changed');
      await repo.expectFull(path, isolated);
      await repo.reset();
    }
    await repo.write('packages/c/lib/value.dart', 'int value = 2;');
    expect(await repo.selected(isolated), {'packages/b': all['packages/b']});

    await repo.baseline({
      'packages/b/test/value_test.dart':
          "import '../../c/example/lib/main.dart'; void main() {}",
    });
    await repo.write(
      'packages/c/example/lib/main.dart',
      'void main() => print(2);',
    );
    await repo.expectFull('packages/c/example/lib/main.dart', isolated);
  });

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

    await repo.write('packages/d/pubspec.yaml', manifest('d'));
    await repo.write('packages/d/test/new_test.dart', 'void main() {}');
    await pubGet('packages/d');
    expect(testsByRoot(await repo.plan(['--workspace'])), {
      ...all,
      '.': ['test/leaf_test.dart', 'test/other_test.dart'],
      'packages/d': ['test/new_test.dart'],
    });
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
