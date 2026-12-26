import 'dart:convert';
import 'dart:io';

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

  /// The selected tests of each package, by package root.
  Future<Map<String, Object?>> selected([List<String> extra = const []]) async {
    final result = await plan(extra);
    expect(result['mode'], 'selected', reason: '${result['reason']}');
    return testsByRoot(result);
  }

  Future<void> expectFull(
    Object reason, [
    List<String> extra = const [],
  ]) async {
    final result = await plan(extra);
    expect(result['mode'], 'full', reason: '$reason');
    expect(result['reason'], contains(reason));
    for (final package in result['packages'] as List) {
      expect((package as Map)['tests'], hasLength(package['total_tests']));
    }
  }

  Future<void> baseline([Map<String, String> files = const {}]) async {
    for (final MapEntry(:key, :value) in files.entries) {
      await write(key, value);
    }
    await commit();
    await git(['tag', '-f', 'baseline']);
  }

  Future<void> reset() async {
    await git(['reset', '-q', '--hard', 'baseline']);
    await git(['clean', '-qfd']);
  }

  /// Writes what `pub get` at [at] leaves in `.dart_tool/`. [packages] maps each
  /// name to its root, and [dependencies] to the packages it declares.
  Future<void> resolve(
    Map<String, String> packages, {
    String at = '.',
    String? pubCache,
    Map<String, List<String>> dependencies = const {},
  }) async {
    await write(
      '$at/.dart_tool/package_config.json',
      jsonEncode({
        'configVersion': 2,
        if (pubCache != null) 'pubCache': p.toUri(pubCache).toString(),
        'packages': [
          for (final MapEntry(key: name, value: root) in packages.entries)
            {
              'name': name,
              'rootUri': '${Directory(p.normalize(p.join(path, root))).uri}',
              'packageUri': 'lib/',
              'languageVersion': '3.8',
            },
        ],
      }),
    );
    await write(
      '$at/.dart_tool/package_graph.json',
      jsonEncode({
        'packages': [
          for (final name in packages.keys)
            {'name': name, 'dependencies': dependencies[name] ?? const []},
        ],
      }),
    );
  }

  /// Writes a script that records its arguments, and returns the command.
  Future<List<String>> recorder({int exitCode = 0}) async {
    await write('.dart_tool/record.dart', '''
import 'dart:convert';
import 'dart:io';
void main(List<String> arguments) {
  File.fromUri(Platform.script.resolve('runs')).writeAsStringSync(
    '\${jsonEncode([Directory.current.resolveSymbolicLinksSync(), ...arguments])}\\n',
    mode: FileMode.append,
  );
  exitCode = $exitCode;
}
''');
    return [
      Platform.resolvedExecutable,
      p.join(path, '.dart_tool', 'record.dart'),
    ];
  }

  /// The working directory and arguments of every recorded run.
  Future<List<Object?>> runs() async {
    final file = File(p.join(path, '.dart_tool', 'runs'));
    if (!await file.exists()) return [];
    return [
      for (final line in await file.readAsLines())
        _run(jsonDecode(line) as List),
    ];
  }

  List<Object?> _run(List<dynamic> run) => [
    p.posix.joinAll(p.split(p.relative(run.first as String, from: path))),
    ...run.skip(1),
  ];
}

Map<String, dynamic> singlePackage(Map<String, dynamic> plan) =>
    (plan['packages'] as List).single as Map<String, dynamic>;

Map<String, Object?> testsByRoot(Map<String, dynamic> plan) => {
  for (final package in plan['packages'] as List)
    (package as Map)['root'] as String: package['tests'],
};

Repo Function() useFixture() {
  late Repo template;
  late Repo repo;
  setUpAll(() async {
    cli = await _compileCli();
    template = Repo(await Directory.systemTemp.createTemp('affected_fixture_'));
    addTearDown(() => template.directory.delete(recursive: true));
    await _createTemplate(template);
  });
  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('affected tests ');
    repo = Repo(Directory(await directory.resolveSymbolicLinks()));
    await _copy(template.directory, repo.directory);
    await repo.resolve({'fixture': '.'});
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
