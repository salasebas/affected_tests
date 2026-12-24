import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Copies the CLI for the current sources to [destination].
///
/// Compiles only when no build matches the sources. Suites run as isolates of
/// one `dart test` process, so a lock named after the process lets one suite
/// compile while the others wait.
Future<void> installCli(String project, String destination) async {
  final builds = Directory(p.join(project, '.dart_tool', 'affected_tests_cli'));
  await builds.create(recursive: true);
  final lock = File(p.join(builds.path, '$pid.lock'));
  while (true) {
    final key = await _sourceKey(project);
    final build = File(p.join(builds.path, key));
    if (await build.exists()) {
      await build.copy(destination);
      return;
    }
    try {
      await lock.create(exclusive: true);
    } on PathExistsException {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      continue;
    }
    try {
      if (await build.exists()) continue;
      await _deleteOldBuilds(builds);
      final output = '${lock.path}.exe';
      final result = await Process.run(Platform.resolvedExecutable, [
        'compile',
        'exe',
        p.join(project, 'bin', 'affected_tests.dart'),
        '-o',
        output,
      ]);
      if (result.exitCode != 0) {
        throw StateError('${result.stdout}\n${result.stderr}');
      }
      // An edit during compilation leaves a build that matches neither version.
      if (await _sourceKey(project) == key) {
        await File(output).rename(build.path);
      }
    } finally {
      await lock.delete();
    }
  }
}

Future<String> _sourceKey(String project) async {
  final sources = [
    for (final directory in ['bin', 'lib'])
      await for (final entity in Directory(
        p.join(project, directory),
      ).list(recursive: true))
        if (entity is File) entity.path,
  ]..sort();
  final config = p.join(project, '.dart_tool', 'package_config.json');
  final contents = [
    Platform.version,
    for (final path in [config, ...sources]) ...[
      path,
      await File(path).readAsString(),
    ],
  ];
  return sha256.convert(utf8.encode(jsonEncode(contents))).toString();
}

Future<void> _deleteOldBuilds(Directory builds) async {
  final limit = DateTime.now().subtract(const Duration(hours: 1));
  await for (final entity in builds.list()) {
    if (entity is File && (await entity.lastModified()).isBefore(limit)) {
      await entity.delete();
    }
  }
}
