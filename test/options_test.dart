import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  test('--ignore skips the files it names, even sources', () async {
    await repo.write('lib/leaf.dart', 'int value = 2;');
    await repo.write('README.md', 'changed');
    await repo.write('docs/guide.md', 'changed');
    await repo.write('apps/api/main.go', 'package main');
    await repo.expectFull('README.md');
    await repo.expectFull('apps/api/main.go', ['--ignore', '**.md']);
    const ignored = ['--ignore', '**.md', '--ignore', 'apps/{api,web}/**'];
    expect(await repo.selected(ignored), {
      '.': ['test/leaf_test.dart'],
    });
    expect((await repo.plan(ignored))['changed_files'], hasLength(4));
    expect(await repo.selected([...ignored, '--ignore', 'lib/**']), {
      '.': isEmpty,
    });
  });

  test('--full-on wins over imports and --ignore', () async {
    await repo.write('lib/leaf.dart', 'int value = 2;');
    expect(await repo.selected(['--full-on', 'example/**']), {
      '.': ['test/leaf_test.dart'],
    });
    for (final pattern in [
      'lib/leaf.dart',
      'lib/{leaf,other}.dart',
      'lib/**',
    ]) {
      for (final ignore in [
        <String>[],
        ['--ignore', 'lib/**'],
      ]) {
        await repo.expectFull("lib/leaf.dart matches --full-on '$pattern'.", [
          '--full-on',
          'example/**',
          '--full-on',
          pattern,
          ...ignore,
        ]);
      }
    }
  });

  test('patterns match repository paths, not the checkout location', () async {
    await repo.write('README.md', 'changed');
    await repo.expectFull('README.md', ['--ignore', '**/affected*/**']);
  });

  test('usage errors exit 64 without a plan', () async {
    for (final arguments in [
      <String>[],
      ['select'],
      ['select', '--base', 'baseline', '--head', 'HEAD'],
      ['select', '--base', 'baseline', '--', 'dart'],
      ['select', '--base', 'baseline', '--name-first'],
      [
        'run',
        '--base',
        'baseline',
        '--name-first',
        '--timings=t.json',
        '--',
        'dart',
        'test',
      ],
      ['select', '--base', 'baseline', '--experimental-version-cache'],
      for (final (timed, runner) in [(false, 'flutter'), (true, 'dart')])
        [
          'run',
          '--base',
          'baseline',
          '--experimental-version-cache',
          if (timed) '--timings=t.json',
          '--',
          runner,
          'test',
        ],
      ['run', '--base', 'baseline'],
      ['run', '--base', 'baseline', '--jobs', '2', '--', 'dart'],
      for (final jobs in ['0', '-1', 'abc'])
        ['run', '--base', 'baseline', '--workspace', '--jobs', jobs, '--', 'a'],
      for (final option in ['--full-on', '--ignore'])
        for (final pattern in ['lib/[', '/lib/**', './lib/**', 'lib/'])
          ['select', '--base', 'baseline', option, pattern],
    ]) {
      final result = await repo.call(arguments);
      expect(result.exitCode, 64, reason: '$arguments');
      expect(result.stdout, isEmpty);
    }
  });
}
