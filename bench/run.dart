import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

const fixtures = [
  (
    name: 'args',
    repository: 'https://github.com/dart-lang/core.git',
    revision: 'fa0c6b77d67b6837eb2891e251c40cdfbeab1f4d',
    package: 'pkgs/args',
    runner: 'dart',
    leaf: 'lib/src/arg_parser.dart',
    before: 'bool allowTrailingOptions = true',
    after: 'bool allowTrailingOptions = false',
    test: 'test/args_test.dart',
    restoreAfterPubGet: <String>[],
  ),
  (
    name: 'appflowy_editor',
    repository: 'https://github.com/AppFlowy-IO/appflowy-editor.git',
    revision: '01eccc6ee36bd07698bd80915289fe7070478cd2',
    package: '.',
    runner: 'flutter',
    leaf: 'lib/src/core/document/path.dart',
    before: '..add(last + 1);',
    after: '..add(last + 2);',
    test: 'test/core/document/path_test.dart',
    restoreAfterPubGet: [
      'analysis_options.yaml',
      'example/analysis_options.yaml',
    ],
  ),
];

Future<ProcessResult> command(
  String executable,
  List<String> args,
  String cwd, {
  bool allowFailure = false,
}) async {
  final result = await Process.run(executable, args, workingDirectory: cwd);
  if (!allowFailure && result.exitCode != 0) {
    throw StateError(
      '$executable ${args.join(' ')}\n${result.stdout}\n${result.stderr}',
    );
  }
  return result;
}

