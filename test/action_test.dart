import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  late String kernel;
  late String extensionsKernel;
  setUpAll(() async {
    final temp = await Directory.systemTemp.createTemp('affected action ');
    addTearDown(() => temp.delete(recursive: true));
    Future<String> compile(String name) async {
      final output = p.join(temp.path, '$name.dill');
      final build = await Process.run(Platform.resolvedExecutable, [
        'compile',
        'kernel',
        p.join(project, 'tool', '$name.dart'),
        '-o',
        output,
      ], workingDirectory: temp.path);
      expect(build.exitCode, 0, reason: '${build.stdout}\n${build.stderr}');
      return output;
    }

    kernel = await compile('github_action');
    extensionsKernel = await compile('github_action_extensions');
  });
  const runner = 'dart .dart_tool/runner.dart';
  File scratch(String name) => File(p.join(repo.path, '.dart_tool', name));
  setUp(() async {
    repo = currentRepo();
    await scratch('runner.dart').writeAsString('''
import 'dart:convert';
import 'dart:io';
void main(List<String> arguments) {
  final output = File.fromUri(Platform.script.resolve('output'));
  if (!output.readAsStringSync().contains('plan<<')) exit(1);
  File.fromUri(Platform.script.resolve('launched.json'))
      .writeAsStringSync(jsonEncode(arguments));
  exitCode = 7;
}
''');
  });

  Future<
    ({ProcessResult result, Map<String, String> outputs, Object? launched})
  >
  action({
    String base = 'baseline',
    String options = '',
    String? command,
    String allowFull = 'false',
  }) async {
    final output = scratch('output');
    await output.writeAsString('');
    final result = await Process.run(
      Platform.resolvedExecutable,
      [options.contains('--check-extensions') ? extensionsKernel : kernel],
      workingDirectory: Directory.systemTemp.path,
      environment: {
        'GITHUB_OUTPUT': output.path,
        'AFFECTED_BASE': base,
        'AFFECTED_ROOT': repo.path,
        'AFFECTED_OPTIONS': options,
        'AFFECTED_COMMAND': command ?? runner,
        'AFFECTED_ALLOW_FULL': allowFull,
      },
    );
    final outputs = <String, String>{};
    final lines = const LineSplitter().convert(await output.readAsString());
    for (var i = 0; i < lines.length; i++) {
      final [name, delimiter] = lines[i].split('<<');
      final end = lines.indexOf(delimiter, i + 1);
      outputs[name] = lines.sublist(i + 1, end).join('\n');
      i = end;
    }
    final launched = scratch('launched.json');
    return (
      result: result,
      outputs: outputs,
      launched: await launched.exists()
          ? jsonDecode(await launched.readAsString())
          : null,
    );
  }

  test('runs the CLI plan, reports it, and returns the test status', () async {
    await repo.write('lib/leaf.dart', 'int value = 2;\n');
    final plan = await repo.plan();
    final run = await action(command: '$runner --no-pub\n');
    expect(run.result.exitCode, 7, reason: '${run.result.stderr}');
    expect(run.launched, ['--no-pub', 'test/leaf_test.dart']);
    expect(jsonDecode(run.outputs['plan']!), plan);
    expect(run.result.stderr, '${run.outputs['plan']}\n');
    expect(run.outputs, {
      'mode': 'selected',
      'reason': plan['reason'],
      'tests': '["test/leaf_test.dart"]',
      'selected-count': '1',
      'total-count': '2',
      'plan': isNotEmpty,
    });
  });

  test('launches nothing when no test is affected', () async {
    final run = await action();
    expect(run.result.exitCode, 0, reason: '${run.result.stderr}');
    expect(run.launched, isNull);
    expect(run.outputs['mode'], 'selected');
    expect(run.outputs['tests'], '[]');
  });

  test('checks extensions before reporting and running the plan', () async {
    const source = '''
extension Arithmetic on int {
  int increment() => this + 1;
  int doubleValue() => this * 2;
}
''';
    const leaf = "import 'package:fixture/leaf.dart';";
    await repo.baseline({
      'lib/leaf.dart': source,
      'test/leaf_test.dart': '$leaf void main() { 1.increment(); }',
      'test/other_test.dart': '$leaf void main() { 1.doubleValue(); }',
    });
    await repo.write('lib/leaf.dart', source.replaceFirst('+ 1', '+ 2'));
    final run = await action(options: '--check-extensions');
    expect(run.result.exitCode, 7, reason: '${run.result.stderr}');
    expect(run.launched, ['test/leaf_test.dart']);
    expect(run.outputs['tests'], jsonEncode(run.launched));
    expect(run.result.stderr, '${run.outputs['plan']}\n');
  });

  test('only selects without a command', () async {
    await repo.write('README.md', 'changed');
    final run = await action(command: '');
    expect(run.result.exitCode, 0, reason: '${run.result.stderr}');
    expect(run.outputs['mode'], 'full');
    expect(jsonDecode(run.result.stdout as String), await repo.plan());
  });

  test('runs a full plan only with allow-full', () async {
    await repo.write('README.md', 'changed');
    final rejected = await action();
    expect(rejected.result.exitCode, 65);
    expect(rejected.launched, isNull);
    expect(rejected.outputs['mode'], 'full');

    final allowed = await action(allowFull: 'true');
    expect(allowed.result.exitCode, 7, reason: '${allowed.result.stderr}');
    expect(allowed.launched, isEmpty);
  });

  test('fails without outputs when the base is missing', () async {
    final run = await action(base: 'missing');
    expect(run.result.exitCode, 65);
    expect(run.result.stderr, contains('Git rev-parse'));
    expect(run.outputs, isEmpty);
    expect(run.launched, isNull);
  });

  test('passes every option and counts tests across packages', () async {
    await repo.write('lib/leaf.dart', 'int value = 2;\n');
    await repo.write('README.md', 'changed');
    final run = await action(
      options: '--workspace\n--jobs=2\n--ignore=**.md\n',
    );
    expect(run.result.exitCode, 7, reason: '${run.result.stderr}');
    expect(run.launched, ['test/leaf_test.dart']);
    expect(run.outputs['tests'], isEmpty);
    expect(run.outputs['selected-count'], '1');
    expect(run.outputs['total-count'], '2');
  });

  test(
    'reports the selection before rejecting --explain with a command',
    () async {
      await repo.write('lib/leaf.dart', 'int value = 2;\n');
      final run = await action(options: '--explain');
      expect(run.result.exitCode, 64);
      expect(run.result.stderr, contains('--explain requires select.'));
      expect(run.outputs['plan'], jsonEncode(await repo.plan(['--explain'])));
      expect(run.launched, isNull);
    },
  );

  for (final (name, invalid) in [
    ('a command in options', () => action(options: '-- dart test')),
    ('help in options', () => action(options: '--help')),
    ('--allow-full in options', () => action(options: '--allow-full')),
    ('timings in options', () => action(options: '--timings=history.json')),
    ('quoted options', () => action(options: "--full-on='lib/**'")),
    ('quoted commands', () => action(command: '$runner "a b"')),
    ('a base in options', () => action(options: '--base=HEAD')),
    ('a root in options', () => action(options: '--root .')),
    ('batch files', () => action(command: 'flutter.bat test')),
    ('unknown allow-full values', () => action(allowFull: 'yes')),
  ]) {
    test('rejects $name', () async {
      final run = await invalid();
      expect(run.result.exitCode, 64);
      expect(run.outputs, isEmpty);
      expect(run.launched, isNull);
    });
  }

  test(
    'a changed path cannot add or replace outputs',
    () async {
      const path = 'docs/a\nmode=selected\nmode<<EOF\nselected\nEOF\n.md';
      await repo.write(path, 'changed');
      final run = await action(options: '--full-on=docs/**', command: '');
      expect(run.result.exitCode, 0, reason: '${run.result.stderr}');
      expect(run.outputs['mode'], 'full');
      expect(run.outputs['reason'], startsWith('$path matches'));
      expect(run.outputs, hasLength(6));
    },
    skip: Platform.isWindows ? 'Windows paths cannot contain newlines.' : false,
  );
}
