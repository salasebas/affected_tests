import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../replay.dart';
import 'bases.dart' show studyDir;
import 'plan.dart';

typedef Row = Map<String, Object>;

List<String> minus(List<String> expected, List<String> observed) {
  final remaining = [...expected];
  for (final item in observed) {
    remaining.remove(item);
  }
  return remaining;
}

Iterable<Row> rows(Json record) sync* {
  final runs = record['runs'] as Json;
  final aliases = record['aliases'] as Json;
  final full = runs['full'] as Json;
  final broken = (full['failures'] as List).cast<String>();
  final loads = (full['loads'] as Json).keys.toSet();
  final baseline = runs['static'] as Json;
  final plans = fromSignals(
    (baseline['files'] as List).cast<String>().toSet(),
    record['evidence'] as Json,
  );
  for (final MapEntry(key: policy, value: paths) in plans.batches.entries) {
    final run = runs[aliases[policy] ?? policy] as Json;
    verifyFailures(policy, paths, (run['files'] as List).cast<String>());
  }
  final staticFailures = (baseline['failures'] as List).cast<String>();
  final check = full['total_ms'] as int;
  final hybrid = aliases['hybrid'] ?? 'hybrid';
  for (final policy in [
    ...runs.keys.where((k) => !k.endsWith('-rest')),
    ...aliases.keys,
    'retry-load',
    'validate',
    if (runs.containsKey('snapshot')) 'snapshot-validate',
  ]) {
    final arm = switch (policy) {
      'retry-load' || 'validate' => hybrid as String,
      'snapshot-validate' => 'snapshot',
      _ => aliases[policy] as String? ?? policy,
    };
    final rule = switch (policy) {
      'retry-load' ||
      'validate' ||
      'snapshot' ||
      'snapshot-validate' => 'hybrid',
      _ => policy,
    };
    final first = runs[arm] as Json;
    final retry =
        runs.containsKey('$arm-rest') &&
        (policy == 'validate' ||
            policy == 'snapshot-validate' ||
            (policy == 'retry-load' && (first['loads'] as Json).isNotEmpty));
    final last = retry ? runs['$arm-rest'] as Json : first;
    final batches = [first, if (retry) last];
    final failed = [
      for (final b in batches) ...(b['failures'] as List).cast<String>(),
    ];
    final omitted = minus(broken, failed);
    final extra = arm == 'static' && policy != 'static'
        ? (record['planning_us'] as int) / 1000
        : 0;
    final total = (last['total_ms'] as int) + extra;
    final error = (first['first_ms'] ?? last['first_ms']) as int?;
    final num? useful = error != null
        ? error + extra
        : broken.isEmpty
        ? total
        : null;
    final loadCount = failed.where(loads.contains).length;
    final cost = policy == 'full' ? check : total + check;
    final cpu = first['cpu_s'] == null
        ? null
        : batches.fold<double>(0, (sum, b) => sum + (b['cpu_s'] as num));
    yield {
      'project': record['project'] as String,
      'edit': record['edit'] as String,
      'round': record['round'] as int,
      'policy': policy,
      'run': arm,
      'fallback': plans.reasons[rule] ?? '-',
      'retry': retry,
      'files': batches.fold<int>(0, (n, b) => n + (b['files'] as List).length),
      'tests':
          batches.fold<int>(0, (n, b) => n + (b['tests'] as int)) - loadCount,
      'failed': failed.length - loadCount,
      'loads': loadCount,
      'false_pass': broken.isNotEmpty && failed.isEmpty,
      'missed_tests': omitted.where((f) => !loads.contains(f)).length,
      'missed_loads': omitted.where(loads.contains).length,
      'inherited': omitted.length - minus(staticFailures, failed).length,
      'new': minus(staticFailures, failed).length,
      'start_ms': (first['start_ms'] as int) + extra,
      'first_ms': error == null ? '-' : error + extra,
      'total_ms': total,
      'useful_ms': useful ?? '-',
      'with_full_ms': cost,
      'cpu_s': cpu ?? '-',
      'cpu_with_full_s': cpu == null
          ? '-'
          : cpu + (policy == 'full' ? 0 : full['cpu_s'] as num),
      'confirmed_ms': broken.isEmpty ? cost : '-',
      'rss_mib': max(first['rss'] as int, last['rss'] as int) / 1048576,
      'select_us': (first['select_us'] as int) == 0
          ? '-'
          : first['select_us'] as int,
      'lookup_us': arm == 'static' && policy != 'static'
          ? record['planning_us'] as int
          : (first['lookup_us'] as int) == 0
          ? '-'
          : first['lookup_us'] as int,
    };
  }
}

