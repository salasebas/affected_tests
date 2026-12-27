import 'dart:convert';
import 'dart:io';

import '../ordering/train.dart' show lcov, dartHits;
import '../project.dart';
import '../replay.dart';
import 'measure.dart';
import 'predict.dart';

String canonical(Json hits) => jsonEncode({
  for (final test in hits.keys.toList()..sort())
    test: {
      for (final path in (hits[test] as Json).keys.toList()..sort())
        path: ((hits[test] as Json)[path] as List).cast<int>().toSet().toList()
          ..sort(),
    },
});

Future<Artifact> train(String name, Replay project, String package) async {
  final cwd = project.root;
  final head = await run('git', ['rev-parse', 'HEAD'], cwd);
  if (head.trim() != project.revision ||
      (await run('git', ['status', '--porcelain'], cwd)).isNotEmpty) {
    throw StateError('Expected a clean ${project.revision} at $cwd');
  }
  final dir = output.createTempSync('$name-');
  final clean = await measure(project, Stopwatch()..start());
  final reference = clean.reports.values.single;
  verifyFailures('Clean', [], reference.failures);
  final active = reference.outcomes.keys.map((test) => test.file).toSet();
  final hits = <String, dynamic>{};
  final prior = File('${output.path}/maps/$name.json');
  final imported = name == 'editor' && prior.existsSync();
  const probes = {
    'test/core/document/attributes_test.dart',
    'test/core/document/diff_test.dart',
    'test/core/document/path_test.dart',
    'test/customer/html_document_test.dart',
    'test/render/toolbar/toolbar_item_widget_test.dart',
  };
  if (imported) {
    final sdk = File(
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/flutter.version.json',
    );
    if (project.revision != editor.revision ||
        !Platform.version.startsWith('3.14.4 ') ||
        jsonDecode(sdk.readAsStringSync())['frameworkRevision'] !=
            'fd84ba6db81a704a5cc59ea539c3ecc244c930b3' ||
        digest(File('$cwd/pubspec.lock').readAsBytesSync()) !=
            '6bab303edc24dc75bad773ea8c507cb66943c62feeb6bbc49e0f4fbd441dc3ec' ||
        digest(prior.readAsBytesSync()) !=
            '8d960b52e0446ee0d7d2985df6f25127459c57ce7176c608447b93c24683f504') {
      throw StateError('Unexpected #94 inputs');
    }
    hits.addAll(jsonDecode(prior.readAsStringSync()) as Json);
  }
  final watch = Stopwatch()..start();
  var rss = 0;
  if (project.runner == 'dart') {
    final sample = await measure(
      project,
      watch,
      extra: ['--coverage=${dir.path}', '--coverage-package=^$package\$'],
    );
    rss = sample.rss;
    compare(clean.reports, sample.reports);
    for (final test in active) {
      final raw = dartHits(File('${dir.path}/$test.vm.json'));
      hits[test] = {
        for (final entry in raw.entries)
          entry.key.replaceFirst('package:$package/', 'lib/'): entry.value,
      };
    }
  } else {
    for (final path in (imported ? probes : active).toList()..sort()) {
      final file = File('${dir.path}/$path.info')
        ..parent.createSync(recursive: true);
      final sample = await measure(
        project,
        watch,
        selected: {path},
        extra: ['--coverage', '--coverage-path=${file.path}'],
      );
      compare(clean.reports, sample.reports);
      if (sample.rss > rss) rss = sample.rss;
      final actual = lcov(file);
      if (imported &&
          canonical({path: actual}) != canonical({path: hits[path]})) {
        throw StateError('Different coverage on the clean base for $path');
      }
      hits[path] = actual;
      print('$name ${hits.length}/${active.length} $path');
    }
  }
  watch.stop();
  final artifact = save(name, project, active, hits);
  final record = {
    'clean': describe(project, clean),
    if (imported) 'checked_rows': probes.toList(),
    if (imported)
      'probe_ms': watch.elapsedMilliseconds
    else
      'refresh_ms': watch.elapsedMilliseconds,
    'rss': rss,
    'active': active.length,
    'empty': project.files.difference(active).toList(),
    if (prior.existsSync()) ...{
      'imported_sha': digest(prior.readAsBytesSync()),
      if (!imported)
        'matches':
            canonical(hits) ==
            canonical(jsonDecode(prior.readAsStringSync()) as Json),
    },
  };
  File(
    '${output.path}/$name.training.json',
  ).writeAsStringSync(jsonEncode(record));
  print('$name ${watch.elapsedMilliseconds} ms, ${record['matches']}');
  return artifact;
}
