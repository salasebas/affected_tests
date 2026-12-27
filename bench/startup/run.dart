import 'dart:convert';
import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;

import '../project.dart' as bench;
import 'profile.dart';

const baseline = 'f62fa2b5c738ce3552f3dd42d05134832f159381';
const rounds = 40;
const profileRounds = 20;

final dart = Platform.resolvedExecutable;

Future<void> main(List<String> refs) async {
  final repository = Directory.current.path;
  final locks = p.absolute('bench/locks');
  final unrelated = File('bench/path_unrelated.txt').readAsLinesSync().toSet();
  Directory.current = await Directory(
    'build/startup80',
  ).create(recursive: true);
  final batch = (await Directory.current.createTemp('run-')).path;
  stderr.writeln('Writing to $batch');
  final projects = [bench.streams, bench.editor];
  for (final project in projects) {
    await bench.fetch(project);
    await bench.checkout(project, locks: locks);
  }
  final builds = {
    for (final (i, ref) in (refs.isEmpty ? [baseline] : refs).indexed)
      'v$i': await prepare(repository, '$batch/v$i', ref),
  };
  final samples = <Map<String, Object>>[];
  final results = <Map<String, Object>>[];
  final plans = <String, Object>{};
  for (final project in projects) {
    final tests = Directory('${project.root}/test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('_test.dart'))
        .map((f) => p.relative(f.path, from: project.root))
        .toSet();
    final importers = tests.difference(
      project == bench.streams ? {'test/from_handlers_test.dart'} : unrelated,
    );
    for (final (label, path, expected) in [
      ('clean', '', <String>{}),
      ('test', project.test, {project.test}),
      ('source', project.source, importers),
    ]) {
      final key = '${project.name}-$label';
      final file = File(p.join(project.root, path));
      final original = path.isEmpty ? null : file.readAsStringSync();
      try {
        if (original != null) {
          file.writeAsStringSync(
            path == project.test
                ? '$original\n'
                : original.replaceFirst(project.before, project.after),
          );
        }
        final plan = await measure(
          project,
          key,
          batch,
          builds.keys,
          samples,
          results,
        );
        final package = (plan['packages'] as List).single as Map;
        final changed = [
          if (path.isNotEmpty) p.relative(file.path, from: project.checkout),
        ];
        if (plan['mode'] != 'selected' ||
            plan['base'] != project.revision ||
            plan['head'] != project.revision ||
            jsonEncode(plan['changed_files']) != jsonEncode(changed) ||
            package['name'] != project.name ||
            package['root'] != project.package ||
            package['total_tests'] != tests.length ||
            jsonEncode(package['tests']) !=
                jsonEncode(expected.toList()..sort())) {
          throw StateError('Unexpected plan for $key: $plan');
        }
        plans[key] = plan;
      } finally {
        if (original != null) file.writeAsStringSync(original);
      }
    }
    final status = await bench.git(project, ['status', '--porcelain']);
    if (status.isNotEmpty) throw StateError(status);
  }
  final columns = samples.expand((row) => row.keys).toSet();
  final csv = File('$batch/samples.csv').openWrite()
    ..writeln(columns.join(','));
  for (final row in samples) {
    csv.writeln(columns.map((key) => row[key] ?? '').join(','));
  }
  await csv.close();
  void write(String name, Object data) => File(
    '$batch/$name.json',
  ).writeAsStringSync('${const JsonEncoder.withIndent("  ").convert(data)}\n');
  write('plans', plans);
  write('results', {
    'selectors': builds,
    'dart': Platform.version,
    'flutter': (await bench.run('flutter', [
      '--version',
    ], batch)).split('\n').first,
    'git': (await bench.run('git', ['--version'], batch)).trim(),
    'system': Platform.operatingSystemVersion,
    'processors': Platform.numberOfProcessors,
    'warm_rounds': rounds,
    'profile_rounds': profileRounds,
    'results': results,
  });
}

Future<Map<String, dynamic>> measure(
  bench.Project project,
  String key,
  String batch,
  Iterable<String> selectors,
  List<Map<String, Object>> samples,
  List<Map<String, Object>> results,
) async {
  String? reference;
  final select = ['select', '--base', project.revision, '--root', project.root];
  for (final (build, count) in [
    ('plain', rounds),
    ('profile', profileRounds),
  ]) {
    final commands = <(String, String), List<String>>{};
    for (final id in selectors) {
      final template = '$batch/$id-$build';
      final cwd = (await Directory('$template-$key').create()).path;
      for (final name in ['pubspec.yaml', 'pubspec.lock']) {
        await File('$template/$name').copy('$cwd/$name');
      }
      await resolve(cwd);
      commands[(id, 'dart')] = [dart, 'run', 'affected_tests', ...select];
      if (build == 'plain') {
        commands[(id, 'kernel')] = [dart, '$template/selector.dill', ...select];
      }
      commands[(id, 'aot')] = ['$template/selector', ...select];
    }
    final trials = {
      for (final command in commands.keys) command: <Map<String, int>>[],
    };
    final methods = commands.keys.map((key) => key.$2).toSet();
    final ids = selectors.toList();
    for (var i = 0; i <= count; i++) {
      final order = i.isEven ? ids : ids.reversed;
      for (final command in [
        for (final method in methods)
          for (final id in order) (id, method),
      ]) {
        final (id, method) = command;
        final [executable, ...args] = commands[command]!;
        final cwd = '$batch/$id-$build-$key';
        final watch = Stopwatch()..start();
        final launch = DateTime.now().microsecondsSinceEpoch;
        final process = await bench.start(executable, args, cwd);
        final elapsed = watch.elapsedMicroseconds;
        final output = process.stdout as String;
        if (process.exitCode != 0) {
          throw StateError('${process.stderr}\n$output');
        }
        reference ??= output;
        if (reference != output) {
          throw StateError(
            'Plan changed for $key $id $method $i\n$reference\n$output',
          );
        }
        final row = {
          'wall': elapsed,
          if (build == 'profile') ...phases(process.stderr as String, launch),
        };
        trials[command]!.add(row);
        samples.add({
          'selector': id,
          'case': key,
          'build': build,
          'round': i,
          'method': method,
          ...row,
        });
      }
    }
    for (final MapEntry(key: (id, method), value: rows) in trials.entries) {
      final result = {
        'selector': id,
        'case': key,
        'build': build,
        'method': method,
        ...summarize(rows),
      };
      results.add(result);
      stderr.writeln(jsonEncode(result));
    }
  }
  return jsonDecode(reference!) as Map<String, dynamic>;
}

Map<String, Object> summarize(List<Map<String, int>> rows) {
  final warm = rows.skip(1);
  List<int> sorted(String key) => warm.map((row) => row[key]!).toList()..sort();
  double median(List<int> values) =>
      (values[(values.length - 1) ~/ 2] + values[values.length ~/ 2]) / 2;
  return {
    'first_us': rows.first['wall']!,
    'median_us': {for (final key in rows.first.keys) key: median(sorted(key))},
    'p95_us': sorted('wall')[(warm.length * .95).ceil() - 1],
  };
}

Map<String, int> phases(String output, int launch) {
  final t = (jsonDecode(output) as Map).cast<String, int>();
  final durations = {
    'startup': t['entry']! - launch,
    'setup': t['git']!,
    'git': t['gitDone']! - t['git']!,
    'refs': t['refs']! - t['git']!,
    'toScan': t['scan']! - t['git']!,
    'packages': t['scan']! - t['packages']!,
    'discovery': t['parse']! - t['scan']!,
    'parse': t['walk']! - t['parse']!,
    'walk': t['built']! - t['walk']!,
    'wait': t['joined']! - t['built']!,
    'selection': t['selected']! - t['joined']!,
    'plan': t['plan']! - t['selected']!,
    'json': t['json']! - t['plan']!,
  };
  if (durations.values.any((time) => time < 0) ||
      t['gitDone']! > t['joined']!) {
    throw StateError('Invalid phase order: $output');
  }
  return durations;
}

Future<String> resolve(String directory) => bench.run(dart, [
  'pub',
  'get',
  '--enforce-lockfile',
  '--no-example',
], directory);

Future<Map<String, Object>> prepare(
  String repository,
  String prefix,
  String ref,
) async {
  final revision = (await bench.run('git', [
    'rev-parse',
    '--verify',
    '--end-of-options',
    '$ref^{commit}',
  ], repository)).trim();
  final consumer = (await Directory('$prefix-plain').create()).path;
  final profile = (await Directory('$prefix-profile').create()).path;
  final probe = (await Directory('$prefix-probe').create()).path;
  const manifest = '''name: startup_trial
environment:
  sdk: ^3.8.0
dev_dependencies:
  affected_tests:
''';
  File('$consumer/pubspec.yaml').writeAsStringSync('''$manifest    git:
      url: ../../../..
      ref: $revision
''');
  final lock = File(
    '$repository/bench/startup/selector.lock',
  ).readAsStringSync().replaceAll(baseline, revision);
  File('$consumer/pubspec.lock').writeAsStringSync(lock);
  await bench.run(dart, ['pub', 'get', '--no-example'], consumer);
  Set<String?> hashes(String lock) => {
    for (final match in RegExp('sha256: .*').allMatches(lock)) match[0],
  };
  final resolved = File('$consumer/pubspec.lock').readAsStringSync();
  if (!hashes(lock).containsAll(hashes(resolved))) {
    throw StateError('selector.lock lacks a dependency of $revision.');
  }
  const config = '.dart_tool/package_config.json';
  final packages = await loadPackageConfig(File('$consumer/$config'));
  final source = p.fromUri(packages['affected_tests']!.root);
  await bench.run('cp', [
    '-R',
    '$source/bin',
    '$source/lib',
    '$source/pubspec.yaml',
    probe,
  ], consumer);
  instrument(probe);
  File(
    '$profile/pubspec.yaml',
  ).writeAsStringSync('$manifest    path: ../${p.basename(probe)}\n');
  File('$profile/pubspec.lock').writeAsStringSync(lock);
  await bench.run(dart, ['pub', 'get', '--offline'], profile);
  String dependencyGraph(String directory) {
    final file = File('$directory/.dart_tool/package_graph.json');
    final graph = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final packages = (graph['packages'] as List).cast<Map<String, dynamic>>();
    packages.sort(
      (a, b) => (a['name'] as String).compareTo(b['name'] as String),
    );
    return jsonEncode(graph);
  }

  if (dependencyGraph(consumer) != dependencyGraph(profile)) {
    throw StateError('Profile dependency versions differ.');
  }

  Future<int> compile(String cwd, String root, {bool kernel = false}) async {
    final timer = Stopwatch()..start();
    await bench.run(dart, [
      'compile',
      if (kernel) ...['kernel', '--no-link-platform'] else 'exe',
      '--packages=$config',
      '$root/bin/affected_tests.dart',
      '-o',
      kernel ? 'selector.dill' : 'selector',
    ], cwd);
    return timer.elapsedMicroseconds;
  }

  final duration = await compile(consumer, source);
  final kernel = await compile(consumer, source, kernel: true);
  await compile(profile, probe);
  final inputs = await bench.run('git', [
    'ls-tree',
    revision,
    'bin',
    'lib',
    'pubspec.yaml',
  ], repository);
  return {
    'revision': revision,
    'inputs': LineSplitter.split(inputs).toList(),
    'compile_us': duration,
    'kernel_compile_us': kernel,
  };
}
