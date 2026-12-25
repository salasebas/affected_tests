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
}