Future<void> main(List<String> args) async {
  final fixtureNames = fixtures.map((fixture) => fixture.name).toList();
  if (args.length > 2 ||
      (args.isNotEmpty && int.tryParse(args.first) == null) ||
      (args.length == 2 && !fixtureNames.contains(args[1]))) {
    stderr.writeln(
      'Usage: dart run bench/run.dart [repetitions] [${fixtureNames.join('|')}]',
    );
    exitCode = 64;
    return;
  }
  final repetitions = args.isEmpty ? 1 : int.parse(args.first);
  if (repetitions < 1) throw ArgumentError('Repetitions must be positive.');
  final project = Directory.current.path;
  final temporaryDirectory = await Directory.systemTemp.createTemp(
    'dart_affected_bench_',
  );
  final temp = Directory(await temporaryDirectory.resolveSymbolicLinks());
  final rows = <Map<String, Object?>>[];
  final metadata = <String, Object>{};
  try {
    final executable = p.join(
      temp.path,
      Platform.isWindows ? 'selector.exe' : 'selector',
    );
    await command(Platform.resolvedExecutable, [
      'compile',
      'exe',
      'bin/dart_affected.dart',
      '-o',
      executable,
    ], project);
    for (final fixture in fixtures.where(
      (fixture) => args.length < 2 || fixture.name == args[1],
    )) {
      stderr.writeln('Preparing ${fixture.name} at ${fixture.revision}');
      final checkout = await Directory(
        p.join(temp.path, fixture.name),
      ).create();
      Future<ProcessResult> git(List<String> args) =>
          command('git', args, checkout.path);
      await git(['init', '-q']);
      await git(['remote', 'add', 'origin', fixture.repository]);
      if (fixture.package != '.') {
        await git(['sparse-checkout', 'init', '--cone']);
        await git(['sparse-checkout', 'set', fixture.package]);
      }
      await git([
        'fetch',
        '--quiet',
        '--depth=1',
        '--filter=blob:none',
        'origin',
        fixture.revision,
      ]);
      await git(['checkout', '--quiet', '--detach', 'FETCH_HEAD']);
      final root = p.normalize(
        p.joinAll([checkout.path, ...fixture.package.split('/')]),
      );
      await command(fixture.runner, ['pub', 'get'], root);
      if (fixture.restoreAfterPubGet.isNotEmpty) {
        await git(['restore', '--', ...fixture.restoreAfterPubGet]);
      }
      final runnerVersion = await command(fixture.runner, ['--version'], root);
      final lock =
          loadYaml(await File(p.join(root, 'pubspec.lock')).readAsString())
              as YamlMap;
      final packages = lock['packages'] as YamlMap;
      metadata[fixture.name] = {
        'revision': fixture.revision,
        'restored_after_pub_get': fixture.restoreAfterPubGet,
        'runner_version': (runnerVersion.stdout as String).trim(),
        'dependency_versions': {
          for (final entry in packages.entries)
            entry.key as String: (entry.value as YamlMap)['version'],
        },
      };
      Future<Map<String, dynamic>> select() async {
        final result = await command(executable, [
          'select',
          '--base',
          fixture.revision,
          '--root',
          root,
        ], root);
        return jsonDecode(result.stdout as String) as Map<String, dynamic>;
      }

      final clean = await select();
      if (clean['mode'] != 'selected' || (clean['tests'] as List).isNotEmpty) {
        throw StateError('Fixture must start with a known empty plan: $clean');
      }
      final testArgs = [
        'test',
        if (fixture.runner == 'flutter') '--no-pub',
        '--reporter',
        'json',
      ];
      Future<({double ms, Set<String> failures})> tests(
        List<String> paths,
        bool shouldPass,
      ) async {
        final watch = Stopwatch()..start();
        final result = await command(
          fixture.runner,
          [...testArgs, ...paths],
          root,
          allowFailure: true,
        );
        watch.stop();
        final names = <int, String>{};
        final suites = <int, String>{};
        final failures = <String>{};
        for (final line in const LineSplitter().convert(
          result.stdout as String,
        )) {
          if (!line.startsWith('{')) continue;
          final event = jsonDecode(line) as Map<String, dynamic>;
          if (event['type'] == 'suite') {
            final suite = event['suite'] as Map<String, dynamic>;
            final suitePath = suite['path'] as String;
            final uri = Uri.parse(suitePath);
            final path = uri.scheme == 'file' ? uri.toFilePath() : suitePath;
            suites[suite['id'] as int] = p.isAbsolute(path)
                ? p.relative(path, from: root)
                : path;
          }
          if (event['type'] == 'testStart') {
            final test = event['test'] as Map<String, dynamic>;
            names[test['id'] as int] =
                '${suites[test['suiteID']]}: ${test['name']}';
          }
          if (event['type'] == 'testDone' &&
              event['result'] != 'success' &&
              event['skipped'] != true) {
            failures.add(names[event['testID']] ?? 'unknown test');
          }
        }
        if ((result.exitCode == 0) != shouldPass ||
            (!shouldPass && failures.isEmpty)) {
          throw StateError(
            'Unexpected test result (${result.exitCode}):\n${result.stdout}\n${result.stderr}',
          );
        }
        return (ms: watch.elapsedMicroseconds / 1000, failures: failures);
      }

      double median(List<double> values) {
        values.sort();
        final middle = values.length ~/ 2;
        return values.length.isOdd
            ? values[middle]
            : (values[middle - 1] + values[middle]) / 2;
      }

      final baseline = await tests([], true);
      final leaf = File(p.join(root, fixture.leaf));
      final original = await leaf.readAsString();
      if (!original.contains(fixture.before)) {
        throw StateError('Regression target changed.');
      }
      final testFile = File(p.join(root, fixture.test));
      final originalTest = await testFile.readAsString();
      final manifest = File(p.join(root, 'pubspec.yaml'));
      final originalManifest = await manifest.readAsString();
      for (final scenario in [
        'clean',
        'leaf',
        'test',
        'global',
        'regression',
      ]) {
        await leaf.writeAsString(original);
        await testFile.writeAsString(originalTest);
        await manifest.writeAsString(originalManifest);
        switch (scenario) {
          case 'leaf':
            await leaf.writeAsString('$original\n');
          case 'test':
            await testFile.writeAsString('$originalTest\n');
          case 'global':
            await manifest.writeAsString('$originalManifest\n');
          case 'regression':
            await leaf.writeAsString(
              original.replaceFirst(fixture.before, fixture.after),
            );
        }
        final times = <double>[];
        Map<String, dynamic>? plan;
        for (var i = 0; i < repetitions; i++) {
          final watch = Stopwatch()..start();
          plan = await select();
          times.add(watch.elapsedMicroseconds / 1000);
        }
        final selected = (plan!['tests'] as List).cast<String>();
        if (plan['mode'] != (scenario == 'global' ? 'full' : 'selected') ||
            (scenario == 'clean' ? selected.isNotEmpty : selected.isEmpty)) {
          throw StateError('Unexpected $scenario plan: $plan');
        }
        if ((scenario == 'leaf' ||
                scenario == 'regression' ||
                scenario == 'test') &&
            !selected.contains(fixture.test)) {
          throw StateError('Expected ${fixture.test} in $scenario plan.');
        }
        double? selectedMs;
        double? fullMs;
        Set<String>? failures;
        if (scenario == 'leaf' ||
            scenario == 'test' ||
            scenario == 'regression') {
          final selectedTimes = <double>[];
          final fullTimes = <double>[];
          for (var i = 0; i < repetitions; i++) {
            final targeted = await tests(selected, scenario != 'regression');
            final full = await tests([], scenario != 'regression');
            if (targeted.failures.length != full.failures.length ||
                !targeted.failures.containsAll(full.failures)) {
              throw StateError(
                'Selected and full failures differ: ${targeted.failures} / ${full.failures}',
              );
            }
            selectedTimes.add(targeted.ms);
            fullTimes.add(full.ms);
            failures = full.failures;
          }
          selectedMs = median(selectedTimes);
          fullMs = median(fullTimes);
        }
        rows.add({
          'fixture': fixture.name,
          'scenario': scenario,
          'mode': plan['mode'],
          'reason': plan['reason'],
          'selected_files': selected,
          'total_tests': plan['total_tests'],
          'repetitions': repetitions,
          'selector_ms': median(times),
          'selector_samples_ms': times,
          'selected_test_ms': selectedMs,
          'full_test_ms': fullMs,
          'failed_tests': failures?.toList()?..sort(),
          'baseline_test_ms': baseline.ms,
        });
        stderr.writeln(
          '${fixture.name}: $scenario ${selected.length}/${plan['total_tests']} ${median(times).toStringAsFixed(1)} ms',
        );
      }
    }
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'platform': Platform.operatingSystem,
        'dart': Platform.version,
        'fixtures': metadata,
        'results': rows,
      }),
    );
  } finally {
    await temp.delete(recursive: true);
  }
}
