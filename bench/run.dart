import 'dart:convert';
import 'dart:io';

import 'apps/edits.dart' as apps;
import 'monorepo/replay.dart' as mono;
import 'project.dart';
import 'replay.dart';
import 'streams/edits.dart';
import 'workspace/edits.dart' as workspace;

List<Edit> editorEdits(Set<String> files) {
  final failures =
      jsonDecode(File('bench/path_failures.json').readAsStringSync()) as Json;
  final regression = (failures['regression'] as List).cast<String>();
  final expected = files.difference({
    ...File('bench/path_unrelated.txt').readAsLinesSync(),
    'test/core/document/attributes_test.dart',
    'test/service/shortcut_event/keybinding_test.dart',
  });
  const leaf = 'test/render/toolbar/toolbar_item_widget_test.dart';
  const flags = ['--check-extensions'];
  return [
    Edit(
      'test edit',
      editor.test,
      RegExp(r'$'),
      '\n',
      expected: {editor.test},
      failures: null,
    ),
    Edit(
      'next path',
      editor.source,
      editor.before,
      editor.after,
      expected: expected,
      failures: regression,
      flags: flags,
    ),
    Edit(
      'next throws',
      editor.source,
      RegExp(r'  Path get next \{.*?\n  \}', dotAll: true),
      "  Path get next {\n    throw StateError('next');\n  }",
      expected: expected,
      failures: [
        ...regression,
        ...(failures['throw_only'] as List).cast<String>(),
      ],
      flags: flags,
    ),
    Edit(
      'toolbar',
      'lib/src/render/toolbar/toolbar_item_widget.dart',
      'item.iconBuilder!(isHighlight)',
      'item.iconBuilder!(false)',
      expected: {leaf},
      failures: [
        '$leaf: toolbar_item_widget.dart test single toolbar item widget',
      ],
    ),
  ];
}

Future<(Replay, List<Edit>)> prepare(String name) async {
  if (name == 'build') {
    await workspace.prepare();
    final replay = Replay(
      workspace.root,
      workspace.revision,
      'dart',
      members: workspace.packages,
    );
    return (replay, workspace.workspaceEdits(replay.files));
  }
  final project = [
    streams,
    editor,
    apps.thunder,
    apps.lichess,
  ].singleWhere((project) => project.name == name);
  final replay = Replay(project.root, project.revision, project.runner);
  if (project == apps.thunder || project == apps.lichess) {
    await apps.prepare(project);
    return (replay, apps.appEdits(project));
  }
  await fetch(project);
  await checkout(project);
  return (
    replay,
    project == streams ? streamEdits() : editorEdits(replay.files),
  );
}

Future<void> main(List<String> args) async {
  const bloc = {'sibling': mono.sibling, 'shared': mono.shared};
  final groups = [
    streams.name,
    'build',
    editor.name,
    apps.thunder.name,
    ...bloc.keys,
  ];
  final available = [...groups, apps.lichess.name];
  if (args.any((name) => !available.contains(name))) {
    stderr.writeln('Usage: dart run bench/run.dart [${available.join(' | ')}]');
    exitCode = 64;
    return;
  }
  final watch = Stopwatch()..start();
  final cwd = Directory.current.path;
  final output = File('build/bench/results.json');
  await output.parent.create(recursive: true);
  final results = <String, Json>{};
  final requested = args.isEmpty ? groups : args.toSet();
  final skipped = available.where((name) => !requested.contains(name)).toList();
  for (final name in skipped) {
    stdout.writeln('SKIP $name');
  }
  final revision = (await run('git', [
    'log',
    '-1',
    '--format=%H',
    '--',
    'bin',
    'lib',
    'pubspec.yaml',
  ], cwd)).trim();
  final report = {
    'selector': revision,
    'dart': Platform.version,
    'flutter': const LineSplitter()
        .convert(await run('flutter', ['--version'], cwd))
        .first,
    'results': results,
    'skipped': skipped,
  };
  await run(Platform.resolvedExecutable, [
    'compile',
    'exe',
    'bin/affected_tests.dart',
    '-o',
    selector,
  ], cwd);
  for (final name in requested) {
    var stage = 'setup';
    List<Edit> pending = [];
    try {
      stdout.writeln('RUN $name');
      if (bloc[name] case final sha?) {
        stage = 'monorepo replay';
        final row = mono.replay(sha);
        results[name] = row;
        for (final key in ['default', 'scoped', 'isolated', 'combined']) {
          final plan = row[key] as Json;
          final mode = plan['mode'] == 'full' ? 'FULL' : 'SELECTED';
          stdout.writeln('PASS $name $key $mode: ${plan['reason']}');
        }
        continue;
      }
      final (replay, edits) = await prepare(name);
      pending = edits;
      stage = 'baseline';
      final clean = await replay.tests(clean: true);
      stdout.writeln('PASS $name baseline: ${replay.files.length} files');
      final rows = results[name] = {'baseline_files': replay.files.length};
      while (pending.isNotEmpty) {
        final edit = pending.removeAt(0);
        stage = edit.name;
        stdout.writeln('RUN $name $stage');
        final row = rows[stage] = await replay.compare(edit, clean);
        stdout.writeln(
          'PASS $name $stage: ${row['selected']}/${row['total']} files, '
          '${(row['failures'] as List).length} matched, 0 missed, '
          '${row['selector_ms']} ms selector, ${row['total_ms']} ms total, ${row['full_ms']} ms full',
        );
      }
    } catch (error, stack) {
      exitCode = 1;
      stderr.writeln('FAIL $name $stage: $error\n$stack');
      (results[name] ??= {})['error'] = '$stage: $error';
      for (final edit in pending) {
        skipped.add('$name ${edit.name}');
        stdout.writeln('SKIP $name ${edit.name}');
      }
    } finally {
      await output.writeAsString(
        '${const JsonEncoder.withIndent('  ').convert({...report, 'elapsed_ms': watch.elapsedMilliseconds})}\n',
      );
    }
  }
  stdout.writeln('Wrote ${output.path} in ${watch.elapsed.inSeconds} s.');
}
