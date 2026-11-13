import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'history.dart' as history;
import 'src/execution.dart';

const head = '8ee9b1bd13f4864eaf2caeee77a59833a2af6906';
const target = 'common/lib/api_route_builder.dart';
const repository = 'https://github.com/localsend/localsend.git';
const roots = ['app', 'app/rust_builder', 'common'];
const cases = ['newline', 'regression'];
const basePath = "const _basePath = '/api/localsend';";
const brokenPath = "const _basePath = '/api/localsend-broken';";
const protocol = {
  'registered_before_selection': true,
  'target': target,
  'head': head,
  'cases': {
    'newline': 'Append one newline to the original source.',
    'regression':
        'Replace the sole base-path constant with /api/localsend-broken.',
  },
  'repetitions': 3,
  'scope': ['--workspace', '--root', 'app', '--package', 'common'],
  'base': 'HEAD',
  'boundary':
      'app Flutter tests plus common Dart tests; zero-test plugin prepared only',
  'timing':
      'Fresh selector plus sequential runner process times, including startup and compilation',
  'training': 'None',
  'sample':
      'One deliberately isolated production source file; not historical frequency',
};

Future<String> sha256(String path) async => (await command('shasum', [
  '-a',
  '256',
  path,
], Directory.current.path)).stdout.toString().split(' ').first;

Future<Map<String, Object?>> inputs() async {
  final result = <String, Object?>{};
  for (final path in [
    'bench/localsend_source.dart',
    'bench/history.dart',
    'bench/src/execution.dart',
    'pubspec.yaml',
    'pubspec.lock',
  ]) {
    result[path] = {
      'sha256': await sha256(path),
      'contents': await File(path).readAsString(),
    };
  }
  return result;
}

Map<String, String> locksFrom(Map<String, dynamic> snapshot) {
  for (final key in [
    'localsend_source',
    'history_initial_pilot',
    'history_pilot',
  ]) {
    final section = snapshot[key] as Map<String, dynamic>?;
    if (section == null) continue;
    if (key == 'localsend_source' && section['head'] == head) {
      return (section['lockfiles'] as Map).cast<String, String>();
    }
    for (final row in (section['cases'] as List? ?? [])) {
      if (row['project'] == 'localsend' &&
          row['head'] == head &&
          row['lockfiles'] != null) {
        return (row['lockfiles'] as Map).cast<String, String>();
      }
    }
  }
  throw StateError('No exact LocalSend endpoint locks in supplied snapshot');
}

Future<void> requireClean(String checkout) async {
  final status = await command('git', [
    'status',
    '--porcelain',
    '--untracked-files=all',
  ], checkout);
  if (status.stdout.toString().isNotEmpty) {
    throw StateError('Consumer inputs changed: ${status.stdout}');
  }
}

