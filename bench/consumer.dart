import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'src/execution.dart';

const cases = [
  (
    id: 'isolated-source',
    head: 'de34eee2816603af5400a52eed602919c0135944',
    base: '85f0d81e50341fa644684877a31fe4490bfa03f1',
    title: 'Fix text-style font-family combination',
    why: 'One production Dart file changes, with no test or manifest edits.',
    legacy: false,
  ),
  (
    id: 'shared-helper',
    head: '387a90ce39b095c80b9158ed59a4b1760b4a6597',
    base: 'daacca47dad7b9274a09f458196b616ac2a9b193',
    title: 'Allow a custom context-menu builder',
    why: 'Changes a shared testable-editor helper and four production files.',
    legacy: false,
  ),
  (
    id: 'test-only',
    head: '8babced290098910d080b6183dc5a561456476eb',
    base: 'f32762eae0a703e15ae681947ad1ff110d2e477a',
    title: 'Extract HTML test samples into a helper',
    why: 'Only one test and its new Dart sample helper change.',
    legacy: true,
  ),
  (
    id: 'global-input',
    head: '955db55b8ad94339f23257534c60278ee24f1d19',
    base: '879305dead2aab8d2d7c0aef9262ca267dcc2f35',
    title: 'Update the file-picker dependency',
    why:
        'Includes package manifests, native example configuration, and source.',
    legacy: false,
  ),
  (
    id: 'widely-shared-source',
    head: '37521c205f8590c4e761582710c7f246ff837920',
    base: '99e7e1efa225d143fb48e7e6b11ee883b0bbfad8',
    title: 'Support multi-step redo',
    why: 'Changes public exports, EditorState, UndoManager, and their tests.',
    legacy: false,
  ),
];

Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption('flutter', defaultsTo: 'flutter')
    ..addOption(
      'legacy-flutter',
      help: 'Flutter 3.22.0 executable for the 2024 test-only case.',
    )
    ..addOption('case', allowed: cases.map((item) => item.id).toList());
  final options = parser.parse(arguments);
  final project = Directory.current.path;
  final legacy = options.option('legacy-flutter');
  final requested = options.option('case');
  final chosen = cases
      .where((item) => requested == null || item.id == requested)
      .toList();
  if (options.rest.isNotEmpty ||
      (legacy == null && chosen.any((item) => item.legacy))) {
    stderr.writeln(
      'Usage: dart run bench/consumer.dart --legacy-flutter <Flutter 3.22.0 executable> [--flutter <Flutter 3.50.0 executable>] [--case <id>]',
    );
    exitCode = 64;
    return;
  }
  final temp = Directory(
    await (await Directory.systemTemp.createTemp(
      'dart_affected_consumer_',
    )).resolveSymbolicLinks(),
  );
  final rows = <Map<String, Object?>>[];
  final sharedPreparation = Stopwatch()..start();
  try {
    final selectorRevision = (await command('git', [
      'rev-parse',
      'HEAD',
    ], project)).stdout.toString().trim();
    final selectorChanges = await command('git', [
      'diff',
      'HEAD',
      '--',
      'bin',
      'lib',
      'pubspec.yaml',
    ], project);
    if ((selectorChanges.stdout as String).isNotEmpty) {
      throw StateError(
        'Commit selector changes before measuring their identity.',
      );
    }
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
    final runners = <String, String>{
      'current': options.option('flutter')!,
      if (legacy != null) 'legacy': p.absolute(legacy),
    };
    final sdkVersions = <String, Map<String, dynamic>>{};
    for (final key
        in chosen.map((item) => item.legacy ? 'legacy' : 'current').toSet()) {
      final info =
          jsonDecode(
                (await command(runners[key]!, [
                      '--version',
                      '--machine',
                    ], project)).stdout
                    as String,
              )
              as Map<String, dynamic>;
      sdkVersions[key] = {
        for (final field in [
          'frameworkVersion',
          'frameworkRevision',
          'engineRevision',
          'dartSdkVersion',
        ])
          field: info[field],
      };
      final version = key == 'legacy' ? '3.22.0' : '3.50.0';
      if (info['frameworkVersion'] != version) {
        throw StateError('The $key runner must use Flutter $version.');
      }
    }
    sharedPreparation.stop();
    for (final item in chosen) {
      stderr.writeln('Preparing ${item.id}: ${item.head}');
      final preparation = Stopwatch()..start();
      final root = (await Directory(p.join(temp.path, item.id)).create()).path;
      Future<ProcessResult> git(List<String> args) =>
          command('git', args, root);
      await git(['init', '-q']);
      await git([
        'remote',
        'add',
        'origin',
        'https://github.com/AppFlowy-IO/appflowy-editor.git',
      ]);
      await git([
        'fetch',
        '--quiet',
        '--depth=2',
        '--filter=blob:none',
        'origin',
        item.head,
      ]);
      await git(['checkout', '--quiet', '--detach', 'FETCH_HEAD']);
      final runner = runners[item.legacy ? 'legacy' : 'current']!;
      await command(runner, ['pub', 'get'], root);
      final restored = item.legacy
          ? <String>[]
          : ['analysis_options.yaml', 'example/analysis_options.yaml'];
      if (restored.isNotEmpty) await git(['restore', '--', ...restored]);
      final dirty = await git(['status', '--porcelain']);
      if ((dirty.stdout as String).isNotEmpty) {
        throw StateError(
          'Setup changed tracked or non-ignored inputs: ${dirty.stdout}',
        );
      }
      final lock =
          loadYaml(await File(p.join(root, 'pubspec.lock')).readAsString())
              as YamlMap;
      final packages = lock['packages'] as YamlMap;
      final versions = <String, Object?>{};
      final gitRevisions = <String, Object?>{};
      for (final entry in packages.entries) {
        final value = entry.value as YamlMap;
        versions[entry.key as String] = value['version'];
        if (value['source'] == 'git') {
          gitRevisions[entry.key as String] =
              (value['description'] as YamlMap)['resolved-ref'];
        }
      }
      preparation.stop();
      final preparationMs = preparation.elapsedMicroseconds / 1000;
      final testArgs = ['test', '--no-pub', '--reporter', 'json'];
      final baseline = await runTests(runner, testArgs, root, shouldPass: true);
      Future<void> measure(String id, {Map<String, String>? injection}) async {
        final timer = Stopwatch()..start();
        final result = await command(executable, [
          'select',
          '--base',
          item.base,
          '--root',
          root,
        ], project);
        timer.stop();
        final plan =
            jsonDecode(result.stdout as String) as Map<String, dynamic>;
        if (plan['head'] != item.head || plan['base'] != item.base) {
          throw StateError(
            'Resolved history differs from the pinned case: $plan',
          );
        }
        final selected = (plan['tests'] as List).cast<String>();
        if (!['selected', 'full'].contains(plan['mode']) || selected.isEmpty) {
          throw StateError(
            'Expected a nonempty plan for the real change: $plan',
          );
        }
        final targeted = await runTests(
          runner,
          [...testArgs, if (plan['mode'] == 'selected') ...selected],
          root,
          shouldPass: injection == null,
        );
        final full = await runTests(
          runner,
          testArgs,
          root,
          shouldPass: injection == null,
        );
        if (full.failures.length != targeted.failures.length ||
            !full.failures.containsAll(targeted.failures)) {
          throw StateError(
            'Selected and full failure identities differ: ${targeted.failures} / ${full.failures}',
          );
        }
        final selectorMs = timer.elapsedMicroseconds / 1000;
        rows.add({
          'id': id,
          'title': item.title,
          'why_selected': item.why,
          'head': item.head,
          'requested_base': item.base,
          'sdk': item.legacy ? 'legacy' : 'current',
          'preparation_ms': preparationMs,
          'baseline_test_ms': baseline.ms,
          'restored_after_pub_get': restored,
          'dependency_versions': versions,
          'git_dependency_revisions': gitRevisions,
          'plan': plan,
          'selector_ms': selectorMs,
          'full_test_ms': full.ms,
          'selected_test_ms': targeted.ms,
          'selected_workflow_ms': selectorMs + targeted.ms,
          'full_exit_code': full.exitCode,
          'selected_exit_code': targeted.exitCode,
          'failed_tests': full.failures.toList()..sort(),
          'injection': injection,
        });
        stderr.writeln(
          '$id: ${plan['mode']} ${selected.length}/${plan['total_tests']}; selected and full agree (${full.failures.length} failures)',
        );
      }

      await measure(item.id);
      if (item.id == 'widely-shared-source') {
        const path = 'lib/src/core/document/path.dart';
        const before = '..add(last + 1);';
        const after = '..add(last + 2);';
        final file = File(p.join(root, path));
        final original = await file.readAsString();
        if (before.allMatches(original).length != 1) {
          throw StateError('Regression target is ambiguous.');
        }
        await file.writeAsString(original.replaceFirst(before, after));
        await measure(
          'injected-regression',
          injection: {'path': path, 'before': before, 'after': after},
        );
      }
    }
    final snapshot =
        jsonDecode(
              await File(p.join(project, 'bench/results.json')).readAsString(),
            )
            as Map<String, dynamic>;
    snapshot['consumer_pilot'] = {
      'complete': chosen.length == cases.length,
      'measured_at_utc': DateTime.now().toUtc().toIso8601String(),
      'selector_revision': selectorRevision,
      'platform': Platform.operatingSystem,
      'selector_dart': Platform.version,
      'sdk_versions': sdkVersions,
      'shared_preparation_ms': sharedPreparation.elapsedMicroseconds / 1000,
      'repetitions': 1,
      'execution_order': 'separate full baseline, then selected and full',
      'cases': rows,
    };
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(snapshot));
  } finally {
    await temp.delete(recursive: true);
  }
}
