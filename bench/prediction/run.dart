import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../project.dart';
import '../replay.dart';
import 'cases.dart';
import 'measure.dart';
import 'predict.dart';
import 'train.dart';

Future<({Set<String> files, String mode})> select(
  Replay project,
  List<String> flags,
) async {
  final raw = await run(selector, [
    'select',
    '--base',
    project.revision,
    ...flags,
  ], project.root);
  final plan = jsonDecode(raw) as Json;
  if (plan['base'] != project.revision ||
      (plan['changed_files'] as List).isEmpty) {
    throw StateError('Unexpected diff: $raw');
  }
  final paths = <String>{};
  final packages = (plan['packages'] as List).cast<Json>();
  for (final member in project.members) {
    final pkg = member == '.'
        ? packages.single
        : packages.singleWhere((pkg) => pkg['root'] == member);
    for (final path in (pkg['tests'] as List).cast<String>()) {
      paths.add(p.posix.normalize(p.posix.join(member, path)));
    }
  }
  if (!project.files.containsAll(paths) || paths.isEmpty) throw StateError(raw);
  return (mode: plan['mode'] as String, files: paths);
}

List<String> missing(List<String> expected, List<String> observed) {
  final left = [...expected];
  for (final id in observed) {
    if (!left.remove(id)) throw StateError('Unexpected failure: $id');
  }
  return left..sort();
}

Future<void> trial(
  String name,
  Replay project,
  Artifact? map,
  Edit? edit,
  int round,
) async {
  final label = edit?.name ?? history[name]!;
  final flags = edit?.flags ?? const [];
  final results = <String, Sample>{};
  final info = <String, Json>{};
  final plan = await select(project, flags);
  if (edit?.expected case final expected?) {
    verifyFailures('Pinned plan', expected, plan.files);
  }
  final choices = <String, Choice>{};
  final lookupUs = <String, int>{};
  for (final policy in ['line', 'file', 'guarded']) {
    final clock = Stopwatch()..start();
    choices[policy] = plan.mode == 'selected'
        ? await predict(project, plan.files, map, policy)
        : (paths: plan.files, reason: 'full plan');
    lookupUs[policy] = clock.elapsedMicroseconds;
  }
  final variants = ['full', 'static'];
  final aliases = <String, String>{};
  for (final entry in choices.entries) {
    final paths = entry.value.paths;
    final same = variants.skip(1).where((v) {
      final prior = choices[v]?.paths ?? plan.files;
      return paths.length == prior.length && paths.containsAll(prior);
    });
    if (same.isNotEmpty) {
      aliases[entry.key] = same.first;
    } else {
      variants.add(entry.key);
    }
  }
  final subset = choices['line']!.paths;
  if (subset.length < plan.files.length && project.runner == 'dart') {
    variants.add('ordered');
  }
  for (final mode in round.isEven ? variants : variants.reversed) {
    final watch = Stopwatch()..start();
    Set<String>? paths;
    var selection = 0;
    if (mode != 'full') {
      final actual = await select(project, flags);
      selection = watch.elapsedMicroseconds;
      verifyFailures('Repeated plan', plan.files, actual.files);
      paths = actual.files;
      if (mode != 'static') {
        final choice = await predict(
          project,
          paths,
          map,
          mode == 'ordered' ? 'line' : mode,
        );
        paths = mode == 'ordered' ? {...choice.paths, ...paths} : choice.paths;
        verifyFailures('Prediction', choices[mode]?.paths ?? plan.files, paths);
      }
    }
    final setup = watch.elapsedMicroseconds;
    final sample = await measure(project, watch, selected: paths);
    results[mode] = sample;
    info[mode] = {
      ...describe(project, sample),
      'select_us': selection,
      'lookup_us': setup - selection,
    };
    if (mode == 'line' &&
        (sample.reports.values.any((r) => r.loadErrors.isNotEmpty) ||
            sample.first == null)) {
      final rest = plan.files.difference(subset);
      final retry = await measure(project, watch, selected: rest);
      results['rest'] = retry;
      info['rest'] = describe(project, retry);
    }
  }
  final full = results['full']!.reports;
  final broken = project.failures(full);
  if (edit != null) verifyFailures(label, edit.failures ?? [], broken);
  final baseline = project.failures(results['static']!.reports);
  final prior = missing(broken, baseline);
  for (final entry in results.entries) {
    compare(full, entry.value.reports);
    if (entry.key == 'rest') continue;
    final failures = project.failures(entry.value.reports);
    info[entry.key]!.addAll({
      'false_pass': broken.isNotEmpty && failures.isEmpty,
      'missed': missing(broken, failures),
      if (entry.key != 'full') 'new_misses': missing(baseline, failures),
    });
  }
  if (results['rest'] case final rest?) {
    final line = results['line']!;
    verifyFailures('Two-stage failures', baseline, [
      ...project.failures(line.reports),
      ...project.failures(rest.reports),
    ]);
    verifyFailures('Two-stage files', plan.files, [
      ...files(line.reports),
      ...files(rest.reports),
    ]);
  }
  final record = {
    'name': name,
    'base': project.revision,
    'edit': label,
    'historical': edit == null,
    'round': round,
    'mode': plan.mode,
    'prior_misses': prior,
    'aliases': aliases,
    'planning_us': lookupUs,
    'fallback': {
      for (final entry in choices.entries) entry.key: entry.value.reason,
    },
    'runs': info,
  };
  File(p.join(output.path, '$name.jsonl')).writeAsStringSync(
    '${jsonEncode(record)}\n',
    mode: FileMode.append,
    flush: true,
  );
  print('$name $label $round $aliases $prior');
  for (final entry in info.entries) {
    print([entry.key, entry.value['first_ms'], entry.value['total_ms']]);
  }
}

