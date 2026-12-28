import 'dart:io';

import 'package:path/path.dart' as p;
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

  test('--name-first changes only the order of selected arguments', () async {
    const all = 'test/all_test.dart';
    const html = 'test/customer/html_document_test.dart';
    const partial = 'test/html_doc_test.dart';
    const short = 'test/html_test.dart';
    const uri = 'test/src/core/networking/instance_uri_test.dart';
    const files = [all, html, partial, short, uri];
    await repo.baseline({
      'lib/html_document_decoder.dart': 'class Decoder {}',
      'lib/instance_uri.dart': 'class InstanceUri {}',
      for (final file in files)
        file:
            "import 'package:fixture/html_document_decoder.dart';\n"
            "import 'package:fixture/instance_uri.dart';\nvoid main() {}",
    });
    await repo.write('lib/html_document_decoder.dart', 'class DecoderV2 {}');
    await repo.write('lib/instance_uri.dart', 'class InstanceUriV2 {}');
    final command = [...await repo.recorder(), 'literal'];
    final normal = await run(command);
    final prioritized = await run(command, ['--name-first']);
    expect(normal.exitCode, 0, reason: '${normal.stderr}');
    expect(prioritized.exitCode, 0, reason: '${prioritized.stderr}');
    expect(prioritized.stderr, normal.stderr);
    expect(await repo.runs(), [
      ['.', 'literal', ...files],
      ['.', 'literal', html, short, uri, all, partial],
    ]);
  });

  test('a full plan runs the command as given unless disabled', () async {
    final command = [...await repo.recorder(), 'literal'];
    await repo.write('assets/data', 'changed');
    await repo.write('lib/leaf.dart', 'class Changed {}');
    final rejected = await run(command, ['--no-allow-full']);
    expect(rejected.exitCode, 65);
    expect(rejected.stderr, contains('blocked by --no-allow-full'));
    expect(await repo.runs(), isEmpty);
    expect((await run(command)).exitCode, 0);
    expect((await run(command, ['--name-first'])).exitCode, 0);
    expect(await repo.runs(), [
      ['.', 'literal'],
      ['.', 'literal'],
    ]);
  });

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

  test('--jobs overlaps packages, groups output, keeps exit order', () async {
    const names = ['a', 'b'];
    await repo.baseline({
      for (final name in names) ...{
        'packages/$name/pubspec.yaml': 'name: $name\n',
        'packages/$name/test/value_test.dart': 'void main() {}',
      },
    });
    await repo.resolve({'fixture': '.', 'a': 'packages/a', 'b': 'packages/b'});
    await repo.write('.dart_tool/meet.dart', r"""
import 'dart:io';
Future<void> main() async {
  final name = Directory.current.uri.pathSegments.lastWhere((s) => s != '');
  print('$name starts');
  await stdout.flush();
  File.fromUri(Platform.script.resolve(name)).createSync();
  final other = File.fromUri(Platform.script.resolve(name == 'a' ? 'b' : 'a'));
  final watch = Stopwatch()..start();
  while (!other.existsSync()) {
    if (watch.elapsed > const Duration(seconds: 20)) exit(9);
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  if (name == 'a') await Future<void>.delayed(const Duration(seconds: 1));
  print('$name ends');
  exitCode = name == 'a' ? 3 : 4;
}
""");
    for (final name in names) {
      await repo.write('packages/$name/test/value_test.dart', '//');
    }
    final result = await run(
      [
        Platform.resolvedExecutable,
        p.join(repo.path, '.dart_tool', 'meet.dart'),
      ],
      ['--workspace', '--jobs', '2'],
    );
    expect(result.exitCode, 3, reason: '${result.stderr}');
    for (final name in names) {
      expect(result.stdout, matches('$name starts\r?\n$name ends\r?\n'));
    }
  });
}
