import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../prediction/cases.dart';
import '../prediction/measure.dart';
import '../prediction/predict.dart';
import '../project.dart';
import '../replay.dart';
import 'plan.dart';

Future<void> main() async {
  final project = await checkoutCase('streams');
  final source = File('${project.root}/${streams.source}');
  final original = source.readAsStringSync();
  final probe = output.createTempSync('probe-');
  final name = '${p.basename(probe.path)}/streams';
  final manifest = File('${probe.path}/streams.manifest.json');
  final payload = File('${probe.path}/streams.json.gz');
  final artifact = saved('streams');
  final meta = identity(project);
  final reference = lookup(artifact, meta).hits!;
  try {
    source.writeAsStringSync(
      original.replaceFirst(streams.before, streams.after),
    );
    final plan = await select(project, []);
    for (final scenario in [
      'missing manifest',
      'missing',
      'checksum',
      'base',
      'lock',
      'sdk',
      'format',
      'incomplete',
      'ok',
    ]) {
      final hits = Map.of(reference);
      if (scenario == 'incomplete') hits.remove(hits.keys.first);
      final identity = {
        ...meta,
        if (meta.containsKey(scenario)) scenario: 'mismatch',
      };
      final bytes = gzip.encode(
        utf8.encode(jsonEncode({'identity': identity, 'hits': hits})),
      );
      if (scenario != 'missing manifest') {
        manifest.writeAsStringSync(
          jsonEncode({
            'sha256': scenario == 'checksum' ? 'bad' : digest(bytes),
            'active': artifact.active.toList(),
          }),
        );
      }
      if (!scenario.startsWith('missing')) payload.writeAsBytesSync(bytes);
      final result = await plans(project, name, plan.files, plan.mode);
      if (scenario == 'ok') {
        verifyFailures('Fresh map', [streams.test], result.batches['hybrid']!);
      } else {
        if (result.evidence['fallback'] != scenario) {
          throw StateError('$scenario: ${result.evidence}');
        }
        for (final paths in result.batches.values) {
          verifyFailures(scenario, plan.files, paths);
        }
      }
      print('$scenario ${result.batches['hybrid']!.length}');
    }
  } finally {
    source.writeAsStringSync(original);
    probe.deleteSync(recursive: true);
  }
}
