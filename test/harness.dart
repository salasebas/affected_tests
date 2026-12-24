import 'dart:convert';
import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final project = Directory.current.path;
late String cli;

class Repo {
  Repo(this.directory);
  final Directory directory;
  String get path => directory.path;

  Future<void> write(String name, String content) async {
    final file = File(p.join(path, name));
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  Future<String> git(List<String> args) async {
    final result = await Process.run('git', args, workingDirectory: path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return (result.stdout as String).trim();
  }

  Future<void> commit() async {
    await git(['add', '.']);
    await git(['commit', '-qm', 'fixture']);
  }

  Future<ProcessResult> call(List<String> args) =>
      Process.run(cli, args, workingDirectory: path);

  Future<Map<String, dynamic>> plan([List<String> extra = const []]) async {
    final result = await call(['select', '--base', 'baseline', ...extra]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  }
}

Repo Function() useFixture() {
  late Repo template;
  late List<Map<String, Object>> packages;
  late Repo repo;
  setUpAll(() async {
    cli = await _compileCli();
    template = Repo(await Directory.systemTemp.createTemp('affected_fixture_'));
    addTearDown(() => template.directory.delete(recursive: true));
    await _createTemplate(template);
    final config = await loadPackageConfigUri(
      File(p.join(project, '.dart_tool/package_config.json')).uri,
    );
    packages = [
      for (final package in config.packages)
        {
          'name': package.name,
          'rootUri': package.root.toString(),
          'packageUri': package.packageUriRoot.toString(),
          'languageVersion': '3.8',
        },
    ];
  });
  setUp(() async {
    repo = Repo(await Directory.systemTemp.createTemp('affected tests '));
    await _copy(template.directory, repo.directory);
    await repo.write(
      '.dart_tool/package_config.json',
      jsonEncode({
        'configVersion': 2,
        'packages': [
          ...packages,
          {
            'name': 'fixture',
            'rootUri': Directory(repo.path).uri.toString(),
            'packageUri': 'lib/',
            'languageVersion': '3.8',
          },
        ],
      }),
    );
  });
  tearDown(() async {
    if (await repo.directory.exists()) {
      await repo.directory.delete(recursive: true);
    }
  });
  return () => repo;
}

Future<void> _createTemplate(Repo repo) async {
  await repo.git(['init', '-q', '--template=']);
  for (final MapEntry(:key, :value) in {
    'user.email': 'fixture@example.invalid',
    'user.name': 'Fixture',
    'gc.auto': '0',
    'maintenance.auto': 'false',
  }.entries) {
    await repo.git(['config', key, value]);
  }
  for (final MapEntry(:key, :value) in {
    '.gitignore': '.dart_tool/\nignored.dart\n',
    'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.8.0\n',
    'lib/leaf.dart': 'int value = 1;\n',
    'lib/barrel.dart': "export 'leaf.dart';\n",
    'test/helper.dart': "import 'package:fixture/barrel.dart';\n",
    'test/leaf_test.dart': "import 'helper.dart';\nvoid main() {}\n",
    'test/other_test.dart': 'void main() {}\n',
  }.entries) {
    await repo.write(key, value);
  }
  await repo.commit();
  await repo.git(['tag', 'baseline']);
}

Future<void> _copy(Directory from, Directory to) async {
  await for (final entry in from.list()) {
    final target = p.join(to.path, p.basename(entry.path));
    if (entry is Directory) {
      await _copy(entry, await Directory(target).create());
    } else {
      await (entry as File).copy(target);
    }
  }
}

Future<String> _compileCli() async {
  final output = Directory(p.join(project, '.dart_tool', 'test_cli'));
  await output.create(recursive: true);
  final executable = File(
    p.join(output.path, Platform.isWindows ? 'cli.exe' : 'cli'),
  );
  final stamp = File(p.join(output.path, 'inputs'));
  final lock = File(p.join(output.path, '$pid.lock'));
  while (true) {
    try {
      await lock.create(exclusive: true);
      break;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
  try {
    final inputs = await _cliInputs();
    if (await executable.exists() &&
        await stamp.exists() &&
        await stamp.readAsString() == inputs) {
      return executable.path;
    }
    final build = await output.createTemp('build_');
    try {
      final compiled = p.join(build.path, p.basename(executable.path));
      final result = await Process.run(Platform.resolvedExecutable, [
        'compile',
        'exe',
        p.join(project, 'bin/affected_tests.dart'),
        '-o',
        compiled,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      await File(compiled).rename(executable.path);
      await stamp.writeAsString(inputs);
    } finally {
      await build.delete(recursive: true);
    }
    return executable.path;
  } finally {
    await lock.delete();
  }
}

Future<String> _cliInputs() async {
  final sources = [
    for (final directory in ['bin', 'lib'])
      await for (final entry in Directory(
        p.join(project, directory),
      ).list(recursive: true))
        if (entry is File) entry.path,
  ]..sort();
  return jsonEncode({
    'sdk': Platform.version,
    for (final path in [
      p.join(project, '.dart_tool/package_config.json'),
      ...sources,
    ])
      path: await File(path).readAsString(),
  });
}
