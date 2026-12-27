import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../replay.dart';
import 'cases.dart';
import 'measure.dart';

List<Json> rows(Json item) {
  final runs = item['runs'] as Json;
  final aliases = item['aliases'] as Json;
  final planning = item['planning_us'] as Json;
  final full = runs['full'] as Json;
  final loads = (full['loads'] as Json).keys.toSet();
  final result = <Json>[];
  for (final policy in [
    'full',
    'static',
    'line',
    'file',
    'guarded',
    'retry-load',
    'guarded-retry',
    'validate',
    if (runs.containsKey('ordered')) 'ordered',
  ]) {
    final mode = switch (policy) {
      'retry-load' || 'validate' => 'line',
      'guarded-retry' => 'guarded',
      _ => policy,
    };
    final alias = aliases[mode] as String?;
    final batch = alias ?? mode;
    final run = runs[batch] as Json;
    final retry =
        batch == 'line' &&
        runs.containsKey('rest') &&
        (policy == 'validate' ||
            (['retry-load', 'guarded-retry'].contains(policy) &&
                (run['loads'] as Json).isNotEmpty));
    final last = retry ? runs['rest'] as Json : run;
    final checked = retry ? runs['static'] as Json : run;
    final omitted = (checked['missed'] as List).cast<String>();
    final extra = alias == 'static' ? (planning[mode] as int) / 1000 : 0;
    final start = run['start_ms'] as int?;
    final first = (run['first_ms'] ?? last['first_ms']) as int?;
    final total = (last['total_ms'] as int) + extra;
    final wrong = checked['false_pass'] as bool;
    final loadErrors = (checked['loads'] as Json).length;
    result.add({
      'project': item['name'],
      'edit': item['edit'],
      'round': item['round'],
      'history': item['historical'],
      'policy': policy,
      'same_plan': alias ?? '-',
      'fallback': (item['fallback'] as Json)[mode] ?? '-',
      'files': (checked['files'] as List).length,
      'tests': (checked['tests'] as int) - loadErrors,
      'failed': (checked['failures'] as List).length - loadErrors,
      'loads': loadErrors,
      'false_pass': wrong,
      'missed_tests': omitted.where((id) => !loads.contains(id)).length,
      'missed_loads': omitted.where(loads.contains).length,
      'new_misses': (checked['new_misses'] as List?)?.length ?? 0,
      'retried': retry,
      'first_ms': first == null ? '-' : first + extra,
      'total_ms': total,
      'useful_ms': wrong
          ? '-'
          : first == null
          ? total
          : first + extra,
      'peak_mib':
          ([run['rss'] as int, last['rss'] as int]..sort()).last / 1048576,
      'start_ms': start == null ? '-' : start + extra,
      'lookup_us': switch (mode) {
        'static' || 'full' => '-',
        _ => alias == 'static' ? planning[mode] : run['lookup_us'],
      },
    });
  }
  return result;
}

void main(List<String> args) {
  final cases = <String, List<Json>>{};
  for (final name
      in args.isEmpty
          ? ['streams', 'conditional', 'build', 'thunder', ...history.keys]
          : args) {
    for (final line in File(
      p.join(output.path, '$name.jsonl'),
    ).readAsLinesSync()) {
      final item = jsonDecode(line) as Json;
      final key = jsonEncode([name, item['edit']]);
      (cases[key] ??= []).add(item);
    }
  }
  final table = <Json>[];
  for (final repeats in cases.values) {
    final reference = rows(repeats.first);
    for (final item in repeats) {
      final observations = rows(item);
      for (var i = 0; i < reference.length; i++) {
        for (final column in [
          'files',
          'tests',
          'failed',
          'loads',
          'missed_tests',
          'missed_loads',
          'false_pass',
        ]) {
          if (reference[i][column] != observations[i][column]) {
            throw StateError('Unstable $column: $item');
          }
        }
      }
      table.addAll(observations);
    }
  }
  final out = File(p.join(output.path, 'observations.tsv'));
  out.writeAsStringSync(
    [
      table.first.keys.join('\t'),
      for (final row in table) row.values.join('\t'),
      '',
    ].join('\n'),
  );
  final sample = [for (final group in cases.values) ...rows(group.first)];
  for (final historical in [false, true]) {
    for (final policy in [
      'full',
      'static',
      'line',
      'file',
      'guarded',
      'retry-load',
      'guarded-retry',
      'validate',
    ]) {
      final group = sample.where(
        (r) => r['history'] == historical && r['policy'] == policy,
      );
      int sum(String key) =>
          group.fold<int>(0, (n, row) => n + (row[key] as int));
      print(
        [
          historical ? 'commits' : 'injected',
          policy,
          group.length,
          group.where((r) => r['false_pass'] == true).length,
          sum('missed_tests'),
          sum('missed_loads'),
          sum('new_misses'),
          group.where((r) => r['fallback'] != '-').length,
          group.where((r) => r['retried'] == true).length,
        ].join('\t'),
      );
    }
  }
}
