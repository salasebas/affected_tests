import 'dart:convert';
import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'cli_build.dart';

final project = Directory.current.path;
late String _cli;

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
      Process.run(_cli, args, workingDirectory: path);

  Future<Map<String, dynamic>> plan([List<String> extra = const []]) async {
    final result = await call(['select', '--base', 'baseline', ...extra]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  }
}

/// Gives every test in the calling suite the compiled CLI and a new repository.
Repo Function() useRepo() {
  late Repo repo;
  setUpAll(() async {
    final build = await Directory.systemTemp.createTemp('affected_tests_cli');
    addTearDown(() => build.delete(recursive: true));
    _cli = p.join(build.path, Platform.isWindows ? 'cli.exe' : 'cli');
    await installCli(project, _cli);
  });
  late Repo template;
  setUpAll(() async {
    template = Repo(await Directory.systemTemp.createTemp('fixture_template'));
    addTearDown(() => template.directory.delete(recursive: true));
    await template.git(['init', '-q', '--template=']);
    await template.git(['config', 'user.email', 'fixture@example.invalid']);
    await template.git(['config', 'user.name', 'Fixture']);
    await template.write('.gitignore', '.dart_tool/\nignored.dart\n');
    await template.write(
      'pubspec.yaml',
      'name: fixture\nenvironment:\n  sdk: ^3.8.0\n',
    );
    await template.write('lib/leaf.dart', 'int value = 1;\n');
    await template.write('lib/barrel.dart', "export 'leaf.dart';\n");
    await template.write(
      'test/helper.dart',
      "import 'package:fixture/barrel.dart';\n",
    );
    await template.write(
      'test/leaf_test.dart',
      "import 'helper.dart';\nvoid main() {}\n",
    );
    await template.write('test/other_test.dart', 'void main() {}\n');
    await template.commit();
    await template.git(['tag', 'baseline']);
  });
  setUp(() async {
    repo = Repo(await Directory.systemTemp.createTemp('affected tests '));
    await _copyDirectory(template.directory, repo.directory);
    final config = await loadPackageConfigUri(
      File(p.join(project, '.dart_tool/package_config.json')).uri,
    );
    await repo.write(
      '.dart_tool/package_config.json',
      jsonEncode({
        'configVersion': 2,
        'packages': [
          for (final package in config.packages)
            {
              'name': package.name,
              'rootUri': package.root.toString(),
              'packageUri': package.packageUriRoot.toString(),
              'languageVersion': '3.8',
            },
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

Future<void> _copyDirectory(Directory source, Directory target) async {
  await for (final entity in source.list()) {
    final path = p.join(target.path, p.basename(entity.path));
    if (entity is Directory) {
      await _copyDirectory(entity, await Directory(path).create());
    } else {
      await (entity as File).copy(path);
    }
  }
}
