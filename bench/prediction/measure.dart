import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../project.dart';
import '../replay.dart';
import '../test_results.dart';

final output = Directory('build/107').absolute;
typedef Sample = ({Suite reports, int? first, int start, int ms, int rss});

Future<Sample> measure(
  Replay project,
  Stopwatch watch, {
  Set<String>? selected,
  List<String> extra = const [],
}) async {
  int? first;
  int? start;
  var rss = 0;
  final reports = <String, TestResults>{};
  for (final member in project.members) {
    final cwd = p.normalize(p.join(project.root, member));
    final paths = {
      for (final file in selected ?? project.files)
        if (member == '.' || file.startsWith('$member/'))
          member == '.' ? file : file.substring(member.length + 1),
    };
    if (paths.isEmpty) continue;
    final child = await Process.start(
      '/usr/bin/time',
      [
        '-l',
        project.runner,
        'test',
        if (project.runner == 'flutter') '--no-pub',
        '-j',
        '4',
        '-r',
        'json',
        ...extra,
        if (selected != null) ...paths,
      ],
      workingDirectory: cwd,
      environment: benchmarkEnvironment,
      includeParentEnvironment: false,
    );
    final errors = child.stderr.transform(utf8.decoder).join();
    final log = StringBuffer();
    await for (final line
        in child.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      log.writeln(line);
      if (first == null && line.startsWith('{')) {
        final type = jsonDecode(line)['type'];
        if (type == 'start') start ??= watch.elapsedMilliseconds;
        if (type == 'error') first = watch.elapsedMilliseconds;
      }
    }
    final result = ProcessResult(
      child.pid,
      await child.exitCode,
      log.toString(),
      await errors,
    );
    final report = readTestResults(
      cwd,
      result,
      passes: null,
      allowLoadFailures: true,
    );
    verifyFailures('Files', paths, report.files);
    final peak = int.parse(
      RegExp(
        r'(\d+)\s+maximum resident set size',
      ).firstMatch(result.stderr as String)![1]!,
    );
    if (peak > rss) rss = peak;
    reports[member] = report;
  }
  if (project.failures(reports).isEmpty != (first == null)) {
    throw StateError('Reporter and first error disagree');
  }
  return (
    reports: reports,
    start: start!,
    first: first,
    ms: watch.elapsedMilliseconds,
    rss: rss,
  );
}

List<String> files(Suite suite) => [
  for (final entry in suite.entries)
    for (final path in entry.value.files)
      p.posix.normalize(p.posix.join(entry.key, path)),
];

void compare(Suite full, Suite subset) {
  for (final MapEntry(key: member, value: result) in subset.entries) {
    final reference = full[member]!;
    verifyOutcomes(reference.outcomes, result.outcomes, result.files.toSet());
    for (final entry in result.loadErrors.entries) {
      verifyFailures(entry.key, reference.loadErrors[entry.key]!, entry.value);
    }
  }
}

Json describe(Replay project, Sample sample) => {
  'start_ms': sample.start,
  'first_ms': sample.first,
  'total_ms': sample.ms,
  'rss': sample.rss,
  'files': files(sample.reports),
  'failures': project.failures(sample.reports)..sort(),
  'loads': {for (final result in sample.reports.values) ...result.loadErrors},
  'tests': sample.reports.values.fold<int>(
    0,
    (n, r) => n + r.outcomes.values.fold<int>(0, (n, c) => n + c),
  ),
};
