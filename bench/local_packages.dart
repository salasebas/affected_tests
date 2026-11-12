import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'src/execution.dart';

const revision = 'ddda9d89dc111f1683c713a2f6f7951a01cb75ad';
const packagePaths = ['pkgs/file', 'pkgs/file_testing'];

Future<void> main(List<String> args) async {
  final parser = ArgParser()..addOption('replay');
  final options = parser.parse(args);
  final repetitions = options.rest.isEmpty ? 3 : int.parse(options.rest.single);
  if (repetitions < 1) throw ArgumentError('Repetitions must be positive.');
  final project = Directory.current.path;
  final output = await Directory(
    'build/bench/.local-packages-${DateTime.now().toUtc().microsecondsSinceEpoch}',
  ).create(recursive: true);
  final work = await output.resolveSymbolicLinks();
  final checkout = await Directory(p.join(work, 'tools')).create();
  final executable = p.join(
    work,
    Platform.isWindows ? 'selector.exe' : 'selector',
  );
  final preparation = Stopwatch()..start();
  await command(Platform.resolvedExecutable, [
    'compile',
    'exe',
    'bin/dart_affected.dart',
    '-o',
    executable,
  ], project);
  Future<ProcessResult> git(List<String> arguments) =>
      command('git', arguments, checkout.path);
  await git(['init', '-q']);
  await git([
    'remote',
    'add',
    'origin',
    'https://github.com/dart-lang/tools.git',
  ]);
  await git(['sparse-checkout', 'init', '--cone']);
  await git(['sparse-checkout', 'set', ...packagePaths]);
  await git([
    'fetch',
    '--quiet',
    '--depth=1',
    '--filter=blob:none',
    'origin',
    revision,
  ]);
  await git(['checkout', '--quiet', '--detach', 'FETCH_HEAD']);
  Map<String, dynamic>? replay;
  if (options.option('replay') case final String previous) {
    final snapshot =
        jsonDecode(await File(previous).readAsString()) as Map<String, dynamic>;
    replay = snapshot['local_packages'] as Map<String, dynamic>;
    if (replay['complete'] != true || replay['revision'] != revision) {
      throw StateError(
        'Replay requires a complete matching local-packages experiment.',
      );
    }
  }
  final locks = <String, String>{};
  for (final path in packagePaths) {
    final root = p.join(checkout.path, path);
    if (replay != null) {
      await File(
        p.join(root, 'pubspec.lock'),
      ).writeAsString((replay['lockfiles'] as Map)[path] as String);
    }
    await command(Platform.resolvedExecutable, [
      'pub',
      'get',
      if (replay != null) '--enforce-lockfile',
    ], root);
    locks[path] = await File(p.join(root, 'pubspec.lock')).readAsString();
  }
  if ((await git(['status', '--porcelain'])).stdout != '') {
    throw StateError('Dependency setup changed tracked inputs.');
  }
  preparation.stop();
  final selectorRevision =
      ((await command('git', ['rev-parse', 'HEAD'], project)).stdout as String)
          .trim();
  final selectorStatus =
      ((await command('git', [
                'status',
                '--porcelain',
                '--',
                'lib',
                'bin',
                'pubspec.yaml',
              ], project)).stdout
              as String)
          .trim();
  if (selectorStatus.isNotEmpty) {
    throw StateError('Commit selector source before measuring.');
  }
  Future<({Map<String, dynamic> plan, double ms})> select({
    bool workspace = true,
  }) async {
    final watch = Stopwatch()..start();
    final result = await command(executable, [
      'select',
      '--base',
      revision,
      '--root',
      'pkgs/file',
      if (workspace) ...['--workspace', '--package', 'pkgs/file_testing'],
    ], checkout.path);
    watch.stop();
    return (
      plan: jsonDecode(result.stdout as String) as Map<String, dynamic>,
      ms: watch.elapsedMicroseconds / 1000,
    );
  }

  Future<({double ms, Set<String> failures})> execute(
    Map<String, dynamic> plan, {
    required bool full,
    required bool shouldPass,
  }) async {
    var ms = 0.0;
    final failures = <String>{};
    for (final package
        in (plan['packages'] as List).cast<Map<String, dynamic>>()) {
      final tests = (package['tests'] as List).cast<String>();
      if (!full && tests.isEmpty) continue;
      if (full && package['total_tests'] == 0) continue;
      final result = await runTests(
        Platform.resolvedExecutable,
        ['test', '--reporter=json', if (!full) ...tests],
        package['working_directory'] as String,
        shouldPass: shouldPass || package['name'] != 'file',
      );
      ms += result.ms;
      failures.addAll(
        result.failures.map((failure) => '${package['name']}: $failure'),
      );
    }
    if (!shouldPass && failures.isEmpty) {
      throw StateError('Regression was not detected.');
    }
    return (ms: ms, failures: failures);
  }

  final clean = (await select()).plan;
  if (clean['mode'] != 'selected' ||
      (clean['packages'] as List).any(
        (dynamic package) => ((package as Map)['tests'] as List).isNotEmpty,
      )) {
    throw StateError('Expected clean empty workspace plan.');
  }
  final baseline = await execute(clean, full: true, shouldPass: true);
  final leaf = File(
    p.join(checkout.path, 'pkgs/file/lib/src/backends/memory/memory_file.dart'),
  );
  final original = await leaf.readAsString();
  const before = 'fileSystem.opHandle(path, FileSystemOp.read);';
  if (!original.contains(before)) {
    throw StateError('Pinned regression target changed.');
  }
  final testFile = File(
    p.join(checkout.path, 'pkgs/file/test/utils_test.dart'),
  );
  final originalTest = await testFile.readAsString();
  final rows = <Map<String, Object?>>[];
  for (final scenario in ['leaf', 'test', 'regression']) {
    await leaf.writeAsString(
      scenario != 'regression'
          ? (scenario == 'leaf' ? '$original\n' : original)
          : original.replaceFirst(
              before,
              'fileSystem.opHandle(path, FileSystemOp.write);',
            ),
    );
    await testFile.writeAsString(
      scenario == 'test' ? '$originalTest\n' : originalTest,
    );
    final single = await select(workspace: false);
    if (single.plan['mode'] != 'full') {
      throw StateError('Single-package reference must remain conservative.');
    }
    final samples = <Map<String, Object?>>[];
    Map<String, dynamic>? plan;
    for (var i = 0; i < repetitions; i++) {
      final selection = await select();
      plan = selection.plan;
      if (plan['mode'] != 'selected') {
        throw StateError('Unexpected plan: $plan');
      }
      final paths =
          (plan['packages'] as List)
              .expand(
                (dynamic package) =>
                    ((package as Map)['tests'] as List).cast<String>(),
              )
              .toList()
            ..sort();
      final expected = scenario == 'test'
          ? ['test/utils_test.dart']
          : [
              'test/chroot_test.dart',
              'test/local_test.dart',
              'test/memory_operations_test.dart',
              'test/memory_test.dart',
              'test/utils_test.dart',
            ];
      if (jsonEncode(paths) != jsonEncode(expected)) {
        throw StateError('Unexpected selected files: $paths');
      }
      final count = (plan['packages'] as List).fold<int>(
        0,
        (sum, dynamic package) =>
            sum + ((package as Map)['tests'] as List).length,
      );
      if (count == 0 || count > (plan['total_tests'] as int)) {
        throw StateError('Expected a non-empty selection within the suite.');
      }
      final measurements = <bool, ({double ms, Set<String> failures})>{};
      for (final full in i.isEven ? [false, true] : [true, false]) {
        measurements[full] = await execute(
          plan,
          full: full,
          shouldPass: scenario != 'regression',
        );
      }
      final targeted = measurements[false]!;
      final complete = measurements[true]!;
      if (targeted.failures.length != complete.failures.length ||
          !targeted.failures.containsAll(complete.failures)) {
        throw StateError('Failure identities disagree.');
      }
      samples.add({
        'selector_ms': selection.ms,
        'selected_ms': targeted.ms,
        'workflow_ms': selection.ms + targeted.ms,
        'full_ms': complete.ms,
        'failures': complete.failures.toList()..sort(),
      });
      stderr.writeln(
        '$scenario ${i + 1}/$repetitions: $count/${plan['total_tests']}, workflow ${(selection.ms + targeted.ms).toStringAsFixed(0)} ms, full ${complete.ms.toStringAsFixed(0)} ms',
      );
    }
    rows.add({
      'scenario': scenario,
      'plan': plan,
      'single_package_plan': single.plan,
      'samples': samples,
    });
  }
  await leaf.writeAsString(original);
  await testFile.writeAsString(originalTest);
  final snapshot =
      jsonDecode(await File('bench/results.json').readAsString())
          as Map<String, dynamic>;
  snapshot['local_packages'] = {
    'schema': 1,
    'complete': true,
    'revision': revision,
    'selector_revision': selectorRevision,
    'dart': Platform.version,
    'platform': Platform.operatingSystem,
    'repetitions': repetitions,
    'preparation_ms': preparation.elapsedMicroseconds / 1000,
    'baseline_ms': baseline.ms,
    'lockfiles': locks,
    'results': rows,
  };
  await File(
    p.join(work, 'results.json'),
  ).writeAsString(const JsonEncoder.withIndent('  ').convert(snapshot));
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(snapshot));
  stderr.writeln('Complete snapshot: $work/results.json');
}
