import 'dart:convert';
import 'dart:io';

import 'package:affected_tests/src/packages.dart';
import 'package:affected_tests/src/test_directory.dart';
import 'package:args/args.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'project.dart' show run, start;

Future<void> main(List<String> args) async {
  final options =
      (ArgParser()
            ..addFlag('workspace')
            ..addFlag('skip-full')
            ..addMultiOption('ignore', splitCommas: false)
            ..addOption(
              'runner',
              allowed: ['dart', 'flutter'],
              defaultsTo: 'dart',
            ))
          .parse(args);
  final [root, base, leaf, shared, test, full] = options.rest;
  final cwd = Directory(root).resolveSymbolicLinksSync();
  final repository = (await run('git', [
    'rev-parse',
    '--show-toplevel',
  ], cwd)).trim();
  final runner = options.option('runner')!;
  final ignores = options.multiOption('ignore').map(Glob.new).toList();
  final common = [
    '--base',
    base,
    if (options.flag('workspace')) '--workspace',
    for (final glob in ignores) '--ignore=${glob.pattern}',
  ];
  final selector = p.absolute('build', 'selector');
  final command = [
    runner,
    'test',
    if (runner == 'flutter') '--no-pub',
    '-j',
    '4',
    '--reporter=json',
  ];
  final rows = <Map<String, Object?>>[];
  for (final edit in {
    'leaf': leaf,
    'shared': shared,
    'test': test,
    'full': full,
  }.entries) {
    final file = File(p.join(cwd, edit.value));
    final path = p.relative(file.path, from: repository);
    final original = await file.readAsBytes();
    try {
      await file.writeAsBytes([10], mode: FileMode.append);
      final samples = <int>[];
      final rss = <int>[];
      String? reference;
      for (var i = 0; i < 6; i++) {
        final watch = Stopwatch()..start();
        final result = await start('/usr/bin/time', [
          '-l',
          selector,
          'select',
          ...common,
        ], cwd);
        samples.add(watch.elapsedMilliseconds);
        if (result.exitCode != 0) throw StateError(result.stderr as String);
        rss.add(
          int.parse(
            RegExp(
              r'(\d+)\s+maximum resident set size',
            ).firstMatch(result.stderr as String)![1]!,
          ),
        );
        reference ??= result.stdout as String;
        if (result.stdout != reference) {
          throw StateError('Unstable plan for $path');
        }
      }
      final plan = jsonDecode(reference!) as Map<String, dynamic>;
      if (jsonEncode(plan['changed_files']) != jsonEncode([path])) {
        throw StateError('Expected only $path, got ${plan['changed_files']}');
      }
      final packages = (plan['packages'] as List).cast<Map<String, dynamic>>();
      final count = packages.fold(
        0,
        (n, pkg) => n + (pkg['tests'] as List).length,
      );
      final total = packages.fold(
        0,
        (n, pkg) => n + (pkg['total_tests'] as int),
      );
      final selected = <int>[];
      final complete = <int>[];
      Future<void> measure(bool all) async {
        final watch = Stopwatch()..start();
        final output = await run(selector, [
          'run',
          ...common,
          if (all) '--full-on=**',
          '--',
          ...command,
        ], cwd);
        final ms = watch.elapsedMilliseconds;
        final events = LineSplitter.split(
          output,
        ).where((line) => line.startsWith('{')).map(jsonDecode);
        var suites = 0;
        var done = 0;
        final expected = packages
            .where(
              (pkg) => all || plan['mode'] == 'full'
                  ? (pkg['total_tests'] as int) > 0
                  : (pkg['tests'] as List).isNotEmpty,
            )
            .length;
        for (final event in events) {
          if (event['type'] == 'suite') suites++;
          if (event['type'] == 'done' && event['success'] == true) done++;
        }
        if (suites != (all ? total : count) || done != expected) {
          throw StateError(
            'Incomplete run for $path: $suites suites, $done completions',
          );
        }
        (all ? complete : selected).add(ms);
      }

      stderr.writeln('$path: ${plan['mode']} $count/$total ${plan['reason']}');
      for (var i = 0; i < 5; i++) {
        for (final all in [i.isOdd, i.isEven]) {
          if (options.flag('skip-full') && (all || count == total)) continue;
          if (!all && count == 0) continue;
          await measure(all);
        }
      }
      rows.add({
        'case': edit.key,
        'path': path,
        'base': plan['base'],
        'head': plan['head'],
        'mode': plan['mode'],
        'reason': plan['reason'],
        'selected': count,
        'total': total,
        'first_ms': samples.first,
        'warm_ms': samples.skip(1).toList(),
        'rss_bytes': rss,
        'run_ms': selected,
        'forced_full_ms': complete,
      });
    } finally {
      await file.writeAsBytes(original);
    }
  }
  final packages = await readPackages(
    Future.value(repository),
    options.flag('workspace') ? null : cwd,
    (path) => ignores.any((glob) => glob.matches(path)),
    TestDirectory('test'),
  );
  final scanned = {for (final package in packages) ...package.sources}.length;
  if (scanned < 5000) throw StateError('Only $scanned Dart files in scope');
  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert({
      'scanned': scanned,
      'packages': packages.length,
      'command': command,
      'cases': rows,
    }),
  );
}
