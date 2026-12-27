import 'dart:convert';
import 'dart:io';

import '../project.dart';
import '../replay.dart';
import '../test_results.dart';

final output = Directory('build/ordering').absolute;

Future<TestResults> clean(Project project, List<String> args) async {
  final result = await start(project.runner, [
    'test',
    if (project == editor) '--no-pub',
    '-j',
    '4',
    '-r',
    'json',
    ...args,
  ], project.root);
  return readTestResults(project.root, result, passes: true);
}

Map<String, List<int>> lcov(File file) {
  final hits = <String, List<int>>{};
  late String source;
  for (final line in file.readAsLinesSync()) {
    if (line.startsWith('SF:')) source = line.substring(3);
    if (line.startsWith('DA:')) {
      final pair = line.substring(3).split(',');
      if (int.parse(pair[1]) > 0) {
        (hits[source] ??= []).add(int.parse(pair.first));
      }
    }
  }
  return hits;
}

Future<void> trainEditor() async {
  final watch = Stopwatch()..start();
  final full = await clean(editor, []);
  verifyFailures('Clean files', testFiles(editor.root), full.files);
  print('Clean editor ${watch.elapsedMilliseconds} ms');
  final files = full.outcomes.keys.map((test) => test.file).toSet().toList()
    ..sort();
  final hits = <String, Map<String, List<int>>>{};
  var bytes = 0;
  watch.reset();
  for (final path in files) {
    final file = File('${output.path}/$path.info')
      ..parent.createSync(recursive: true);
    final result = await clean(editor, [
      '--coverage',
      '--coverage-path=${file.path}',
      path,
    ]);
    if (result.files.single != path) throw StateError(path);
    verifyOutcomes(full.outcomes, result.outcomes, {path});
    hits[path] = lcov(file);
    bytes += file.lengthSync();
    print('${hits.length} ${watch.elapsedMilliseconds} $path');
  }
  final map = File('${output.path}/editor.json')
    ..writeAsStringSync(jsonEncode(hits));
  print(
    'Editor ${watch.elapsedMilliseconds} ms, $bytes raw, ${map.lengthSync()} bytes',
  );
}

Map<String, List<int>> dartHits(File file) {
  final rows =
      (jsonDecode(file.readAsStringSync()) as Json)['coverage'] as List;
  final hits = <String, List<int>>{};
  for (final row in rows.cast<Json>()) {
    final path = (row['source'] as String).replaceFirst(
      'package:stream_transform/',
      'lib/',
    );
    final pairs = (row['hits'] as List).cast<int>();
    for (var i = 0; i < pairs.length; i += 2) {
      if (pairs[i + 1] > 0) (hits[path] ??= []).add(pairs[i]);
    }
  }
  return hits;
}

Future<void> trainStreams() async {
  final files = testFiles(streams.root).toList()..sort();
  final reference = await clean(streams, []);
  verifyFailures('Clean files', files, reference.files);
  for (var round = 0; round < repetitions; round++) {
    for (final coverage in [round.isOdd, round.isEven]) {
      final dir = Directory('${output.path}/dart-$round');
      final watch = Stopwatch()..start();
      final report = await clean(streams, [
        if (coverage) ...[
          '--coverage=${dir.path}',
          '--coverage-package=stream_transform',
        ],
      ]);
      final runnerMs = watch.elapsedMilliseconds;
      var bytes = 0;
      var size = 0;
      if (coverage) {
        final hits = <String, Map<String, List<int>>>{};
        for (final path in files) {
          final file = File('${dir.path}/$path.vm.json');
          hits[path] = dartHits(file);
          bytes += file.lengthSync();
        }
        final map = File('${output.path}/streams.json')
          ..writeAsStringSync(jsonEncode(hits));
        size = map.lengthSync();
      }
      final total = watch.elapsedMilliseconds;
      verifyFailures('Training files', files, report.files);
      verifyOutcomes(reference.outcomes, report.outcomes, files.toSet());
      print('$round $coverage $runnerMs $total $bytes $size');
    }
  }
}

Future<void> main(List<String> args) async {
  final project = [streams, editor].singleWhere((p) => p.name == args.single);
  output.createSync(recursive: true);
  await fetch(project);
  await checkout(project);
  if (project == streams) {
    await trainStreams();
  } else {
    await trainEditor();
  }
}