Future<void> study(String name, int rounds, String? only) async {
  final project = await checkoutCase(name);
  final cwd = project.root;
  final package = switch (name) {
    'streams' || 'cancel' => 'stream_transform',
    'http' || 'chunked' => 'http_parser',
    'conditional' => 'fixture',
    'editor' => 'appflowy_editor',
    _ => 'flutter_bloc',
  };
  Artifact? map;
  if (name == 'build' || name == 'thunder') {
    final clean = await measure(project, Stopwatch()..start());
    verifyFailures('Clean', [], project.failures(clean.reports));
  } else if (Platform.environment['REUSE'] == '1') {
    map = saved(name);
  } else {
    map = await train(name, project, package);
  }
  final startRound = int.parse(Platform.environment['ROUND'] ?? '0');
  var reverse = false;
  for (final edit in [
    ...edits(name, project),
    if (history.containsKey(name)) null,
  ]) {
    if (only != null && (edit?.name ?? 'history') != only) continue;
    final originals = <File, String>{};
    try {
      if (edit == null) {
        await run('git', ['checkout', '-q', '--detach', history[name]!], cwd);
      } else {
        for (final change in [
          edit,
          if (edit.name == 'export and passing predicate')
            edits(name, project).singleWhere((e) => e.name == 'passing'),
        ]) {
          final file = File(p.join(cwd, change.path));
          final original = file.readAsStringSync();
          originals[file] = original;
          final after = original.replaceFirst(change.before, change.after);
          if (after == original) throw StateError(change.name);
          file.writeAsStringSync(after);
        }
      }
      final target = Replay(
        cwd,
        project.revision,
        project.runner,
        members: project.members,
      );
      for (var i = 0; i < rounds; i++) {
        await trial(
          name,
          target,
          map,
          edit,
          startRound + i + (reverse ? 1 : 0),
        );
      }
      reverse = !reverse;
    } finally {
      for (final e in originals.entries) {
        e.key.writeAsStringSync(e.value);
      }
      if (edit == null) {
        await run('git', ['checkout', '-q', '--detach', project.revision], cwd);
      }
    }
  }
}

Future<void> main(List<String> args) async {
  output.createSync(recursive: true);
  await study(
    args.first,
    args.length > 1 ? int.parse(args[1]) : 1,
    args.length > 2 ? args[2] : null,
  );
}
