import 'dart:convert';
import 'dart:io';

import '../coverage/hits.dart' as coverage;
import '../coverage/run.dart' as collector;
import '../prediction/predict.dart';
import '../project.dart';
import '../replay.dart';
import '../test_results.dart';

Future<void> main() async {
  final project = Replay(editor.root, editor.revision, editor.runner);
  if ((await git(editor, ['rev-parse', 'HEAD'])).trim() != editor.revision ||
      (await git(editor, ['status', '--porcelain'])).isNotEmpty) {
    throw StateError('Expected clean editor base');
  }
  final reference = lookup(saved('editor'), identity(project)).hits!;
  final paths = project.files.toList()..sort();
  final offset = paths.indexOf(
    'test/extensions/text_node_extensions_test.dart',
  );
  final rotated = [...paths.skip(offset), ...paths.take(offset)];
  final dir = Directory('build/123').createTempSync('capture-').absolute;
  TestResults? clean;
  for (final (order, list, cold) in [
    ('rotated', rotated, true),
    ('alphabetical', paths, false),
    ('alphabetical', paths, true),
    ('rotated', rotated, false),
  ]) {
    final metrics = <String, Object>{'order': order, 'cold': cold};
    final prefix = '${dir.path}/$order-$cold';
    final result = await collector.measure(
      collector.Mode.perFile,
      list,
      prefix,
      metrics,
      cold: cold,
    );
    final captures = coverage.Captures(editor.root);
    final report = readTestResults(
      editor.root,
      result,
      passes: true,
      onPrint: captures.record,
    );
    verifyFailures('Suite', paths, report.files);
    clean ??= report;
    verifyOutcomes(clean.outcomes, report.outcomes, project.files);
    final hits = captures.finish(paths);
    final active = report.outcomes.keys.map((t) => t.file).toSet();
    verifyFailures('Inventory', reference.keys, active);
    final check = coverage.compare({
      ...reference,
      for (final p in project.files.difference(active)) p: <String, dynamic>{},
    }, hits);
    final files = {for (final p in active) p: hits[p]};
    print(
      jsonEncode({
        ...metrics,
        'passed': report.passed,
        ...check,
        ...coverage.save(files, prefix),
      }),
    );
  }
}
