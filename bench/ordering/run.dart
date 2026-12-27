import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../project.dart';
import '../replay.dart';
import '../run.dart' show editorEdits;
import '../streams/edits.dart';
import '../test_results.dart';
import 'train.dart';

const nonNull = 'if (event != null) sink.add(event);';
const dropped = [
  'test/where_not_null_test.dart: forwards only events that match the type',
  'test/where_not_null_test.dart: forwards values to multiple listeners',
];

Future<List<String>> select(Project project) async {
  final args = ['select', '--base', project.revision];
  final plan = jsonDecode(await run(selector, args, project.root)) as Json;
  if (plan['mode'] != 'selected') throw StateError('$plan');
  final package = (plan['packages'] as List).single as Json;
  return (package['tests'] as List).cast<String>();
}

Set<String> hits(Project project, String source, int? line) {
  final name = project == editor ? 'editor' : 'streams';
  final map = File('${output.path}/$name.json');
  final index = jsonDecode(map.readAsStringSync()) as Json;
  return {
    for (final entry in index.entries)
      if (((entry.value as Json)[source] as List?)?.contains(line) == true)
        entry.key,
  };
}

Future<TestResults> measure(
  Project project,
  List<String> paths,
  Stopwatch watch,
  String label,
) async {
  final runner = await Process.start(
    project.runner,
    [
      'test',
      if (project == editor) '--no-pub',
      '-j',
      '4',
      '-r',
      'json',
      ...paths,
    ],
    workingDirectory: project.root,
    environment: benchmarkEnvironment,
    includeParentEnvironment: false,
  );
  final errors = runner.stderr.transform(utf8.decoder).join();
  final log = StringBuffer();
  final suites = <int, String>{};
  final started = <String>{};
  int? first;
  final tests = <int, String>{};
  String? failed;
  await for (final line
      in runner.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    log.writeln(line);
    if (!line.startsWith('{')) continue;
    final event = jsonDecode(line) as Json;
    switch (event['type']) {
      case 'suite':
        final suite = event['suite'] as Json;
        suites[suite['id'] as int] = p.relative(
          p.join(project.root, suite['path'] as String),
          from: project.root,
        );
      case 'testStart':
        final test = event['test'] as Json;
        final file = suites[test['suiteID']]!;
        tests[test['id'] as int] = file;
        if (!(test['name'] as String).startsWith('loading ')) started.add(file);
      case 'error':
        first ??= watch.elapsedMilliseconds;
        failed ??= tests[event['testID']]!;
    }
  }
  final result = ProcessResult(
    runner.pid,
    await runner.exitCode,
    log.toString(),
    await errors,
  );
  watch.stop();
  final report = readTestResults(project.root, result, passes: null);
  if (report.failures.isEmpty != (first == null)) throw StateError(label);
  int rank(Iterable<String> order) => order.toList().indexOf(failed ?? '') + 1;
  print(
    '$label ${first ?? '-'} ${watch.elapsedMilliseconds} '
    '${rank(paths)} ${rank(suites.values)} ${rank(started)} $failed',
  );
  return report;
}

Future<Set<String>> compare(
  Project project,
  Edit edit,
  int? line,
  Set<String>? previous,
) async {
  final source = File(p.join(project.root, edit.path));
  final before = source.readAsStringSync();
  final after = before.replaceFirst(edit.before, edit.after);
  if (after == before) throw StateError(edit.name);
  source.writeAsStringSync(after);
  try {
    final replay = Replay(project.root, project.revision, project.runner);
    final plan = await select(project);
    if (previous == null) {
      final prior = (await replay.tests(selected: plan.toSet())).values.single;
      verifyFailures('Prior', edit.failures!, prior.failures);
      previous = prior.failures.map((name) => name.split(': ').first).toSet();
    }
    final full = (await replay.tests()).values.single;
    verifyFailures('Full', edit.failures ?? [], full.failures);
    print(
      '${edit.name} ${plan.length}/${full.files.length} '
      '${full.failures.length} failures, previous $previous, '
      'coverage ${hits(project, edit.path, line)}',
    );
    final name = edit.name.replaceAll(' ', '_');
    const orders = ['current', 'previous', 'coverage'];
    for (var round = 0; round < repetitions; round++) {
      for (var offset = 0; offset < orders.length; offset++) {
        final order = orders[(round + offset) % orders.length];
        final watch = Stopwatch()..start();
        final paths = await select(project);
        final read = Stopwatch()..start();
        final priority = switch (order) {
          'coverage' => hits(project, edit.path, line),
          'previous' => previous,
          _ => const <String>{},
        };
        final ranked = [
          ...paths.where(priority.contains),
          ...paths.where((path) => !priority.contains(path)),
        ];
        final lookup = read.elapsedMicroseconds;
        final report = await measure(
          project,
          ranked,
          watch,
          '$name $round $order $lookup',
        );
        if (jsonEncode(paths) != jsonEncode(plan)) {
          throw StateError('Plan changed');
        }
        verifyFailures('Files', plan, report.files);
        verifyFailures('Selected', full.failures, report.failures);
        verifyOutcomes(full.outcomes, report.outcomes, plan.toSet());
      }
    }
    return full.failures.map((name) => name.split(': ').first).toSet();
  } finally {
    source.writeAsStringSync(before);
  }
}

Future<void> main(List<String> args) async {
  if (args.single == streams.name) {
    final indirect = streamEdits().singleWhere(
      (edit) => edit.name == 'discard aggregate',
    );
    verifyFailures('Aggregate line 63', [
      'test/async_map_buffer_test.dart',
      'test/async_map_sample_test.dart',
      'test/buffer_test.dart',
      'test/sample_test.dart',
    ], hits(streams, indirect.path, 63));
    final late = Edit(
      'late',
      streams.source,
      nonNull,
      "if (event != null && event != 'a') sink.add(event);",
      failures: dropped,
    );
    final branch = Edit(
      'insert',
      streams.source,
      nonNull,
      "if (event == 'a') return;\n        $nonNull",
      failures: dropped,
    );
    final pass = Edit(
      'pass',
      streams.source,
      nonNull,
      'if (event != null) { sink.add(event); }',
      failures: null,
    );
    final previous = await compare(streams, late, 69, {});
    final repeated = await compare(streams, branch, null, previous);
    final stale = await compare(streams, indirect, 63, repeated);
    await compare(streams, pass, 69, stale);
  } else if (args.single == editor.name) {
    final paths = hits(editor, editor.source, 76);
    final shared = [editor.test, 'test/core/document/diff_test.dart'];
    if (!paths.containsAll(shared) ||
        paths.contains('test/core/document/attributes_test.dart')) {
      throw StateError('Unexpected attribution for Path.next: $paths');
    }
    final helper = File('${editor.root}/test/test_helper.dart');
    final original = helper.readAsStringSync();
    helper.writeAsStringSync(
      original.replaceFirst('await pump();', 'await pump(Duration.zero);'),
    );
    try {
      final edits = editorEdits(testFiles(editor.root));
      final toolbar = edits.singleWhere((edit) => edit.name == 'toolbar');
      await compare(editor, toolbar, 33, null);
    } finally {
      helper.writeAsStringSync(original);
    }
  } else {
    throw ArgumentError('Expected stream_transform or appflowy_editor');
  }
}
