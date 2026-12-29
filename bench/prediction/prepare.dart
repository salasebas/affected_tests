import 'dart:io';

import 'package:path/path.dart' as p;

import '../project.dart';
import 'cases.dart';
import 'measure.dart';

Future<void> prepare(String name) async {
  final (checkout: directory, repository: remote, :package, :runner) = source(
    name,
  );
  final cwd = p.normalize(p.join(directory, package));
  final tip = history[name] ?? heldOut[name] ?? streams.revision;
  await Directory(directory).create(recursive: true);
  Future<String> git(List<String> args) => run('git', args, directory);
  if (!Directory(p.join(directory, '.git')).existsSync()) {
    await git(['init', '-q']);
    if (package != '.') {
      await git([
        'sparse-checkout',
        'set',
        package,
        if (package == 'packages/flutter_bloc') 'packages/bloc',
      ]);
    }
  } else if ((await git(['status', '--porcelain'])).isNotEmpty) {
    throw StateError('Dirty checkout in $directory');
  }
  if ((await start('git', ['cat-file', '-e', tip], directory)).exitCode != 0) {
    await git(['fetch', '--quiet', '--depth=2', remote, tip]);
  }
  final base = name == 'streams' ? tip : '$tip^';
  await git(['checkout', '-q', '--detach', base]);
  if (name == 'provided') {
    final exclude = File('$directory/.git/info/exclude');
    for (final member in ['bloc', 'flutter_bloc']) {
      final path = 'packages/$member/pubspec_overrides.yaml';
      File('$directory/$path').writeAsStringSync(
        [
          'resolution:',
          if (member == 'flutter_bloc')
            'dependency_overrides:\n  bloc:\n    path: ../bloc',
          '',
        ].join('\n'),
      );
      if (!exclude.readAsLinesSync().contains(path)) {
        exclude.writeAsStringSync('$path\n', mode: FileMode.append);
      }
    }
  }
  final lock = File(p.join(cwd, 'pubspec.lock'));
  final snapshot = switch (name) {
    'editor' => 'bench/locks/appflowy_editor.lock',
    'streams' || 'cancel' => 'bench/locks/stream_transform.lock',
    'http' || 'chunked' => 'bench/prediction/locks/$name.lock',
    _ when heldOut.containsKey(name) => 'bench/hybrid/locks/$name.lock',
    _ => 'bench/prediction/locks/flutter_bloc.lock',
  };
  await File(snapshot).copy(lock.path);
  await run(runner, ['pub', 'get', '--no-example', '--enforce-lockfile'], cwd);
  if (runner == 'flutter') {
    final changed = (await git(['diff', '--name-only'])).trim();
    if (changed.endsWith('analysis_options.yaml')) {
      await git(['restore', '--', changed]);
    }
  }
  print('$name ${(await git(['rev-parse', 'HEAD'])).trim()}');
}

Future<void> main(List<String> args) async {
  output.createSync(recursive: true);
  for (final name in args.isEmpty ? ['streams', ...history.keys] : args) {
    await prepare(name);
  }
}
