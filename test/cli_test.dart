import 'dart:convert';
import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

part 'dependency_cases.dart';
part 'explain_cases.dart';
part 'full_on_cases.dart';
part 'ignore_cases.dart';
part 'pub_cache_cases.dart';
part 'relative_uri_cases.dart';
part 'test_dir_cases.dart';
part 'workspace_cases.dart';
part 'workspace_ignore_cases.dart';

final project = Directory.current.path;
late String cli;

class Repo {
  Repo(this.directory);
  final Directory directory;
  String get path => directory.path;

  Future<void> write(String name, String content) async {
    final file = File(p.join(path, name));
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  Future<String> git(List<String> args) async {
    final result = await Process.run('git', args, workingDirectory: path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return (result.stdout as String).trim();
  }

  Future<void> commit() async {
    await git(['add', '.']);
    await git(['commit', '-qm', 'fixture']);
  }

  Future<ProcessResult> call(List<String> args) =>
      Process.run(cli, args, workingDirectory: path);

  Future<Map<String, dynamic>> plan([List<String> extra = const []]) async {
    final result = await call(['select', '--base', 'baseline', ...extra]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  }
}

void main() {
  late Repo repo;
  group('full-on', () => fullOnCases(() => repo));
  group('ignore', () => ignoreCases(() => repo));
  group('workspace', () => workspaceCases(() => repo));
  group('explain', () => explainCases(() => repo));
  group('pub cache', () => pubCacheCases(() => repo));
  group('dependencies', () => dependencyCases(() => repo));
  group('relative URIs', () => relativeUriCases(() => repo));
  group('test dir', () => testDirCases(() => repo));
  setUpAll(() async {
    final build = await Directory.systemTemp.createTemp('affected_tests_cli');
    addTearDown(() => build.delete(recursive: true));
    cli = p.join(build.path, Platform.isWindows ? 'cli.exe' : 'cli');
    final result = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'exe',
      p.join(project, 'bin/affected_tests.dart'),
      '-o',
      cli,
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });
  setUp(() async {
    repo = Repo(await Directory.systemTemp.createTemp('affected tests '));
    await repo.git(['init', '-q']);
    await repo.git(['config', 'user.email', 'fixture@example.invalid']);
    await repo.git(['config', 'user.name', 'Fixture']);
    await repo.write('.gitignore', '.dart_tool/\nignored.dart\n');
    await repo.write(
      'pubspec.yaml',
      'name: fixture\nenvironment:\n  sdk: ^3.8.0\n',
    );
    final config = await loadPackageConfigUri(
      File(p.join(project, '.dart_tool/package_config.json')).uri,
    );
    await repo.write(
      '.dart_tool/package_config.json',
      jsonEncode({
        'configVersion': 2,
        'packages': [
          for (final package in config.packages)
            {
              'name': package.name,
              'rootUri': package.root.toString(),
              'packageUri': package.packageUriRoot.toString(),
              'languageVersion': '3.8',
            },
          {
            'name': 'fixture',
            'rootUri': Directory(repo.path).uri.toString(),
            'packageUri': 'lib/',
            'languageVersion': '3.8',
          },
        ],
      }),
    );
    await repo.write('lib/leaf.dart', 'int value = 1;\n');
    await repo.write('lib/barrel.dart', "export 'leaf.dart';\n");
    await repo.write(
      'test/helper.dart',
      "import 'package:fixture/barrel.dart';\n",
    );
    await repo.write(
      'test/leaf_test.dart',
      "import 'helper.dart';\nvoid main() {}\n",
    );
    await repo.write('test/other_test.dart', 'void main() {}\n');
    await repo.commit();
    await repo.git(['tag', 'baseline']);
  });
  tearDown(() async {
    if (await repo.directory.exists()) {
      await repo.directory.delete(recursive: true);
    }
  });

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
      for (final path in [
        'pubspec.lock',
        'assets/icon.png',
        'test/goldens/image.png',
        'lib/unmapped.dart',
        '../outside',
      ]) {
        final name = path == '../outside' ? 'tool/setup.dart' : path;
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
      result = await repo.call(['select', '--base', 'baseline']);
      expect(result.exitCode, 65);
      expect(result.stderr, contains('lib/leaf.dart'));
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

  test(
    'rejects concurrent Flutter invocations before launching any worker',
    () async {
      final result = await repo.call([
        'run',
        '--base',
        'baseline',
        '--timings',
        '.dart_tool/timings.json',
        '--shards',
        '2',
        '--concurrency',
        '2',
        '--',
        'flutter',
        'test',
        '--no-pub',
      ]);
      expect(result.exitCode, 64, reason: '${result.stderr}');
      expect(result.stderr, contains('Flutter shares build artifacts'));
      expect(result.stderr, isNot(contains('"groups"')));
    },
  );

  test(
    'timed workers retain every file, respect the total budget, and reject stale history',
    () async {
      await repo.write(
        'pubspec.yaml',
        'name: fixture\nenvironment:\n  sdk: ^3.8.0\ndev_dependencies:\n  test: ^1.25.6\n',
      );
      final resolved = await Process.run(Platform.resolvedExecutable, [
        'pub',
        'get',
      ], workingDirectory: repo.path);
      expect(resolved.exitCode, 0, reason: '${resolved.stderr}');
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      for (final name in ['leaf', 'other', 'third']) {
        await repo.write('test/${name}_test.dart', '''
import 'package:test/test.dart';
void main() { test('$name', () async { await Future<void>.delayed(const Duration(milliseconds: 30)); }); }
''');
      }
      final history = File(p.join(repo.path, '.dart_tool/timings.json'));
      Future<ProcessResult> run() => repo.call([
        'run',
        '--base',
        'baseline',
        '--timings',
        '.dart_tool/timings.json',
        '--shards',
        '8',
        '--concurrency',
        '2',
        '--',
        Platform.resolvedExecutable,
        'test',
        '--reporter=expanded',
      ]);
      List<List<dynamic>> groups(ProcessResult result) {
        final line = const LineSplitter()
            .convert(result.stderr as String)
            .firstWhere((line) => line.startsWith('{"groups":'));
        return ((jsonDecode(line) as Map)['groups'] as List)
            .cast<List<dynamic>>();
      }

      final first = await run();
      expect(first.exitCode, 0, reason: '${first.stdout}\n${first.stderr}');
      expect(groups(first), hasLength(2));
      expect(groups(first).expand((group) => group).toList()..sort(), [
        'test/leaf_test.dart',
        'test/other_test.dart',
        'test/third_test.dart',
      ]);
      final data = jsonDecode(await history.readAsString()) as Map;
      expect((data['files'] as Map).keys.toSet(), {
        'test/leaf_test.dart',
        'test/other_test.dart',
        'test/third_test.dart',
      });
      for (final entry in (data['files'] as Map).entries) {
        (entry.value as Map)['duration_ms'] =
            entry.key == 'test/third_test.dart' ? 100000 : 1;
      }
      await history.writeAsString(jsonEncode(data));
      final fresh = await run();
      expect(fresh.exitCode, 0, reason: '${fresh.stdout}\n${fresh.stderr}');
      expect(groups(fresh), [
        ['test/third_test.dart'],
        ['test/leaf_test.dart', 'test/other_test.dart'],
      ]);
      for (final entry in (data['files'] as Map).entries) {
        (entry.value as Map)['observed_at'] = '2000-01-01T00:00:00Z';
      }
      await history.writeAsString(jsonEncode(data));
      final stale = await run();
      expect(stale.exitCode, 0, reason: '${stale.stdout}\n${stale.stderr}');
      expect(groups(stale), groups(first));
      await history.writeAsString('broken cache');
      final broken = await run();
      expect(broken.exitCode, 0, reason: '${broken.stdout}\n${broken.stderr}');
      expect(groups(broken), groups(first));
      await history.writeAsString(jsonEncode(data));
      await repo.write(
        'test/third_test.dart',
        "import 'package:test/test.dart'; void main() { test('disabled', () {}, skip: true); }",
      );
      final skipped = await run();
      expect(
        skipped.exitCode,
        0,
        reason: '${skipped.stdout}\n${skipped.stderr}',
      );
      expect(skipped.stderr, isNot(contains('incomplete timing report')));
      final partial = jsonDecode(await history.readAsString()) as Map;
      expect(
        ((partial['files'] as Map)['test/leaf_test.dart']
            as Map)['duration_ms'],
        greaterThanOrEqualTo(20),
      );
      expect(
        (partial['files'] as Map).containsKey('test/third_test.dart'),
        isFalse,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('timed full plans exit 65 without launching the runner', () async {
    await repo.write('assets/global', 'changed');
    for (final allow in [false, true]) {
      final result = await repo.call([
        'run',
        '--base',
        'baseline',
        '--timings',
        '.dart_tool/timings.json',
        if (allow) '--allow-full',
        '--',
        'dart',
        'test',
      ]);
      expect(result.exitCode, 65, reason: '${result.stderr}');
      expect(result.stderr, contains('without --timings'));
      expect(result.stderr, isNot(contains('"groups"')));
      expect(result.stderr, isNot(contains('(defaults to')));
    }
  });

  test(
    'waits for failed workers and preserves their exit status and history',
    () async {
      final build = await Directory.systemTemp.createTemp(
        'affected tests worker ',
      );
      addTearDown(() => build.delete(recursive: true));
      final source = File(p.join(build.path, 'worker.dart'));
      await source.writeAsString('''
import 'dart:io';
Future<void> main(List<String> args) async {
  if (args.contains('--version')) {
    final flutter = Platform.resolvedExecutable.split(Platform.pathSeparator).last.startsWith('flutter');
    if (flutter && !args.contains('--machine')) exit(42);
    print(flutter ? '{"frameworkRevision":"fixture","flutterRoot":"/fake/sdk"}' : 'fixture');
    return;
  }
  File('.dart_tool/' + args.last.split('/').last + '.args').writeAsStringSync(args.join('\\n'));
  if (args.last.contains('leaf') && !args.contains('--no-failure')) exit(23);
  await Future<void>.delayed(const Duration(milliseconds: 100));
  File('.dart_tool/finished').writeAsStringSync('done');
}
''');
      final runner = p.join(
        build.path,
        Platform.isWindows ? 'dart.exe' : 'dart',
      );
      final compiled = await Process.run(Platform.resolvedExecutable, [
        'compile',
        'exe',
        '--packages=${p.join(project, '.dart_tool/package_config.json')}',
        source.path,
        '-o',
        runner,
      ]);
      expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
      await repo.write('test/leaf_test.dart', 'void main() { print(1); }');
      await repo.write('test/other_test.dart', 'void main() { print(1); }');
      final history = File(p.join(repo.path, '.dart_tool/timings.json'));
      await history.writeAsString('existing history');
      final result = await repo.call([
        'run',
        '--base',
        'baseline',
        '--timings',
        '.dart_tool/timings.json',
        '--shards',
        '8',
        '--concurrency',
        '3',
        '--',
        runner,
        'test',
      ]);
      expect(result.exitCode, 23, reason: '${result.stdout}\n${result.stderr}');
      expect(await history.readAsString(), 'existing history');
      expect(
        File(p.join(repo.path, '.dart_tool/finished')).existsSync(),
        isTrue,
      );
      expect(
        await File(
          p.join(repo.path, '.dart_tool/leaf_test.dart.args'),
        ).readAsString(),
        contains('--concurrency=2'),
      );
      expect(
        await File(
          p.join(repo.path, '.dart_tool/other_test.dart.args'),
        ).readAsString(),
        contains('--concurrency=1'),
      );
      final incomplete = await repo.call([
        'run',
        '--base',
        'baseline',
        '--timings',
        '.dart_tool/timings.json',
        '--shards',
        '2',
        '--concurrency',
        '2',
        '--',
        runner,
        'test',
        '--no-failure',
      ]);
      expect(incomplete.exitCode, 0, reason: '${incomplete.stderr}');
      expect(incomplete.stderr, contains('incomplete timing report'));
      expect(await history.readAsString(), 'existing history');
      final flutter = p.join(
        build.path,
        Platform.isWindows ? 'flutter.exe' : 'flutter',
      );
      await File(runner).copy(flutter);
      final stableVersion = await repo.call([
        'run',
        '--base',
        'baseline',
        '--timings',
        '.dart_tool/timings.json',
        '--',
        flutter,
        'test',
        '--no-failure',
      ]);
      expect(stableVersion.exitCode, 0, reason: '${stableVersion.stderr}');
    },
  );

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
