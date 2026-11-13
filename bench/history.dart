import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'src/execution.dart';

const encoder = JsonEncoder.withIndent('  ');

Future<List<String>> changedPaths(
  String root,
  String base,
  String head,
) async => (await command(
  'git',
  ['diff', '--no-renames', '--name-only', '-z', base, head],
  root,
)).stdout.toString().split('\u0000').where((path) => path.isNotEmpty).toList();

Set<String> inventory(String root) {
  final test = Directory(p.join(root, 'test'));
  if (!test.existsSync()) return {};
  return test
      .listSync(recursive: true, followLinks: false)
      .whereType<File>()
      .where((file) => file.path.endsWith('_test.dart'))
      .map(
        (file) => p.posix.joinAll(p.split(p.relative(file.path, from: root))),
      )
      .toSet();
}

Map<String, Object?> validateReport(
  String output,
  int exitCode,
  String root,
  Set<String> expected,
) {
  final suites = <int, String>{};
  final names = <int, String>{};
  final finished = <int>{};
  final failures = <String>{};
  var starts = 0;
  var dones = 0;
  var errors = 0;
  var skipped = 0;
  var visible = 0;
  var declaredSuites = -1;
  bool? success;
  for (final line in const LineSplitter().convert(output)) {
    if (!line.startsWith('{')) continue;
    final e = jsonDecode(line) as Map<String, dynamic>;
    switch (e['type']) {
      case 'start':
        starts++;
      case 'allSuites':
        declaredSuites = e['count'] as int;
      case 'suite':
        final suite = e['suite'] as Map<String, dynamic>;
        final raw = suite['path'] as String;
        final uri = Uri.parse(raw);
        final path = uri.scheme == 'file' ? uri.toFilePath() : raw;
        suites[suite['id'] as int] = p.posix.joinAll(
          p.split(p.isAbsolute(path) ? p.relative(path, from: root) : path),
        );
      case 'testStart':
        final test = e['test'] as Map<String, dynamic>;
        names[test['id'] as int] =
            '${suites[test['suiteID']]}::${test['name']}';

      case 'testDone':
        final id = e['testID'] as int;
        if (e['hidden'] == false) visible++;
        if (!finished.add(id)) throw StateError('Duplicate test completion');
        if (e['skipped'] == true) skipped++;
        if (e['result'] != 'success' && e['skipped'] != true) {
          failures.add(names[id] ?? 'unknown test $id');
        }
      case 'error':
        errors++;
        failures.add(names[e['testID']] ?? 'unattributed report error');
      case 'done':
        dones++;
        success = e['success'] as bool?;
    }
  }
  final actual = suites.values.toSet();
  if (starts != 1 ||
      dones != 1 ||
      success == null ||
      names.isEmpty ||
      names.keys.toSet().difference(finished).isNotEmpty ||
      finished.difference(names.keys.toSet()).isNotEmpty ||
      declaredSuites != expected.length ||
      actual.length != expected.length ||
      !actual.containsAll(expected) ||
      (exitCode == 0) != success ||
      (exitCode == 0 && (failures.isNotEmpty || errors != 0)) ||
      (exitCode != 0 && failures.isEmpty)) {
    throw StateError(
      'Incomplete or inconsistent report: exit=$exitCode '
      'start=$starts done=$dones success=$success tests=${names.length}/'
      '${finished.length} suites=$actual expected=$expected errors=$errors',
    );
  }
  return {
    'exit_code': exitCode,
    'failures': failures.toList()..sort(),
    'suites': actual.toList()..sort(),
    'visible_tests_started': visible,
    'tests_completed_including_loaders': finished.length,
    'skipped': skipped,
    'errors': errors,
    'report_complete': true,
  };
}

