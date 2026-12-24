import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  Future<void> resolve({
    required String at,
    required String? source,
    String ignored = '.dart_tool/\n.pub-cache/\n',
  }) async {
    await repo.write('.gitignore', ignored);
    await repo.write('$at/pubspec.yaml', 'name: cached\n');
    await repo.write('$at/lib/cached.dart', 'int cached = 1;\n');
    final configFile = File(
      p.join(repo.path, '.dart_tool/package_config.json'),
    );
    final config =
        jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
    final root = await Directory(p.join(repo.path, at)).resolveSymbolicLinks();
    config['packages'] = [
      for (final package in config['packages'] as List)
        if ((package as Map)['name'] != 'cached') package,
      {
        'name': 'cached',
        'rootUri': Directory(root).uri.toString(),
        'packageUri': 'lib/',
        'languageVersion': '3.8',
      },
    ];
    await configFile.writeAsString(jsonEncode(config));
    await repo.write(
      'pubspec.lock',
      source == null
          ? 'packages: {}\n'
          : 'packages:\n  cached:\n    source: $source\n',
    );
    await repo.write(
      'lib/leaf.dart',
      "import 'package:cached/cached.dart';\nint value = cached;\n",
    );
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
  }

  Future<void> editLeaf() => repo.write(
    'lib/leaf.dart',
    "import 'package:cached/cached.dart';\nint value = cached + 1;\n",
  );

  const hosted = '.pub-cache/hosted/pub.dev/cached-1.0.0';

  test(
    'hosted and git packages inside the repository are boundaries',
    () async {
      for (final (at, source) in [
        (hosted, 'hosted'),
        ('.pub-cache/git/cached-0123456789abcdef', 'git'),
      ]) {
        await resolve(at: at, source: source);
        await editLeaf();
        final plan = await repo.plan();
        expect(plan['mode'], 'selected', reason: '$source: ${plan['reason']}');
        expect(plan['tests'], ['test/leaf_test.dart'], reason: source);
      }
    },
  );

  test(
    'packages the lockfile does not place in the cache stay local',
    () async {
      for (final source in ['path', 'sdk', null]) {
        await resolve(at: 'packages/cached', source: source);
        await editLeaf();
        final plan = await repo.plan();
        expect(plan['mode'], 'full', reason: '$source');
        expect(plan['reason'], contains('local dependency'), reason: '$source');
      }
      await resolve(at: hosted, source: 'hosted');
      await repo.git(['rm', '-q', 'pubspec.lock']);
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await editLeaf();
      final plan = await repo.plan();
      expect(plan['mode'], 'full');
      expect(plan['reason'], 'Unsupported local dependency: cached.');
    },
  );

  test('a local package behind a symbolic link stays local', () async {
    await resolve(at: 'packages/cached', source: null);
    final links = await Directory.systemTemp.createTemp('checkout_link');
    addTearDown(() => links.delete(recursive: true));
    final link = Link(p.join(links.path, 'repo'));
    await link.create(await repo.directory.resolveSymbolicLinks());
    final configFile = File(
      p.join(repo.path, '.dart_tool/package_config.json'),
    );
    final config =
        jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
    (config['packages'] as List).cast<Map<String, dynamic>>().singleWhere(
      (package) => package['name'] == 'cached',
    )['rootUri'] = Directory(
      p.join(link.path, 'packages/cached'),
    ).uri.toString();
    await configFile.writeAsString(jsonEncode(config));
    await editLeaf();
    final plan = await repo.plan();
    expect(plan['mode'], 'full');
    expect(plan['reason'], 'Unsupported local dependency: cached.');
  }, skip: Platform.isWindows ? 'Links need extra privileges.' : false);

  test(
    'a cached library behind a symbolic link requires a full plan',
    () async {
      await resolve(at: hosted, source: 'hosted');
      await repo.write('lib/shared.dart', 'int shared = 1;\n');
      await repo.write(
        'test/other_test.dart',
        "import 'package:cached/cached.dart';\nvoid main() {}\n",
      );
      await repo.write(
        'test/shared_test.dart',
        "import 'package:fixture/shared.dart';\nvoid main() {}\n",
      );
      await repo.write(
        '$hosted/lib/cached.dart',
        "export 'src/linked.dart';\n",
      );
      await Directory(p.join(repo.path, hosted, 'lib/src')).create();
      await Link(
        p.join(repo.path, hosted, 'lib/src/linked.dart'),
      ).create(p.join(repo.path, 'lib/shared.dart'));
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('lib/shared.dart', 'int shared = 2;\n');
      final plan = await repo.plan();
      expect(plan['mode'], 'full');
      expect(
        plan['reason'],
        'Unsupported symbolic link in dependency: cached.',
      );
    },
    skip: Platform.isWindows ? 'Links need extra privileges.' : false,
  );

  test('a tracked change inside the cache requires a full plan', () async {
    await resolve(at: hosted, source: 'hosted', ignored: '.dart_tool/\n');
    await repo.write('$hosted/lib/cached.dart', 'int cached = 2;\n');
    final plan = await repo.plan();
    expect(plan['mode'], 'full');
    expect(plan['reason'], contains('$hosted/lib/cached.dart'));
    expect(plan['tests'], ['test/leaf_test.dart', 'test/other_test.dart']);
  });

  test('a cache under lib/ or test/ requires a full plan', () async {
    for (final directory in ['lib', 'test']) {
      final at = '$directory/$hosted';
      await resolve(at: at, source: 'hosted', ignored: '.dart_tool/\n');
      await repo.write(
        '$at/test/cached_test.dart',
        "import '../lib/cached.dart';\nvoid main() {}\n",
      );
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('$at/lib/cached.dart', 'int cached = 2;\n');
      final plan = await repo.plan();
      expect(plan['mode'], 'full', reason: directory);
      expect(plan['reason'], 'Unsupported local dependency: cached.');
      await repo.git(['rm', '-rfq', at]);
    }
  });

  test(
    'a cache above --root is protected and a package around it stays local',
    () async {
      await resolve(at: hosted, source: 'hosted', ignored: '.dart_tool/\n');
      final root = p.join(repo.path, 'app');
      await Directory(root).create();
      for (final name in ['lib', 'test', '.dart_tool']) {
        await Directory(p.join(repo.path, name)).rename(p.join(root, name));
      }
      for (final name in ['pubspec.yaml', 'pubspec.lock']) {
        await File(p.join(repo.path, name)).rename(p.join(root, name));
      }
      final configFile = File(p.join(root, '.dart_tool/package_config.json'));
      final config =
          jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
      (config['packages'] as List).cast<Map<String, dynamic>>().singleWhere(
        (package) => package['name'] == 'fixture',
      )['rootUri'] = Directory(
        root,
      ).uri.toString();
      await configFile.writeAsString(jsonEncode(config));
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.write('$hosted/lib/cached.dart', 'int cached = 2;\n');
      expect((await repo.plan(['--root', root]))['mode'], 'full');
      final result = await repo.call([
        'select',
        '--base',
        'baseline',
        '--root',
        root,
        '--ignore',
        '.pub-cache/**',
      ]);
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('protected input'));

      await repo.git(['mv', '$hosted/lib', 'lib']);
      await repo.git(['mv', '$hosted/pubspec.yaml', 'pubspec.yaml']);
      (config['packages'] as List).cast<Map<String, dynamic>>().singleWhere(
        (package) => package['name'] == 'cached',
      )['rootUri'] = Directory(
        await repo.directory.resolveSymbolicLinks(),
      ).uri.toString();
      await configFile.writeAsString(jsonEncode(config));
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      for (final (changed, ignored) in [
        ('app/lib/leaf.dart', 'docs/**'),
        ('lib/cached.dart', 'lib/**'),
      ]) {
        await repo.write(changed, 'int cached = 3;\n');
        final plan = await repo.plan(['--root', root, '--ignore', ignored]);
        expect(plan['mode'], 'full', reason: changed);
        expect(plan['reason'], 'Unsupported local dependency: cached.');
        await repo.git(['reset', '-q', '--hard', 'baseline']);
      }
    },
  );
}
