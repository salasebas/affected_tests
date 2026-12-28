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
    'runs slower files first with native concurrency and rejects stale history',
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
import 'dart:io';
import 'package:test/test.dart';
void main() { test('$name', () async { File('.dart_tool/order').writeAsStringSync('$name,', mode: FileMode.append); await Future<void>.delayed(const Duration(milliseconds: 30)); }); }
''');
      }
      final history = File(p.join(repo.path, '.dart_tool/timings.json'));
      Future<ProcessResult> run() => repo.call([
        'run',
        '--base',
        'baseline',
        '--timings',
        '.dart_tool/timings.json',
        '--',
        Platform.resolvedExecutable,
        'test',
        '--reporter=expanded',
        '--concurrency=1',
      ]);
      final order = File(p.join(repo.path, '.dart_tool/order'));
      Future<void> checkOrder(String expected) async {
        await order.writeAsString('');
        final result = await run();
        expect(result.exitCode, 0, reason: '$result');
        expect(await order.readAsString(), expected);
      }

      const alphabetical = 'leaf,other,third,';
      await checkOrder(alphabetical);
      expect(
        await history.readAsString(),
        isNot(contains('--reporter=expanded')),
      );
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
      await checkOrder('third,leaf,other,');
      for (final entry in (data['files'] as Map).entries) {
        (entry.value as Map)['observed_at'] = '2000-01-01T00:00:00Z';
      }
      await history.writeAsString(jsonEncode(data));
      await checkOrder(alphabetical);
      await history.writeAsString('broken cache');
      await checkOrder(alphabetical);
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
      expect(result.stderr, isNot(contains('(defaults to')));
    }
  });

  test('preserves runner failures and history on incomplete reports', () async {
    final build = await Directory.systemTemp.createTemp(
      'affected tests worker ',
    );
    addTearDown(() => build.delete(recursive: true));
    final source = File(p.join(build.path, 'worker.dart'));
    await source.writeAsString(r'''
import 'dart:io';
Future<void> main(List<String> args) async {
  final value = Platform.environment['FLUTTER_SUPPRESS_ANALYTICS'];
  File('.dart_tool/runner.log').writeAsStringSync(
    '${args.first} $value\n',
    mode: FileMode.append,
  );
  if (args.contains('--version')) {
    final flutter = Platform.resolvedExecutable.split(Platform.pathSeparator).last.startsWith('flutter');
    if (flutter && !args.contains('--machine')) exit(42);
    print(flutter ? '{"frameworkRevision":"fixture","flutterRoot":"/fake/sdk"}' : 'fixture');
    return;
  }
  if (!args.contains('--no-failure')) {
    if (args.contains('--concurrency=3') && args.contains('test/leaf_test.dart') && args.contains('test/other_test.dart')) exit(23);
    exit(42);
  }
}
''');
    final runner = p.join(build.path, Platform.isWindows ? 'dart.exe' : 'dart');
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
    final log = File(p.join(repo.path, '.dart_tool/runner.log'));
    Future<ProcessResult> run(String executable, String option) async {
      await log.writeAsString('');
      return repo.call(
        [
          'run',
          '--base',
          'baseline',
          '--timings',
          '.dart_tool/timings.json',
          '--',
          executable,
          'test',
          option,
        ],
        environment: {'FLUTTER_SUPPRESS_ANALYTICS': 'false'},
      );
    }

    final result = await run(runner, '--concurrency=3');
    expect(result.exitCode, 23, reason: '${result.stdout}\n${result.stderr}');
    expect(await history.readAsString(), 'existing history');
    final incomplete = await run(runner, '--no-failure');
    expect(incomplete.exitCode, 0, reason: '${incomplete.stderr}');
    expect(incomplete.stderr, contains('incomplete timing report'));
    expect(await log.readAsLines(), ['--version false', 'test false']);
    expect(await history.readAsString(), 'existing history');
    final flutter = p.join(
      build.path,
      Platform.isWindows ? 'flutter.exe' : 'flutter',
    );
    await File(runner).copy(flutter);
    final stableVersion = await run(flutter, '--no-failure');
    expect(stableVersion.exitCode, 0, reason: '${stableVersion.stderr}');
    expect(await log.readAsLines(), ['--version true', 'test false']);
  });
}