Future<Map<String, Object?>> timedTests(
  String runner,
  List<String> args,
  String root,
  Set<String> expected,
  Directory logs,
  String label,
) async {
  final timer = Stopwatch()..start();
  final process = await Process.start(runner, args, workingDirectory: root);
  final out = process.stdout.transform(utf8.decoder).join();
  final err = process.stderr.transform(utf8.decoder).join();
  var timedOut = false;
  final deadline = Timer(const Duration(minutes: 4), () {
    timedOut = true;
    process.kill(ProcessSignal.sigkill);
  });
  final status = await process.exitCode;
  timer.stop();
  final stdoutText = await out;
  final stderrText = await err;
  await File(p.join(logs.path, '$label.stdout')).writeAsString(stdoutText);
  await File(p.join(logs.path, '$label.stderr')).writeAsString(stderrText);
  if (timedOut) throw StateError('Test deadline exceeded: $label');
  deadline.cancel();
  final report = validateReport(stdoutText, status, root, expected);
  return {
    ...report,
    'ms': timer.elapsedMicroseconds / 1000,
    'command': [runner, ...args],
  };
}

Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption('sdk-root', mandatory: true)
    ..addOption('project')
    ..addOption('commit')
    ..addOption('resume')
    ..addOption('replay')
    ..addFlag('refresh-dependencies', negatable: false);
  final options = parser.parse(arguments);
  if (options.rest.isNotEmpty ||
      (options.option('commit') != null && options.option('project') == null) ||
      (options.option('replay') != null &&
          options.flag('refresh-dependencies'))) {
    throw ArgumentError(parser.usage);
  }
  final project = Directory.current.path;
  final sdkRoot = p.absolute(options.option('sdk-root')!);
  final definitions =
      (jsonDecode(await File('bench/history-projects.json').readAsString())
              as List)
          .cast<Map<String, dynamic>>();
  final chosen = definitions
      .where(
        (f) =>
            options.option('project') == null ||
            f['id'] == options.option('project'),
      )
      .toList();
  if (chosen.isEmpty) throw ArgumentError('Unknown project');
  final output = options.option('resume') == null
      ? Directory(
          p.join(
            project,
            'build/bench/.history-${DateTime.now().microsecondsSinceEpoch}',
          ),
        )
      : Directory(p.dirname(p.absolute(options.option('resume')!)));
  await output.create(recursive: true);
  final checkpoint = File(p.join(output.path, 'results.json'));
  final snapshot =
      jsonDecode(await File('bench/results.json').readAsString())
          as Map<String, dynamic>;
  final replay = options.option('replay') == null
      ? null
      : (jsonDecode(await File(options.option('replay')!).readAsString())
                as Map<String, dynamic>)['history_pilot']
            as Map<String, dynamic>?;
  final previous = options.option('resume') == null
      ? null
      : (jsonDecode(await checkpoint.readAsString())
                as Map<String, dynamic>)['history_pilot']
            as Map<String, dynamic>;
  final dependencyMode = options.flag('refresh-dependencies')
      ? 'fresh'
      : replay != null
      ? 'replay'
      : throw ArgumentError(
          'Pass --refresh-dependencies or --replay, including on resume.',
        );
  final inputs = <String, String>{
    for (final path in [
      'bench/history.dart',
      'bench/src/execution.dart',
      'bench/history-projects.json',
      'bench/history-protocol.md',
      'pubspec.lock',
    ])
      path: await File(path).readAsString(),
  };
  for (final prior in [previous, replay].whereType<Map<String, dynamic>>()) {
    if (jsonEncode(prior['input_contents']) != jsonEncode(inputs) ||
        prior['selector_dart'] != Platform.version) {
      throw StateError(
        'Harness, protocol, projects, lockfile, or Dart SDK differs. Start a new measurement.',
      );
    }
  }
  final replayIdentity = options.option('replay') == null
      ? null
      : (await command('git', [
          'hash-object',
          p.absolute(options.option('replay')!),
        ], project)).stdout.toString().trim();
  if (previous != null &&
      (previous['dependency_mode'] != dependencyMode ||
          previous['replay_git_blob_oid'] != replayIdentity)) {
    throw StateError('Resume requires the original dependency mode.');
  }
  if (replay != null && replay['complete'] != true) {
    throw StateError('Replay requires a complete history measurement.');
  }
  final dirty = await command('git', [
    'status',
    '--porcelain',
    '--',
    'lib',
    'bin',
    'pubspec.yaml',
  ], project);
  if (dirty.stdout.toString().isNotEmpty) {
    throw StateError('Selector inputs must be committed');
  }
  final revision = (await command('git', [
    'log',
    '-1',
    '--format=%H',
    '--',
    'lib',
    'bin',
    'pubspec.yaml',
  ], project)).stdout.toString().trim();
  if (previous != null && previous['selector_revision'] != revision ||
      replay != null && replay['selector_revision'] != revision) {
    throw StateError('Selector revision differs');
  }
  final compilation = Stopwatch()..start();
  final selector = p.join(output.path, 'selector');
  await command(Platform.resolvedExecutable, [
    'compile',
    'exe',
    'bin/dart_affected.dart',
    '-o',
    selector,
  ], project);
  compilation.stop();
  final rows = previous == null ? <dynamic>[] : previous['cases'] as List;
  final pilot =
      previous ??
      <String, dynamic>{
        'complete': false,
        'protocol': await File('bench/history-protocol.md').readAsString(),
        'projects': definitions,
        'selector_revision': revision,
        'selector_dart': Platform.version,
        'selector_lockfile': await File('pubspec.lock').readAsString(),
        'input_contents': inputs,
        'dependency_mode': dependencyMode,
        'replay_git_blob_oid': replayIdentity,
        'selector_compile_ms': compilation.elapsedMicroseconds / 1000,
        'platform': Platform.operatingSystemVersion,
        'started_at_utc': DateTime.now().toUtc().toIso8601String(),
        'repetitions': 3,
        'cases': rows,
        'sdk_versions': <String, dynamic>{},
        'windows': <String, dynamic>{},
        'clone_ms': <String, dynamic>{},
      };
  if (previous != null) {
    final resumptions = (pilot['resume_compile_ms'] ??= <double>[]) as List;
    resumptions.add(compilation.elapsedMicroseconds / 1000);
  }
  snapshot['history_pilot'] = pilot;
  Future<void> save() => checkpoint.writeAsString(encoder.convert(snapshot));
  await save();
  stderr.writeln('Artifacts: ${output.path}');
  for (final fixture in chosen) {
    final id = fixture['id'] as String;
    final checkout = Directory(p.join(output.path, '.$id'));
    if (!checkout.existsSync()) {
      final cloning = Stopwatch()..start();
      await command('git', [
        'clone',
        '--quiet',
        '--filter=blob:none',
        fixture['repository'] as String,
        checkout.path,
      ], project);
      (pilot['clone_ms'] as Map)[id] = cloning.elapsedMicroseconds / 1000;
    }
    Future<ProcessResult> git(List<String> args) =>
        command('git', args, checkout.path);
    final commits = (await git([
      'rev-list',
      '--first-parent',
      '--max-count=${fixture['count']}',
      fixture['end'] as String,
    ])).stdout.toString().trim().split('\n').reversed.toList();
    if (commits.length != fixture['count']) throw StateError('Short window');
    if (options.option('commit') != null &&
        !commits.contains(options.option('commit'))) {
      throw ArgumentError('Commit must belong to the fixed project window');
    }
    final windows = pilot['windows'] as Map;
    if (windows[id] != null && jsonEncode(windows[id]) != jsonEncode(commits)) {
      throw StateError('Window changed');
    }
    windows[id] = commits;
    for (var index = 0; index < commits.length; index++) {
      final head = commits[index];
      if (options.option('commit') != null &&
          options.option('commit') != head) {
        continue;
      }
      if (rows.any(
        (dynamic row) =>
            row['project'] == id &&
            row['head'] == head &&
            row['status'] != 'running',
      )) {
        continue;
      }
      rows.removeWhere(
        (dynamic row) => row['project'] == id && row['head'] == head,
      );
      final row = <String, dynamic>{
        'project': id,
        'head': head,
        'status': 'running',
        'samples': <dynamic>[],
      };
      rows.add(row);
      final logs = Directory(
        p.join(output.path, '$id-${head.substring(0, 7)}'),
      );
      await logs.create(recursive: true);
      var stage = 'preparation';
      final setup = Stopwatch()..start();
      try {
        await git(['reset', '--hard', '--quiet']);
        await git(['clean', '-fdx', '--quiet']);
        await git(['checkout', '--quiet', '--detach', head]);
        final base = (await git([
          'rev-parse',
          '$head^1',
        ])).stdout.toString().trim();
        row['base'] = base;
        row['subject'] = (await git([
          'show',
          '-s',
          '--format=%s',
          head,
        ])).stdout.toString().trim();
        final paths = await changedPaths(checkout.path, base, head);
        row['changed_files'] = paths;
        row['production_code'] = paths.any(
          (path) => RegExp(r'(^|/)lib/.*\.dart$').hasMatch(path),
        );
        final sdk =
            (fixture['sdk_by_head'] as Map?)?[head] ?? fixture['flutter'];
        row['flutter'] = sdk;
        final flutter = p.join(
          sdkRoot,
          sdk as String,
          'bin',
          Platform.isWindows ? 'flutter.bat' : 'flutter',
        );
        final dart = p.join(
          sdkRoot,
          sdk,
          'bin',
          Platform.isWindows ? 'dart.exe' : 'dart',
        );
        final sdks = pilot['sdk_versions'] as Map;
        final currentSdk = jsonDecode(
          (await command(flutter, [
            '--version',
            '--machine',
          ], project)).stdout.toString(),
        );
        for (final previousSdks in [sdks, replay?['sdk_versions']]) {
          if (previousSdks != null && previousSdks[sdk] != null) {
            for (final field in [
              'frameworkVersion',
              'frameworkRevision',
              'engineRevision',
              'dartSdkVersion',
            ]) {
              if (previousSdks[sdk][field] != currentSdk[field]) {
                throw StateError('Flutter SDK identity differs: $sdk $field');
              }
            }
          }
        }
        sdks[sdk] = currentSdk;
        if ((sdks[sdk] as Map)['frameworkVersion'] != sdk) {
          throw StateError('Unexpected Flutter version');
        }
        Map<dynamic, dynamic>? recorded;
        for (final dynamic old in (replay?['cases'] as List? ?? const [])) {
          if (old['project'] == id && old['head'] == head) {
            recorded = old as Map;
          }
        }
        final locks = <String, String>{};
        final lockPaths = <String>{};
        for (final dynamic root in fixture['prepare'] as List) {
          if (File(
            p.join(checkout.path, root as String, 'pubspec.yaml'),
          ).existsSync()) {
            lockPaths.add(p.posix.normalize('$root/pubspec.lock'));
          }
        }
        if (File(p.join(checkout.path, 'example/pubspec.yaml')).existsSync()) {
          lockPaths.add('example/pubspec.lock');
        }
        if (recorded != null) {
          for (final entry in (recorded['lockfiles'] as Map).entries) {
            await File(
              p.join(checkout.path, entry.key as String),
            ).writeAsString(entry.value as String);
          }
        } else if (!options.flag('refresh-dependencies')) {
          throw StateError('No replay locks; pass --refresh-dependencies');
        } else if (fixture['seed_consumer_case'] != null) {
          final seed = (snapshot['consumer_pilot']['cases'] as List).firstWhere(
            (dynamic r) => r['id'] == fixture['seed_consumer_case'],
          );
          await File(
            p.join(checkout.path, 'pubspec.lock'),
          ).writeAsString(seed['dependency_lockfile'] as String);
          await File(
            p.join(checkout.path, 'example/pubspec.lock'),
          ).writeAsString(seed['example_dependency_lockfile'] as String);
          row['dependency_seed'] = fixture['seed_consumer_case'];
        }
        for (final dynamic rootValue in fixture['prepare'] as List) {
          final root = rootValue as String;
          final package = p.join(checkout.path, root);
          if (!File(p.join(package, 'pubspec.yaml')).existsSync()) continue;
          final trackedLock = (await git([
            'ls-files',
            '--',
            p.posix.normalize('$root/pubspec.lock'),
          ])).stdout.toString().trim();
          final pub = await command(
            flutter,
            [
              'pub',
              'get',
              if (recorded != null || trackedLock.isNotEmpty)
                '--enforce-lockfile',
            ],
            package,
            allowFailure: true,
          );
          await File(
            p.join(logs.path, '${root.replaceAll('/', '_')}-pub.log'),
          ).writeAsString('${pub.stdout}\n${pub.stderr}');
          if (pub.exitCode != 0) {
            throw StateError('pub get failed at $root; see raw log');
          }
        }
        for (final path in lockPaths) {
          locks[path] = await File(p.join(checkout.path, path)).readAsString();
        }
        row['lockfiles'] = locks;
        if (recorded != null &&
            jsonEncode(recorded['lockfiles']) != jsonEncode(locks)) {
          throw StateError('Replayed lockfiles changed');
        }
        final restore = (fixture['restore_after_pub_get'] as List)
            .cast<String>();
        if (restore.isNotEmpty) await git(['restore', '--', ...restore]);
        final status = (await git([
          'status',
          '--porcelain',
          '--untracked-files=all',
        ])).stdout.toString();
        if (status.isNotEmpty) {
          throw StateError('Setup dirtied checkout: $status');
        }
        row['preparation_ms'] = setup.elapsedMicroseconds / 1000;
        final suites = (fixture['suites'] as List).cast<Map<String, dynamic>>();
        Future<Map<String, Object?>> run(
          String label,
          Map<String, dynamic>? plan,
        ) async {
          final runs = <Map<String, Object?>>[];
          var ms = 0.0;
          for (final suite in suites) {
            final rel = suite['package'] as String;
            final root = p.join(checkout.path, rel);
            Set<String> tests = inventory(root);
            if (plan != null && plan['mode'] == 'selected') {
              if (plan['packages'] != null) {
                final groups = (plan['packages'] as List).where(
                  (dynamic group) =>
                      p.posix.normalize(group['root'] as String) ==
                      p.posix.normalize(rel),
                );
                tests = groups.isEmpty
                    ? {}
                    : (groups.single['tests'] as List).cast<String>().toSet();
              } else {
                tests = (plan['tests'] as List).cast<String>().toSet();
              }
              if (tests.isEmpty) continue;
            }
            final isFlutter = suite['tool'] == 'flutter';
            final result = await timedTests(
              isFlutter ? flutter : dart,
              [
                'test',
                if (isFlutter) '--no-pub',
                '--reporter',
                'json',
                if (plan?['mode'] == 'selected') ...tests.toList()..sort(),
              ],
              root,
              tests,
              logs,
              '$label-${rel.replaceAll('/', '_')}',
            );
            ms += result['ms'] as double;
            runs.add({'package': rel, ...result});
          }
          return {
            'ms': ms,
            'runs': runs,
            'failures': [
              for (final r in runs)
                for (final f in r['failures'] as List) '${r['package']}:$f',
            ]..sort(),
            'exit_codes': [for (final r in runs) r['exit_code']],
          };
        }

        stage = 'baseline';
        final baseline = await run('baseline', null);
        row['baseline'] = baseline;
        if ((baseline['exit_codes'] as List).any((dynamic e) => e != 0)) {
          throw StateError('Complete baseline failed');
        }
        for (var pair = 0; pair < 3; pair++) {
          stage = 'selection';
          final watch = Stopwatch()..start();
          final selected = await command(
            selector,
            [
              'select',
              '--base',
              base,
              '--root',
              p.join(checkout.path, fixture['package'] as String),
              if (fixture['workspace_packages'] != null) '--workspace',
              for (final dynamic pkg
                  in fixture['workspace_packages'] as List? ?? []) ...[
                '--package',
                p.join(checkout.path, pkg as String),
              ],
            ],
            project,
            allowFailure: true,
          );
          watch.stop();
          await File(
            p.join(logs.path, 'pair-$pair-plan.stdout'),
          ).writeAsString(selected.stdout.toString());
          await File(
            p.join(logs.path, 'pair-$pair-plan.stderr'),
          ).writeAsString(selected.stderr.toString());
          if (selected.exitCode != 0) {
            throw StateError('Selector exit ${selected.exitCode}');
          }
          final plan =
              jsonDecode(selected.stdout.toString()) as Map<String, dynamic>;
          if (plan['base'] != base ||
              plan['head'] != head ||
              !['selected', 'full'].contains(plan['mode'])) {
            throw StateError('Unexpected plan history or mode');
          }
          final plannedPaths = (plan['changed_files'] as List).cast<String>();
          if (plannedPaths.length != paths.length ||
              !plannedPaths.toSet().containsAll(paths)) {
            throw StateError(
              'Tests or setup changed non-ignored selector inputs.',
            );
          }
          if (row['plan'] != null &&
              jsonEncode(row['plan']) != jsonEncode(plan)) {
            throw StateError('Selection changed across pairs');
          }
          row['plan'] = plan;
          stage = 'comparison';
          final selectedFirst = (index + pair).isEven;
          final first = await run(
            'pair-$pair-first',
            selectedFirst ? plan : null,
          );
          final second = await run(
            'pair-$pair-second',
            selectedFirst ? null : plan,
          );
          final targeted = selectedFirst ? first : second;
          final full = selectedFirst ? second : first;
          if (jsonEncode(targeted['failures']) !=
                  jsonEncode(full['failures']) ||
              (full['exit_codes'] as List).any((dynamic e) => e != 0) ||
              (targeted['exit_codes'] as List).any((dynamic e) => e != 0)) {
            throw StateError('Selected and complete outcomes disagree');
          }
          final selectorMs = watch.elapsedMicroseconds / 1000;
          (row['samples'] as List).add({
            'pair': pair,
            'order': selectedFirst ? 'selected,full' : 'full,selected',
            'selector_ms': selectorMs,
            'selected': targeted,
            'full': full,
            'selected_workflow_ms': selectorMs + (targeted['ms'] as double),
            'savings_percent':
                100 *
                (1 -
                    (selectorMs + (targeted['ms'] as double)) /
                        (full['ms'] as double)),
          });
          await save();
          stderr.writeln(
            '$id ${head.substring(0, 7)} pair ${pair + 1}: '
            '${plan['mode']}, ${(row['samples'] as List).last['savings_percent']}%',
          );
        }
        row['status'] = 'comparable';
      } catch (error) {
        row['status'] = '${stage}_failed';
        row['error'] = error.toString();
        stderr.writeln('$id ${head.substring(0, 7)} ${row['status']}: $error');
      }
      row['finished_at_utc'] = DateTime.now().toUtc().toIso8601String();
      await save();
    }
  }
  pilot['complete'] =
      chosen.length == definitions.length &&
      rows.length ==
          definitions.fold<int>(0, (n, f) => n + (f['count'] as int)) &&
      rows.every((dynamic r) => r['status'] != 'running');
  pilot['finished_at_utc'] = DateTime.now().toUtc().toIso8601String();
  await save();
  stdout.writeln(checkpoint.path);
}
