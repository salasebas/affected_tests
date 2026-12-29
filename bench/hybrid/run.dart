import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../prediction/cases.dart';
import '../prediction/measure.dart';
import '../prediction/train.dart';
import '../project.dart';
import '../replay.dart';
import 'bases.dart' show studyDir;
import 'plan.dart';

Future<void> trial(
  String name,
  Replay project,
  String label,
  Edit? edit,
  int round,
) async {
  final map = label == 'revert-lib' ? '$name-fixed' : name;
  final plan = await select(project, []);
  if (edit?.expected case final expected?) {
    verifyFailures('Static', expected, plan.files);
  }
  final planning = Stopwatch()..start();
  final choices = await plans(project, map, plan.files, plan.mode);
  final planningUs = planning.elapsedMicroseconds;
  final variants = ['full', 'static', 'name-first'];
  final aliases = <String, String>{};
  final unique = <String, String>{plan.files.join('\n'): 'static'};
  for (final entry in choices.batches.entries) {
    final key = entry.value.join('\n');
    if (unique.containsKey(key)) {
      aliases[entry.key] = unique[key]!;
    } else {
      unique[key] = entry.key;
      variants.add(entry.key);
    }
  }
  if (name == 'streams' &&
      ['predicate', 'passing', 'missing await'].contains(label)) {
    variants.add('snapshot');
  }
  final results = <String, Sample>{};
  final runs = <String, Json>{};
  for (final arm in round.isEven ? variants : variants.reversed) {
    stdout.writeln('$name $label $round $arm');
    final watch = Stopwatch()..start();
    final snapshot = arm == 'snapshot';
    var selection = 0;
    var lookup = 0;
    Set<String>? batch;
    List<String>? command;
    late final Sample sample;
    switch (arm) {
      case 'full':
        sample = await measure(project, watch);
      case 'static' || 'name-first':
        sample = await measure(
          project,
          watch,
          expected: plan.files,
          command: [
            selector,
            'run',
            '--base',
            project.revision,
            if (arm == 'name-first') '--name-first',
            '--',
            project.runner,
            'test',
          ],
        );
      default:
        final policy = snapshot ? 'hybrid' : arm;
        final current = await select(project, []);
        selection = watch.elapsedMicroseconds;
        final fresh = await plans(project, map, current.files, current.mode);
        lookup = watch.elapsedMicroseconds - selection;
        batch = fresh.batches[policy]!;
        if (batch.join('\n') != choices.batches[policy]!.join('\n')) {
          throw StateError('Plan changed');
        }
        if (snapshot) {
          command = [
            'dart',
            '--packages=${project.root}/.dart_tool/package_config.json',
            '.dart_tool/dartdev/bin/test/bin/test.dart.snapshot',
          ];
        }
        sample = await measure(
          project,
          watch,
          selected: batch,
          command: command,
        );
    }

    results[arm] = sample;
    runs[arm] = {
      ...describe(project, sample),
      'cpu_s': sample.cpu,
      'exit': sample.reports.values.single.exitCode,
      'select_us': selection,
      'lookup_us': lookup,
    };
    final hybrid = aliases['hybrid'] ?? 'hybrid';
    if (batch != null &&
        (arm == hybrid || snapshot) &&
        (sample.first == null ||
            sample.reports.values.single.loadErrors.isNotEmpty)) {
      final rest = plan.files.difference(batch);
      if (rest.isNotEmpty) {
        final next = await measure(
          project,
          watch,
          selected: rest,
          command: command,
        );
        final key = '$arm-rest';
        results[key] = next;
        runs[key] = {
          ...describe(project, next),
          'cpu_s': next.cpu,
          'exit': next.reports.values.single.exitCode,
        };
        verifyFailures(
          'Two-stage files',
          {...plan.files, ...batch},
          [...files(sample.reports), ...files(next.reports)],
        );
      }
    }
  }
  final reference = results['full']!.reports;
  final failures = project.failures(reference);
  if (edit != null) {
    verifyFailures('Full $label', edit.failures ?? [], failures);
  }
  for (final entry in results.entries) {
    compare(reference, entry.value.reports);
  }
  final record = {
    'project': name,
    'base': project.revision,
    'edit': label,
    'round': round,
    'mode': plan.mode,
    'map': map,
    'planning_us': planningUs,
    'aliases': aliases,
    'evidence': choices.evidence,
    'runs': runs,
  };
  File('${studyDir.path}/$name.jsonl').writeAsStringSync(
    '${jsonEncode(record)}\n',
    mode: FileMode.append,
    flush: true,
  );
  print(
    'Checked ${results.length} runs against ${project.files.length} files, ${failures.length} failures',
  );
}

Future<void> main(List<String> args) async {
  studyDir.createSync(recursive: true);
  final name = args.first;
  final rounds = int.parse(args[1]);
  final start = int.parse(Platform.environment['ROUND'] ?? '0');
  final parent = await checkoutCase(name);
  final cwd = parent.root;
  Future<String> git(List<String> args) => run('git', args, cwd);
  if ((await git(['rev-parse', 'HEAD'])).trim() != parent.revision ||
      (await git(['status', '--porcelain'])).isNotEmpty) {
    throw StateError('Expected clean base for $name');
  }
  if (name == 'conditional') await train(name, parent, 'fixture');
  final tip = heldOut[name];
  final pinned = edits(name, parent);
  final cases = <String, Edit?>{
    for (final e in pinned) e.name: e,
    if (tip != null) ...{
      'history': null,
      if (name != 'mounted') ...{'tests-only': null, 'revert-lib': null},
    },
  };
  for (final label in args.length > 2 ? args.skip(2) : cases.keys) {
    if (!cases.containsKey(label)) throw ArgumentError(label);
    final edit = cases[label];
    final originals = <File, String>{};
    try {
      if (edit == null) {
        if (label == 'revert-lib') {
          await git(['checkout', '-q', '--detach', tip!]);
          final fixed = Replay(cwd, tip, parent.runner);
          await train('$name-fixed', fixed, p.basename(cwd));
          await git(['restore', '--source=${parent.revision}', '--', 'lib']);
        } else if (label == 'history') {
          await git(['checkout', '-q', '--detach', tip!]);
        } else {
          await git(['restore', '--source=${tip!}', '--', 'test']);
        }
      } else {
        applyEdit(cwd, edit, pinned, originals);
      }
      final project = Replay(
        cwd,
        label == 'revert-lib' ? tip! : parent.revision,
        parent.runner,
      );
      for (var i = start; i < start + rounds; i++) {
        await trial(name, project, label, edit, i);
      }
    } finally {
      for (final e in originals.entries) {
        e.key.writeAsStringSync(e.value);
      }
      if (label == 'revert-lib') await git(['restore', '--', 'lib']);
      if (label == 'history' || label == 'revert-lib') {
        await git(['checkout', '-q', '--detach', parent.revision]);
      }
      if (label == 'tests-only') await git(['restore', '--', 'test']);
    }
  }
}
