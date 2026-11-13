import 'dart:convert';
import 'dart:io';

num median(Iterable<num> values) {
  final sorted = values.toList()..sort();
  if (sorted.isEmpty) throw ArgumentError('Empty sample');
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
}

Map<String, Object?> summarize(List<Map<String, dynamic>> attempted) {
  final valid = attempted.where((r) => r['status'] == 'comparable').toList();
  List<num> savings(Map<String, dynamic> r) => (r['samples'] as List)
      .map((dynamic s) => s['savings_percent'] as num)
      .toList();
  return {
    'attempted': attempted.length,
    'comparable': valid.length,
    'median_savings_at_least_10_percent': valid
        .where((r) => median(savings(r)) >= 10)
        .length,
    'improves_in_all_three_pairs': valid
        .where((r) => savings(r).every((v) => v > 0))
        .length,
    'both_benefit_criteria': valid
        .where(
          (r) => median(savings(r)) >= 10 && savings(r).every((v) => v > 0),
        )
        .length,
    'median_regression_at_least_10_percent': valid
        .where((r) => median(savings(r)) <= -10)
        .length,
    'full_plans': valid.where((r) => r['plan']['mode'] == 'full').length,
    'median_commit_savings_percent': valid.isEmpty
        ? null
        : median(valid.map((r) => median(savings(r)))),
    'outcomes': {
      for (final status in attempted.map((r) => r['status']).toSet())
        status as String: attempted.where((r) => r['status'] == status).length,
    },
  };
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    throw ArgumentError(
      'Usage: dart bench/history_summary.dart results.json [experiment]',
    );
  }
  final snapshot = jsonDecode(await File(args.first).readAsString()) as Map;
  final pilot = snapshot[args.length == 2 ? args[1] : 'history_pilot'] as Map;
  final rows = (pilot['cases'] as List).cast<Map<String, dynamic>>();
  final selectors = <num>[
    for (final row in rows)
      for (final dynamic sample in row['samples'] as List)
        sample['selector_ms'] as num,
  ];
  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert({
      'complete': pilot['complete'],
      'all_commits': summarize(rows),
      'production_code_commits': summarize(
        rows.where((r) => r['production_code'] == true).toList(),
      ),
      'projects': {
        for (final id in rows.map((r) => r['project']).toSet())
          id as String: {
            'all_commits': summarize(
              rows.where((r) => r['project'] == id).toList(),
            ),
            'production_code_commits': summarize(
              rows
                  .where(
                    (r) => r['project'] == id && r['production_code'] == true,
                  )
                  .toList(),
            ),
          },
      },
      'selector_ms': selectors.isEmpty
          ? null
          : {
              'samples': selectors.length,
              'median': median(selectors),
              'min': selectors.reduce((a, b) => a < b ? a : b),
              'max': selectors.reduce((a, b) => a > b ? a : b),
            },
      'commits': [
        for (final row in rows)
          {
            'project': row['project'],
            'head': row['head'],
            'subject': row['subject'],
            'production_code': row['production_code'],
            'status': row['status'],
            if (row['status'] != 'comparable') 'error': row['error'],
            if (row['status'] == 'comparable') ...{
              'mode': row['plan']['mode'],
              'reason': row['plan']['reason'],
              'selected_files': row['plan']['packages'] == null
                  ? (row['plan']['tests'] as List).length
                  : (row['plan']['packages'] as List).fold<int>(
                      0,
                      (n, dynamic g) => n + (g['tests'] as List).length,
                    ),
              'total_files': row['plan']['packages'] == null
                  ? row['plan']['total_tests']
                  : (row['plan']['packages'] as List).fold<int>(
                      0,
                      (n, dynamic g) => n + (g['total_tests'] as int),
                    ),
              'selector_ms': median(
                (row['samples'] as List).map(
                  (dynamic s) => s['selector_ms'] as num,
                ),
              ),
              'workflow_ms': median(
                (row['samples'] as List).map(
                  (dynamic s) => s['selected_workflow_ms'] as num,
                ),
              ),
              'full_ms': median(
                (row['samples'] as List).map(
                  (dynamic s) => s['full']['ms'] as num,
                ),
              ),
              'savings_percent': median(
                (row['samples'] as List).map(
                  (dynamic s) => s['savings_percent'] as num,
                ),
              ),
              'paired_savings_percent': [
                for (final dynamic sample in row['samples'] as List)
                  sample['savings_percent'],
              ],
            },
          },
      ],
    }),
  );
}
