import 'dart:io';

import 'package:path/path.dart' as p;

const repetitions = 5;

class Project {
  const Project({
    required this.name,
    required this.repository,
    required this.revision,
    required this.package,
    required this.runner,
    required this.source,
    required this.before,
    required this.after,
    required this.test,
  });

  final String name;
  final String repository;
  final String revision;
  final String package;
  final String runner;
  final String source;
  final String before;
  final String after;
  final String test;

  String get checkout => p.absolute('build', 'bench', '.cache', name);
  String get root => p.normalize(p.join(checkout, package));
}

const streams = Project(
  name: 'stream_transform',
  repository: 'https://github.com/dart-lang/tools.git',
  revision: '23cb6c3dc0c6ab6199b12f989ed804cd4341e96d',
  package: 'pkgs/stream_transform',
  runner: 'dart',
  source: 'lib/src/where.dart',
  before: 'if (await test(element))',
  after: 'if (!await test(element))',
  test: 'test/async_where_test.dart',
);

const editor = Project(
  name: 'appflowy_editor',
  repository: 'https://github.com/AppFlowy-IO/appflowy-editor.git',
  revision: '01eccc6ee36bd07698bd80915289fe7070478cd2',
  package: '.',
  runner: 'flutter',
  source: 'lib/src/core/document/path.dart',
  before: '..add(last + 1);',
  after: '..add(last + 2);',
  test: 'test/core/document/path_test.dart',
);

final selector = p.absolute('build', 'selector');

final benchmarkEnvironment = {
  for (final MapEntry(:key, :value) in Platform.environment.entries)
    if (!key.startsWith('GIT_')) key: value,
};

Future<ProcessResult> start(String executable, List<String> args, String cwd) =>
    Process.run(
      executable,
      args,
      workingDirectory: cwd,
      environment: benchmarkEnvironment,
      includeParentEnvironment: false,
    );

Future<String> run(String executable, List<String> args, String cwd) async {
  final result = await start(executable, args, cwd);
  if (result.exitCode != 0) {
    throw StateError(
      '$executable ${args.join(' ')}\n${result.stdout}\n${result.stderr}',
    );
  }
  return result.stdout as String;
}

Future<String> git(Project project, List<String> args) => run('git', [
  '--git-dir=${p.join(project.checkout, '.git')}',
  '--work-tree=${project.checkout}',
  ...args,
], project.checkout);

Future<void> fetch(Project project) async {
  if (!Directory(p.join(project.checkout, '.git')).existsSync()) {
    await Directory(project.checkout).create(recursive: true);
    await git(project, ['init', '--quiet']);
    if (project.package != '.') {
      await git(project, ['sparse-checkout', 'set', project.package]);
    }
  }
  final known = await start('git', [
    '--git-dir=${p.join(project.checkout, '.git')}',
    'cat-file',
    '-e',
    '${project.revision}^{commit}',
  ], project.checkout);
  if (known.exitCode != 0) {
    await git(project, [
      'fetch',
      '--quiet',
      '--depth=1',
      project.repository,
      project.revision,
    ]);
  }
}

Future<void> checkout(Project project, {String locks = 'bench/locks'}) async {
  await git(project, [
    'checkout',
    '--quiet',
    '--force',
    '--detach',
    project.revision,
  ]);
  await File(
    '$locks/${project.name}.lock',
  ).copy(p.join(project.root, 'pubspec.lock'));
  await run(project.runner, [
    'pub',
    'get',
    '--enforce-lockfile',
    '--no-example',
  ], project.root);
  await git(project, ['checkout', '--quiet', '--force', project.revision]);
  final status = await git(project, ['status', '--porcelain']);
  if (status.isNotEmpty) throw StateError('${project.name} is dirty:\n$status');
}
