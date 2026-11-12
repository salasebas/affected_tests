import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'run.dart' show fixtures;
import 'src/execution.dart';

Future<void> main(List<String> args) async {
  if (args.length < 2 ||
      args.length > 3 ||
      (args.length == 3 &&
          !fixtures.any((fixture) => fixture.name == args[2]))) {
    stderr.writeln(
      'Usage: dart run bench/balance.dart <prepared disposable package> <output.json> [appflowy_editor|args]',
    );
    exitCode = 64;
    return;
  }
  final project = Directory.current.path;
  final root = await Directory(args.first).resolveSymbolicLinks();
  final fixture = fixtures.firstWhere(
    (fixture) =>
        fixture.name == (args.length == 3 ? args[2] : 'appflowy_editor'),
  );
  final revision = fixture.revision;
  final flutter = fixture.runner == 'flutter';
  final head = await command('git', ['rev-parse', 'HEAD'], root);
  if ((head.stdout as String).trim() != revision) {
    throw StateError('Wrong fixture revision.');
  }
  final preparation = Stopwatch()..start();
  await command(fixture.runner, ['pub', 'get'], root);
  if (fixture.restoreAfterPubGet.isNotEmpty) {
    await command('git', [
      'restore',
      '--',
      ...fixture.restoreAfterPubGet,
    ], root);
  }
  preparation.stop();
  final leaf = File(p.join(root, fixture.leaf));
  final original = await leaf.readAsString();
  await leaf.writeAsString('$original\n');
  final executable = p.join(project, 'build/bench/balance-selector');
  await command(Platform.resolvedExecutable, [
    'compile',
    'exe',
    'bin/dart_affected.dart',
    '-o',
    executable,
  ], project);
  final history = File(p.join(root, '.dart_tool/balance-history.json'));
  final samples = <Map<String, Object?>>[];
  Future<void> run(int shards, {bool training = false}) async {
    final watch = Stopwatch()..start();
    final result = await command(executable, [
      'run',
      '--base',
      revision,
      '--root',
      root,
      if (shards > 0) ...[
        '--timings',
        history.path,
        '--shards',
        '$shards',
        '--concurrency',
        '4',
      ],
      '--',
      fixture.runner,
      'test',
      if (flutter) '--no-pub',
      '--reporter=json',
      if (shards == 0) '--concurrency=4',
    ], root);
    watch.stop();
    final failures = <String>[];
    var passed = 0;
    for (final line in const LineSplitter().convert(result.stdout as String)) {
      if (!line.startsWith('{')) continue;
      final event = jsonDecode(line) as Map;
      if (event['type'] == 'testDone' &&
          event['hidden'] == false &&
          event['skipped'] == false) {
        if (event['result'] != 'success') failures.add(line);
        passed++;
      }
    }
    if (failures.isNotEmpty || passed == 0) {
      throw StateError('Unexpected tests.');
    }
    final plan = jsonDecode((result.stderr as String).split('\n').first) as Map;
    if (plan['mode'] != 'selected' ||
        (plan['tests'] as List).length != (flutter ? 181 : 9)) {
      throw StateError('Unexpected selection.');
    }
    samples.add({
      'training': training,
      'shards': shards,
      'concurrency': 4,
      'end_to_end_ms': watch.elapsedMicroseconds / 1000,
      'passed': passed,
      'selected_files': plan['tests'],
      'exit_code': result.exitCode,
      'scheduling': const LineSplitter()
          .convert(result.stderr as String)
          .where((line) => line.startsWith('{"groups":'))
          .map(jsonDecode)
          .toList(),
      'history_updated':
          shards > 0 &&
          !(result.stderr as String).contains('history unchanged') &&
          !(result.stderr as String).contains('cannot save timings'),
    });
    stderr.writeln(
      'shards=$shards training=$training ${watch.elapsedMilliseconds}ms passed=$passed',
    );
  }

  try {
    await run(1, training: true);
    if (!await history.exists()) {
      throw StateError('Training produced no timings.');
    }
    final trained = await history.readAsString();
    for (final order
        in flutter
            ? [
                [0, 1],
                [1, 0],
                [0, 1],
              ]
            : [
                [0, 1, 2, 4],
                [1, 2, 4, 0],
                [2, 4, 0, 1],
              ]) {
      for (final shards in order) {
        await history.writeAsString(trained);
        await run(shards);
      }
    }
    final version = await command(fixture.runner, ['--version'], root);
    await File(args[1]).writeAsString(
      '${const JsonEncoder.withIndent('  ').convert({'fixture': fixture.name, 'revision': revision, 'runner_version': version.stdout, 'preparation_ms': preparation.elapsedMicroseconds / 1000, 'preparation_scope': 'pub get and restore lint rewrites in an already cloned checkout; excludes initial clone, first dependency download, SDK install and selector compilation', 'timing_history': jsonDecode(trained), 'samples': samples})}\n',
    );
  } finally {
    await leaf.writeAsString(original);
  }
}
