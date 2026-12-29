import 'dart:io';

import 'package:path/path.dart' as p;

import '../prediction/measure.dart' show output;
import '../prediction/owners.dart';
import '../prediction/predict.dart';
import '../replay.dart';
import 'rules.dart';

typedef Plans = ({
  Map<String, Set<String>> batches,
  Json evidence,
  Map<String, String> reasons,
});

Future<Plans> plans(
  Replay project,
  String map,
  Set<String> selected,
  String mode,
) async {
  Plans fallback(String reason) => fromSignals(selected, {'fallback': reason});
  if (mode != 'selected') return fallback(mode);
  if (!File('${output.path}/$map.manifest.json').existsSync()) {
    return fallback('missing manifest');
  }
  final artifact = saved(map);
  final data = lookup(artifact, identity(project));
  if (data.reason != null) return fallback(data.reason!);
  final diff = await patchFor(project);
  final hits = owners(selected, data.hits!, diff);
  if (hits.unsupported != null) return fallback(hits.unsupported!);
  final staticRules = rules(project.root, project.files, diff);
  final names = <String>{};
  for (final m in RegExp(
    r'^\+\+\+ b/(.+)\.dart$',
    multiLine: true,
  ).allMatches(diff)) {
    final stem = p.posix.basename(m[1]!);
    final stems = {
      stem,
      for (final b in '_'.allMatches(stem)) stem.substring(0, b.start),
    };
    names.addAll(
      selected.where(
        (test) => stems.any((s) => p.posix.basename(test) == '${s}_test.dart'),
      ),
    );
  }
  return fromSignals(selected, {
    'line': hits.line.toList(),
    'witness': hits.witnesses.toList(),
    'file': hits.file.toList(),
    'neighbors': hits.block.difference(hits.line).toList(),
    'names': names.toList(),
    'changed': hits.changed.toList(),
    'children': staticRules.children.toList(),
    'export': staticRules.exports,
    'uncovered': hits.uncovered,
    'empty_line': hits.line.isEmpty && hits.changed.isEmpty,
  });
}

Plans fromSignals(Set<String> selected, Json evidence) {
  final reasons = <String, String>{};
  final batches = <String, Set<String>>{};
  for (final policy in [
    'line',
    'file',
    'block',
    'names',
    'witness',
    'guard',
    'hybrid',
    'combined',
  ]) {
    if (evidence['fallback'] case final String reason) {
      reasons[policy] = reason;
      batches[policy] = selected;
      continue;
    }
    final hybrid = policy == 'hybrid' || policy == 'combined';
    final signals = switch (policy) {
      'names' || 'file' || 'witness' => [policy],
      'block' => ['line', 'neighbors'],
      'combined' => ['line', 'neighbors', 'names'],
      _ => ['line'],
    };
    final paths = selected.intersection({
      for (final key in [...signals, 'changed'])
        ...(evidence[key] as List).cast<String>(),
    });
    if (hybrid && evidence['export'] == true) {
      reasons[policy] = 'export';
    } else if (policy == 'guard' && evidence['uncovered'] == true) {
      reasons[policy] = 'uncovered hunk';
    } else if (paths.isEmpty) {
      reasons[policy] = 'no hits';
    }
    batches[policy] = {
      ...(reasons.containsKey(policy) ? selected : paths),
      if (hybrid) ...(evidence['children'] as List).cast<String>(),
    };
  }
  return (batches: batches, evidence: evidence, reasons: reasons);
}
