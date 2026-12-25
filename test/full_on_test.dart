import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  test(
    'a matching mapped source turns a selected plan into a full plan',
    () async {
      await repo.write('lib/leaf.dart', 'int value = 2;\n');
      final selected = await repo.plan();
      expect(selected['mode'], 'selected');
      expect(selected['tests'], ['test/leaf_test.dart']);
      expect(await repo.plan(['--full-on', 'example/**']), selected);
      for (final pattern in [
        'lib/leaf.dart',
        'lib/{leaf,other}.dart',
        'lib/**/leaf.dart',
        'lib{,/src}/leaf.dart',
        r'{lib/leaf.dart,assets/foo\,/bar}',
        'lib/[!/./]eaf.dart',
      ]) {
        expect(
          await repo.plan(['--full-on', 'example/**', '--full-on', pattern]),
          {
            ...selected,
            'mode': 'full',
            'reason': "lib/leaf.dart matches --full-on '$pattern'.",
            'tests': ['test/leaf_test.dart', 'test/other_test.dart'],
          },
        );
      }
    },
  );

  test('both rename paths and deleted paths can match', () async {
    await repo.git(['mv', 'lib/leaf.dart', 'lib/renamed.dart']);
    for (final path in ['lib/leaf.dart', 'lib/renamed.dart']) {
      final plan = await repo.plan(['--full-on', path]);
      expect(plan['mode'], 'full');
      expect(plan['reason'], "$path matches --full-on '$path'.");
      expect(plan['changed_files'], ['lib/leaf.dart', 'lib/renamed.dart']);
    }
    await repo.git(['reset', '--hard', 'baseline']);
    await File(p.join(repo.path, 'lib/leaf.dart')).delete();
    final plan = await repo.plan(['--full-on', 'lib/leaf.dart']);
    expect(plan['mode'], 'full');
    expect(plan['reason'], "lib/leaf.dart matches --full-on 'lib/leaf.dart'.");
  });

  test('a matching run still requires --allow-full', () async {
    await repo.write('lib/leaf.dart', 'int value = 2;\n');
    final recorder = File(p.join(repo.path, '.dart_tool', 'print.dart'));
    await recorder.writeAsString(
      'void main(List<String> args) => print(args);',
    );
    Future<ProcessResult> run([List<String> extra = const []]) => repo.call([
      'run',
      '--base',
      'baseline',
      '--full-on',
      'lib/leaf.dart',
      ...extra,
      '--',
      Platform.resolvedExecutable,
      recorder.path,
      'literal',
    ]);
    final gated = await run();
    expect(gated.exitCode, 65);
    expect(gated.stdout, isEmpty);
    expect(gated.stderr, contains('requires --allow-full'));
    final allowed = await run(['--allow-full']);
    expect(allowed.exitCode, 0, reason: '${allowed.stderr}');
    expect((allowed.stdout as String).trim(), '[literal]');
  });

  test('a match does not bypass source validation', () async {
    await repo.write('lib/leaf.dart', 'int value = ;');
    final result = await repo.call([
      'select',
      '--base',
      'baseline',
      '--full-on',
      '**',
    ]);
    expect(result.exitCode, 65);
    expect(result.stdout, isEmpty);
    expect(result.stderr, contains('Cannot parse lib/leaf.dart'));
  });

  test('invalid patterns exit 64 without a plan', () async {
    for (final pattern in [
      '',
      'lib/[',
      'lib/{leaf}.dart',
      '{lib,}/*.dart',
      '/lib/**',
      r'\/lib/**',
      r'lib\/',
      r'\./lib/**',
      './lib/**',
      '../lib/**',
      'lib//leaf.dart',
      'lib/',
      '{./lib,test}/**',
      '{test,{/lib,example}}/**',
      '{lib/[}],./test}/**',
    ]) {
      for (final option in ['--full-on', '--ignore']) {
        final result = await repo.call([
          'select',
          '--base',
          'baseline',
          option,
          pattern,
        ]);
        expect(result.exitCode, 64, reason: '$option $pattern');
        expect(result.stdout, isEmpty);
        expect(result.stderr, contains("Invalid $option '$pattern'"));
      }
    }
  });
}