String cell(Object value) =>
    value is double ? value.toStringAsFixed(3) : value.toString();

void table(String name, List<Row> data) {
  final rows = [data.first.keys, for (final r in data) r.values.map(cell)];
  File(
    '${studyDir.path}/$name.tsv',
  ).writeAsStringSync('${rows.map((r) => r.join('\t')).join('\n')}\n');
}

num median(List<num> values) {
  final sorted = [...values]..sort();
  final n = sorted.length;
  return (sorted[n ~/ 2] + sorted[(n - 1) ~/ 2]) / 2;
}

Row summarize(List<Row> group, List<Row> baseline) {
  final row = group.first;
  final out = <String, Object>{
    for (final key in [
      'project',
      'edit',
      'policy',
      'fallback',
      'files',
      'tests',
      'failed',
      'loads',
      'false_pass',
      'missed_tests',
      'missed_loads',
      'inherited',
      'new',
    ])
      key: row[key]!,
    'n': group.length,
    'cpu_n': group.where((r) => r['cpu_s'] is num).length,
  };
  for (final key in [
    'start_ms',
    'first_ms',
    'total_ms',
    'with_full_ms',
    'cpu_s',
    'cpu_with_full_s',
    'confirmed_ms',
    'rss_mib',
    'select_us',
    'lookup_us',
  ]) {
    final values = group.map((r) => r[key]).whereType<num>().toList()..sort();
    if (!key.startsWith('cpu_') &&
        values.isNotEmpty &&
        values.length != group.length) {
      throw StateError('Inconsistent $key for $out');
    }
    out[key] = values.isEmpty ? '-' : median(values);
    if (key.endsWith('_us') || key == 'start_ms') continue;
    out['${key}_p95'] = values.isEmpty
        ? '-'
        : values[(.95 * values.length).ceil() - 1];
    out['${key}_min'] = values.isEmpty ? '-' : values.first;
    out['${key}_max'] = values.isEmpty ? '-' : values.last;
  }
  for (final key in ['first_ms', 'total_ms', 'with_full_ms']) {
    final ratios = <num>[];
    final savings = <num>[];
    for (final (i, sample) in group.indexed) {
      final reference = baseline[i];
      if (sample['round'] != reference['round']) {
        throw StateError('Unpaired rounds');
      }
      if ((reference[key], sample[key]) case (num before, num after)) {
        ratios.add(before / after);
        savings.add(before - after);
      }
    }
    out['${key}_speedup'] = ratios.isEmpty ? '-' : median(ratios);
    out['${key}_saved'] = savings.isEmpty ? '-' : median(savings);
  }
  return out;
}

void main(List<String> args) {
  final all = <Row>[];
  final grouped = <(String, String, String), List<Row>>{};
  final evidence = <String, String>{};
  for (final project in args) {
    for (final line in File(
      '${studyDir.path}/$project.jsonl',
    ).readAsLinesSync()) {
      final record = jsonDecode(line) as Json;
      final runs = record['runs'] as Json;
      final proof = jsonEncode({
        'base': record['base'],
        'mode': record['mode'],
        'aliases': record['aliases'],
        'evidence': record['evidence'],
        'results': {
          for (final key in runs.keys.toList()..sort())
            key: {
              for (final field in ['files', 'failures', 'tests', 'exit'])
                field: (runs[key] as Json)[field],
              'loads': ((runs[key] as Json)['loads'] as Json).keys.toList()
                ..sort(),
            },
        },
      });
      final id = '$project/${record['edit']}';
      if (evidence.putIfAbsent(id, () => proof) != proof) {
        throw StateError('Inventory or outcomes changed for $id');
      }
      for (final row in rows(record)) {
        final key = (project, row['edit'] as String, row['policy'] as String);
        final group = grouped.putIfAbsent(key, () => []);
        if (group.any((r) => r['round'] == row['round'])) {
          throw StateError('Duplicate $key');
        }
        group.add(row);
        all.add(row);
      }
    }
  }
  table('observations', all);
  table('summary', [
    for (final MapEntry(key: (project, edit, _), value: group)
        in grouped.entries)
      summarize(group, grouped[(project, edit, 'static')]!),
  ]);
  File('${studyDir.path}/evidence.json').writeAsStringSync(
    const JsonEncoder.withIndent(
      '  ',
    ).convert({for (final e in evidence.entries) e.key: jsonDecode(e.value)}),
  );
  print('${evidence.length} edits, ${all.length} observations');
}
