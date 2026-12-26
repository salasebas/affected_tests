import 'dart:io';

import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  Future<ProcessResult> run(
    List<String> command, [
    List<String> options = const [],
  ]) => repo.call(['run', '--base', 'baseline', ...options, '--', ...command]);

  test('launches nothing when no test is affected', () async {
    final result = await run(['a-command-that-does-not-exist']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stderr, contains('"mode":"selected"'));
  });

  test(
    'adds the selected files to the command and returns its status',
    () async {
      final command = [
        ...await repo.recorder(exitCode: 23),
        'one argument',
        r'$(echo unsafe)',
      ];
      await repo.write('test/a space_test.dart', 'void main() {}');
      expect((await run(command)).exitCode, 23);
      expect(await repo.runs(), [
        ['.', 'one argument', r'$(echo unsafe)', 'test/a space_test.dart'],
      ]);
    },
  );

  test(
    'a full plan runs the command as given, only with --allow-full',
    () async {
      final command = [...await repo.recorder(), 'literal'];
      await repo.write('assets/data', 'changed');
      final rejected = await run(command);
      expect(rejected.exitCode, 65);
      expect(rejected.stderr, contains('requires --allow-full'));
      expect(await repo.runs(), isEmpty);
      expect((await run(command, ['--allow-full'])).exitCode, 0);
      expect(await repo.runs(), [
        ['.', 'literal'],
      ]);
    },
  );

  test('--workspace runs each package and keeps the first failure', () async {
    await repo.baseline({
      for (final name in ['a package', 'b']) ...{
        'packages/$name/pubspec.yaml': 'name: $name\n',
        'packages/$name/test/value_test.dart': 'void main() {}',
      },
      'packages/custom/pubspec.yaml': 'name: custom\n',
      'packages/custom/dart_test.yaml': 'filename: "*_spec.dart"',
      'packages/custom/test/cart_spec.dart': 'void main() {}',
      'packages/no_tests/pubspec.yaml': 'name: no_tests\n',
    });
    await repo.resolve({
      'fixture': '.',
      'a': 'packages/a package',
      'b': 'packages/b',
      'custom': 'packages/custom',
      'no_tests': 'packages/no_tests',
    });
    final command = await repo.recorder(exitCode: 7);
    await repo.write('packages/b/test/value_test.dart', 'void main() {} //');
    expect((await run(command, ['--workspace'])).exitCode, 7);
    expect(await repo.runs(), [
      ['packages/b', 'test/value_test.dart'],
    ]);
    await repo.write('shared.yaml', 'changed');
    expect((await run(command, ['--workspace', '--allow-full'])).exitCode, 7);
    expect((await repo.runs()).skip(1), [
      ['.'],
      ['packages/a package'],
      ['packages/b'],
      ['packages/custom'],
    ]);
  });
}