Map<String, Object?> auditReport(String output) {
  final events = const LineSplitter()
      .convert(output)
      .where((line) => line.startsWith('{'))
      .map((line) => jsonDecode(line) as Map<String, dynamic>)
      .toList();
  if (events.first['type'] != 'start' || events.last['type'] != 'done') {
    throw StateError('Report is not bounded by start/done');
  }
  final suiteIds = <int>{};
  final tests = <int, int>{};
  final done = <int>{};
  var actualTests = 0;
  var loaders = 0;
  for (final event in events) {
    switch (event['type']) {
      case 'suite':
        if (!suiteIds.add(event['suite']['id'] as int)) {
          throw StateError('Duplicate suite ID');
        }
      case 'testStart':
        final test = event['test'] as Map<String, dynamic>;
        final id = test['id'] as int;
        if (!suiteIds.contains(test['suiteID']) || tests.containsKey(id)) {
          throw StateError('Unknown suite or duplicate test ID');
        }
        tests[id] = event['time'] as int;
        if ((test['name'] as String).startsWith('loading ')) {
          loaders++;
        } else {
          actualTests++;
        }
      case 'testDone':
        final id = event['testID'] as int;
        if (!tests.containsKey(id) ||
            !done.add(id) ||
            (event['time'] as int) < tests[id]!) {
          throw StateError('Invalid test completion');
        }
      case 'error':
        if (!tests.containsKey(event['testID'])) {
          throw StateError('Unattributed report error');
        }
    }
  }
  if (tests.length != done.length) throw StateError('Unfinished tests');
  return {
    'actual_tests': actualTests,
    'loading_tests': loaders,
    'start_events': 1,
    'done_events': 1,
    'unique_ids_and_terminal_events': true,
  };
}

Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption('phase', allowed: ['prepare', 'measure'], mandatory: true)
    ..addOption('output', mandatory: true)
    ..addOption('sdk-root', mandatory: true)
    ..addOption('locks', mandatory: true);
  final options = parser.parse(arguments);
  if (options.rest.isNotEmpty) throw ArgumentError(parser.usage);
  final project = Directory.current.path;
  final output = Directory(p.absolute(options.option('output')!));
  if (!p.basename(output.path).startsWith('.localsend-source-') ||
      !p.isWithin(p.join(project, 'build', 'bench'), output.path)) {
    throw ArgumentError(
      'Output must be hidden build/bench/.localsend-source-*',
    );
  }
  await output.create(recursive: true);
  final checkpoint = File(p.join(output.path, 'results.json'));
  final checkout = p.join(output.path, '.localsend');
  final sdk = p.absolute(options.option('sdk-root')!);
  final flutter = p.join(
    sdk,
    'bin',
    Platform.isWindows ? 'flutter.bat' : 'flutter',
  );
  final dart = p.join(sdk, 'bin', Platform.isWindows ? 'dart.bat' : 'dart');
  final selector = p.join(output.path, 'selector');
  final locksPath = p.absolute(options.option('locks')!);
  final locks = locksFrom(
    jsonDecode(await File(locksPath).readAsString()) as Map<String, dynamic>,
  );
  if (locks.length != 3 ||
      !roots.every((r) => locks.containsKey('$r/pubspec.lock'))) {
    throw StateError('Expected exactly app/common/plugin locks');
  }
  final inputState = await inputs();
  final dirty = await command('git', [
    'status',
    '--porcelain',
    '--',
    'lib',
    'bin',
    'pubspec.yaml',
  ], project);
  if (dirty.stdout.toString().isNotEmpty) {
    throw StateError('Dirty selector source');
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
  Future<void> save(Map<String, dynamic> data) async {
    await checkpoint.writeAsString(
      history.encoder.convert({'localsend_source': data}),
    );
  }

  Future<Map<String, Object?>> logged(
    String label,
    String tool,
    List<String> args,
    String cwd,
  ) async {
    final watch = Stopwatch()..start();
    final result = await command(tool, args, cwd, allowFailure: true);
    watch.stop();
    await File(
      p.join(output.path, '$label.stdout'),
    ).writeAsString('${result.stdout}');
    await File(
      p.join(output.path, '$label.stderr'),
    ).writeAsString('${result.stderr}');
    final row = <String, Object?>{
      'command': [tool, ...args],
      'working_directory': cwd,
      'exit_code': result.exitCode,
      'ms': watch.elapsedMicroseconds / 1000,
    };
    await File(
      p.join(output.path, '$label.process.json'),
    ).writeAsString(history.encoder.convert(row));
    if (result.exitCode != 0) throw StateError('$label failed: see raw logs');
    return row;
  }

  if (options.option('phase') == 'prepare') {
    if (checkpoint.existsSync()) throw StateError('Use a new output directory');
    final data = <String, dynamic>{
      'complete': false,
      'phase': 'preparing',
      'head': head,
      'repository': repository,
      'protocol': protocol,
      'registered_at_utc': DateTime.now().toUtc().toIso8601String(),
      'selector_revision': revision,
      'selector_dart': Platform.version,
      'sdk_root': sdk,
      'selector_lockfile': await File('pubspec.lock').readAsString(),
      'input_contents': inputState,
      'lockfiles': locks,
      'lock_snapshot_sha256': await sha256(locksPath),
      'platform': Platform.operatingSystemVersion,
      'selector_checkout_commit': (await command('git', [
        'rev-parse',
        'HEAD',
      ], project)).stdout.toString().trim(),
      'preparation': <String, Object?>{},
      'cases': <Object?>[],
    };
    await save(data);
    final prep = data['preparation'] as Map<String, Object?>;
    if (!Directory(checkout).existsSync()) {
      prep['clone'] = await logged('clone', 'git', [
        'clone',
        '--quiet',
        '--filter=blob:none',
        '--no-checkout',
        repository,
        checkout,
      ], project);
    } else {
      prep['clone'] = {
        'reused_prepared_git_clone': true,
        'note': 'Clone completed before harness preparation; see clone log.',
      };
    }
    await logged('checkout', 'git', [
      'checkout',
      '--quiet',
      '--detach',
      head,
    ], checkout);
    if ((await command('git', [
          'remote',
          'get-url',
          'origin',
        ], checkout)).stdout.toString().trim() !=
        repository) {
      throw StateError('Unexpected origin');
    }
    data['sdk_versions'] = jsonDecode(
      (await command(flutter, [
        '--version',
        '--machine',
      ], project)).stdout.toString(),
    );
    data['consumer_dart'] = (await command(dart, [
      '--version',
    ], project)).stdout.toString().trim();
    for (final root in roots) {
      final path = p.join(checkout, root, 'pubspec.lock');
      await File(path).writeAsString(locks['$root/pubspec.lock']!);
    }
    for (final root in roots) {
      prep['pub_$root'] =
          await logged('pub-${root.replaceAll('/', '_')}', '/usr/bin/env', [
            '-u',
            'DART_ROOT',
            '-u',
            'FLUTTER_ROOT',
            root == 'common' ? dart : flutter,
            'pub',
            'get',
            '--enforce-lockfile',
          ], p.join(checkout, root));
    }
    final inventories = <String, Object?>{};
    final lockHashes = <String, String>{};
    for (final root in roots) {
      final path = p.join(checkout, root, 'pubspec.lock');
      if (await File(path).readAsString() != locks['$root/pubspec.lock']) {
        throw StateError('Lock changed at $root');
      }
      lockHashes['$root/pubspec.lock'] = await sha256(path);
      inventories[root] = history.inventory(p.join(checkout, root)).toList()
        ..sort();
    }
    if ((inventories['app'] as List).length != 10 ||
        (inventories['common'] as List).length != 3 ||
        (inventories['app/rust_builder'] as List).isNotEmpty) {
      throw StateError('Endpoint inventory differs');
    }
    data['inventories'] = inventories;
    data['lockfile_sha256'] = lockHashes;
    await requireClean(checkout);
    final source = await File(p.join(checkout, target)).readAsString();
    if (basePath.allMatches(source).length != 1) {
      throw StateError('Target constant differs');
    }
    data['original_target_sha256'] = await sha256(p.join(checkout, target));
    prep['compile'] = await logged('compile', Platform.resolvedExecutable, [
      'compile',
      'exe',
      'bin/dart_affected.dart',
      '-o',
      selector,
    ], project);
    data['selector_binary_sha256'] = await sha256(selector);
    data['phase'] = 'prepared';
    await save(data);
    stdout.writeln(checkpoint.path);
    return;
  }

  final data =
      (jsonDecode(await checkpoint.readAsString())
              as Map<String, dynamic>)['localsend_source']
          as Map<String, dynamic>;
  if (data['phase'] != 'prepared' ||
      data['sdk_root'] != sdk ||
      data['selector_revision'] != revision ||
      data['selector_dart'] != Platform.version ||
      jsonEncode(data['input_contents']) != jsonEncode(inputState) ||
      jsonEncode(data['lockfiles']) != jsonEncode(locks) ||
      data['selector_binary_sha256'] != await sha256(selector)) {
    throw StateError('Prepared harness, selector, SDK, or locks differ');
  }
  final currentSdk =
      jsonDecode(
            (await command(flutter, [
              '--version',
              '--machine',
            ], project)).stdout.toString(),
          )
          as Map<String, dynamic>;
  for (final field in [
    'frameworkVersion',
    'frameworkRevision',
    'engineRevision',
    'dartSdkVersion',
  ]) {
    if (currentSdk[field] != data['sdk_versions'][field]) {
      throw StateError('Consumer SDK identity changed: $field');
    }
  }
  final currentDart = (await command(dart, [
    '--version',
  ], project)).stdout.toString().trim();
  if (currentDart != data['consumer_dart']) {
    throw StateError('Consumer Dart SDK identity changed');
  }
  await requireClean(checkout);
  if ((await command('git', [
        'rev-parse',
        'HEAD',
      ], checkout)).stdout.toString().trim() !=
      head) {
    throw StateError('Consumer HEAD differs');
  }
  final sourceFile = File(p.join(checkout, target));
  final original = await sourceFile.readAsString();
  if (await sha256(sourceFile.path) != data['original_target_sha256']) {
    throw StateError('Original target differs');
  }
  Future<Map<String, Object?>> run(
    String label,
    Map<String, dynamic>? plan,
  ) async {
    final runs = <Map<String, Object?>>[];
    var ms = 0.0;
    for (final root in ['app', 'common']) {
      final package = p.join(checkout, root);
      var tests = history.inventory(package);
      if (plan?['mode'] == 'selected') {
        final group = (plan!['packages'] as List).singleWhere(
          (dynamic g) => g['root'] == root,
        );
        tests = (group['tests'] as List).cast<String>().toSet();
        if (tests.isEmpty) continue;
      }
      final args = [
        'test',
        if (root == 'app') '--no-pub',
        '--reporter',
        'json',
        if (plan?['mode'] == 'selected') ...tests.toList()..sort(),
      ];
      final reportLabel = '$label-$root';
      final result = await history.timedTests(
        '/usr/bin/env',
        [
          '-u',
          'DART_ROOT',
          '-u',
          'FLUTTER_ROOT',
          root == 'app' ? flutter : dart,
          ...args,
        ],
        package,
        tests,
        output,
        reportLabel,
      );
      final audit = auditReport(
        await File(p.join(output.path, '$reportLabel.stdout')).readAsString(),
      );
      final row = {
        'package': root,
        ...result,
        ...audit,
        'stdout': '$reportLabel.stdout',
        'stderr': '$reportLabel.stderr',
      };
      await File(
        p.join(output.path, '$reportLabel.process.json'),
      ).writeAsString(history.encoder.convert(row));
      runs.add(row);
      ms += result['ms'] as double;
    }
    return {
      'ms': ms,
      'runs': runs,
      'actual_tests': runs.fold<int>(
        0,
        (n, r) => n + (r['actual_tests'] as int),
      ),
      'failures': [
        for (final r in runs)
          for (final f in r['failures'] as List) '${r['package']}:$f',
      ]..sort(),
      'exit_codes': [for (final r in runs) r['exit_code']],
    };
  }

  void compare(
    Map<String, Object?> selected,
    Map<String, Object?> complete,
    Map<String, Object?> reference,
  ) {
    if (jsonEncode(selected['failures']) != jsonEncode(reference['failures']) ||
        jsonEncode(complete['failures']) != jsonEncode(reference['failures'])) {
      throw StateError(
        'Selected/complete failure identities disagree with independent reference',
      );
    }
    for (final result in [selected, complete]) {
      for (final r in result['runs'] as List) {
        final expected = (reference['runs'] as List).singleWhere(
          (dynamic v) => v['package'] == r['package'],
        );
        if (r['exit_code'] != expected['exit_code'] || r['skipped'] != 0) {
          throw StateError('Selected/complete runner outcomes disagree');
        }
      }
    }
  }

  try {
    data['phase'] = 'measuring';
    data['measurement_started_at_utc'] = DateTime.now()
        .toUtc()
        .toIso8601String();
    await save(data);
    final baseline = await run('baseline', null);
    data['baseline'] = baseline;
    if ((baseline['exit_codes'] as List).any((dynamic v) => v != 0) ||
        baseline['actual_tests'] != 58 ||
        (baseline['runs'] as List).any((dynamic r) => r['skipped'] != 0)) {
      throw StateError('Unmodified complete baseline must pass all 58 tests');
    }
    await requireClean(checkout);
    for (var index = 0; index < cases.length; index++) {
      final id = cases[index];
      final row = <String, dynamic>{
        'id': id,
        'changed_files': [target],
        'samples': <Object?>[],
        'status': 'running',
      };
      (data['cases'] as List).add(row);
      await sourceFile.writeAsString(
        id == 'newline'
            ? '$original\n'
            : original.replaceFirst(basePath, brokenPath),
      );
      try {
        row['diff'] = (await command('git', [
          'diff',
          '--',
          target,
        ], checkout)).stdout.toString();
        row['edited_source_sha256'] = await sha256(sourceFile.path);
        final reference = id == 'newline'
            ? baseline
            : await run('$id-independent-complete', null);
        row['independent_reference'] = id == 'newline' ? 'baseline' : reference;
        if (id == 'regression' &&
            ((reference['failures'] as List).isEmpty ||
                (reference['exit_codes'] as List).first != 1)) {
          throw StateError(
            'Injected regression must fail existing complete tests',
          );
        }
        for (var pair = 0; pair < 3; pair++) {
          Map<String, dynamic>? plan;
          var selectorMs = 0.0;
          Future<Map<String, Object?>> selected() async {
            final watch = Stopwatch()..start();
            final selection = await command(
              selector,
              [
                'select',
                '--base',
                'HEAD',
                '--workspace',
                '--root',
                'app',
                '--package',
                'common',
              ],
              checkout,
              allowFailure: true,
            );
            watch.stop();
            selectorMs = watch.elapsedMicroseconds / 1000;
            final label = '$id-pair-$pair-plan';
            await File(
              p.join(output.path, '$label.stdout'),
            ).writeAsString('${selection.stdout}');
            await File(
              p.join(output.path, '$label.stderr'),
            ).writeAsString('${selection.stderr}');
            if (selection.exitCode != 0) {
              throw StateError('Selector exited ${selection.exitCode}');
            }
            plan =
                jsonDecode(selection.stdout.toString()) as Map<String, dynamic>;
            if (plan!['base'] != head ||
                plan!['head'] != head ||
                !['full', 'selected'].contains(plan!['mode']) ||
                jsonEncode(plan!['changed_files']) != jsonEncode([target]) ||
                plan!['total_tests'] != 13) {
              throw StateError('Unexpected plan');
            }
            final groups = (plan!['packages'] as List)
                .cast<Map<String, dynamic>>();
            if (jsonEncode(groups.map((g) => g['root']).toList()) !=
                jsonEncode(roots)) {
              throw StateError('Unexpected package scope');
            }
            for (final group in groups) {
              final expected = history.inventory(
                p.join(checkout, group['root'] as String),
              );
              final paths = (group['tests'] as List).cast<String>();
              if (paths.toSet().length != paths.length ||
                  !expected.containsAll(paths) ||
                  group['total_tests'] != expected.length) {
                throw StateError('Invalid package inventory');
              }
            }
            if (row['plan'] != null &&
                jsonEncode(row['plan']) != jsonEncode(plan)) {
              throw StateError('Plan changed between pairs');
            }
            row['plan'] = plan;
            return run('$id-pair-$pair-selected', plan);
          }

          final selectedFirst = (index + pair).isEven;
          final first = selectedFirst
              ? await selected()
              : await run('$id-pair-$pair-complete', null);
          final second = selectedFirst
              ? await run('$id-pair-$pair-complete', null)
              : await selected();
          final targeted = selectedFirst ? first : second;
          final full = selectedFirst ? second : first;
          compare(targeted, full, reference);
          final workflowMs = selectorMs + (targeted['ms'] as double);
          (row['samples'] as List).add({
            'pair': pair + 1,
            'order': selectedFirst ? 'selected,complete' : 'complete,selected',
            'selector_ms': selectorMs,
            'selected': targeted,
            'complete': full,
            'selected_workflow_ms': workflowMs,
            'savings_percent': 100 * (1 - workflowMs / (full['ms'] as double)),
            'failure_identities_match_independent_complete': true,
          });
          await save(data);
          stderr.writeln(
            '$id pair ${pair + 1}: ${(row['samples'] as List).last['savings_percent']}%',
          );
        }
        row['status'] = 'comparable';
      } finally {
        await sourceFile.writeAsString(original);
        await requireClean(checkout);
      }
    }
    for (final root in roots) {
      if (await File(p.join(checkout, root, 'pubspec.lock')).readAsString() !=
          locks['$root/pubspec.lock']) {
        throw StateError('Consumer lock changed');
      }
    }
    data['complete'] = true;
    data['phase'] = 'complete';
  } catch (error) {
    data['error'] = error.toString();
    data['phase'] = 'failed';
    rethrow;
  } finally {
    await sourceFile.writeAsString(original);
    data['measurement_finished_at_utc'] = DateTime.now()
        .toUtc()
        .toIso8601String();
    await save(data);
  }
  stdout.writeln(checkpoint.path);
}
