import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../project.dart';
import '../replay.dart';
import '../test_results.dart';
import 'hits.dart';

enum Mode { plain, merged, perFile }

Future<void> main() async {
  final setup = Stopwatch()..start();
  final bytes = File('build/ordering/editor.json').readAsBytesSync();
  final reference = jsonDecode(utf8.decode(bytes)) as Json;
  await fetch(editor);
  await checkout(editor);
  final files = testFiles(editor.root).toList()..sort();
  final first = files.indexOf('test/extensions/text_node_extensions_test.dart');
  final paths = [...files.skip(first), ...files.take(first)];
  final output = Directory('build/coverage')..createSync(recursive: true);
  final dir = output.createTempSync('editor-').absolute;
  final sdk =
      jsonDecode(await run('flutter', ['--version', '--machine'], editor.root))
          as Json;
  print(
    jsonEncode({
      'directory': dir.path,
      'setup_ms': setup.elapsedMilliseconds,
      'revision': editor.revision,
      'flutter': sdk['frameworkRevision'],
      'dart': sdk['dartSdkVersion'],
      'reference': sha256.convert(bytes).toString(),
    }),
  );

  TestResults? baseline;
  for (var round = 0; round < repetitions; round++) {
    for (var i = 0; i < Mode.values.length; i++) {
      final mode = Mode.values[(round + i) % Mode.values.length];
      final prefix = '${dir.path}/$round-${mode.name}';
      final metrics = <String, Object>{'round': round, 'mode': mode.name};
      final result = await measure(mode, paths, prefix, metrics);
      final captures = mode == Mode.perFile ? Captures(editor.root) : null;
      final parse = Stopwatch()..start();
      final report = readTestResults(
        editor.root,
        result,
        passes: true,
        onPrint: captures?.record,
      );
      verifyFailures('Suite', paths, report.files);
      baseline ??= report;
      verifyOutcomes(baseline.outcomes, report.outcomes, paths.toSet());
      final active = report.outcomes.keys.map((test) => test.file).toSet();
      verifyFailures('Active files', reference.keys, active);
      metrics.addAll({
        'files': paths.length,
        'active': active.length,
        'passed': report.passed,
        'failures': report.failures.length,
      });
      if (captures != null) {
        final hits = captures.finish(files);
        metrics['check_ms'] = parse.elapsedMilliseconds;
        final expected = <String, dynamic>{
          ...reference,
          for (final empty in files.where((path) => !active.contains(path)))
            empty: <String, dynamic>{},
        };
        final difference = compare(expected, hits);
        metrics.addAll(difference);
        final matches = difference['changed_files'] == 0;
        if (!matches) exitCode = 1;
        metrics.addAll(save(hits, matches ? prefix : '$prefix.mismatch'));
      }
      metrics['driver_peak_bytes'] = ProcessInfo.maxRss;
      print(jsonEncode(metrics));
    }
  }
}

Future<ProcessResult> measure(
  Mode mode,
  List<String> paths,
  String prefix,
  Map<String, Object> metrics, {
  bool cold = true,
}) async {
  final cache = Directory('${editor.root}/build/test_cache');
  if (cold && cache.existsSync()) cache.deleteSync(recursive: true);
  final config = File('${editor.root}/test/flutter_test_config.dart');
  final capture = mode == Mode.perFile;
  if (capture) {
    File(
      'bench/coverage/flutter_test_config.dart.template',
    ).copySync(config.path);
  }
  final watch = Stopwatch()..start();
  late final ProcessResult result;
  try {
    result = await start('/usr/bin/time', [
      '-l',
      'flutter',
      'test',
      '--no-pub',
      '-j',
      '4',
      '-r',
      'json',
      if (mode == Mode.merged) ...[
        '--coverage',
        '--coverage-path=$prefix.info',
      ],
      if (capture) '--enable-vmservice',
      ...paths,
    ], editor.root);
  } finally {
    watch.stop();
    if (capture) config.deleteSync();
  }
  final timing = result.stderr as String;
  File('$prefix.jsonl').writeAsStringSync(result.stdout as String);
  File('$prefix.time').writeAsStringSync(timing);
  metrics['suite_ms'] = watch.elapsedMilliseconds;
  metrics['rss_bytes'] = int.parse(
    RegExp(r'(\d+)\s+maximum resident set size').firstMatch(timing)![1]!,
  );
  if (mode == Mode.merged) {
    metrics['lcov_bytes'] = File('$prefix.info').lengthSync();
  }
  return result;
}
