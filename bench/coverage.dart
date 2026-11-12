import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.length > 1 ||
      (args.isNotEmpty && !args.single.startsWith('--replay='))) {
    stderr.writeln('Usage: dart bench/coverage.dart [--replay=results.json]');
    exitCode = 64;
    return;
  }
  final repository = Directory.current;
  final output = Directory(
    'build/bench/.coverage-${DateTime.now().toUtc().microsecondsSinceEpoch}',
  ).absolute;
  final fixture = Directory('${output.path}/fixture');
  await fixture.create(recursive: true);
  stderr.writeln('Coverage experiment: ${output.path}');
  await File(
    '${output.path}/results.json',
  ).writeAsString(jsonEncode({'schema': 1, 'complete': false}));
  final setup = Stopwatch()..start();
  for (final entity in Directory('bench/coverage').listSync(recursive: true)) {
    if (entity is! File) continue;
    final relative = entity.path
        .substring('bench/coverage/'.length)
        .replaceFirst(RegExp(r'\.dart\.txt$'), '.dart');
    final target = File('${fixture.path}/$relative');
    await target.parent.create(recursive: true);
    await entity.copy(target.path);
  }
  await File('bench/coverage.dart').copy('${output.path}/launcher.dart.txt');
  if (args.isNotEmpty) {
    final snapshot =
        jsonDecode(
              await File(
                args.single.substring('--replay='.length),
              ).readAsString(),
            )
            as Map<String, dynamic>;
    final previous =
        (snapshot['coverage_experiment'] ?? snapshot) as Map<String, dynamic>;
    if (previous['schema'] != 1 || previous['complete'] != true) {
      throw StateError('Replay requires a complete schema-1 experiment.');
    }
    await File(
      '${fixture.path}/pubspec.lock',
    ).writeAsString(previous['lockfile'] as String);
  }
  Future<void> prepare(List<String> command) async {
    final result = await Process.run(
      Platform.resolvedExecutable,
      command,
      workingDirectory: fixture.path,
    );
    await File('${output.path}/setup.log').writeAsString(
      '${command.join(' ')}\n${result.stdout}${result.stderr}\n',
      mode: FileMode.append,
    );
    if (result.exitCode != 0) {
      throw StateError('Preparation failed; see ${output.path}/setup.log');
    }
  }

  await prepare(['pub', 'get', if (args.isNotEmpty) '--enforce-lockfile']);
  await prepare(['compile', 'exe', 'collector.dart', '-o', 'collector']);
  await prepare(['analyze', '--fatal-infos', '.']);
  setup.stop();
  final revision = await Process.run('git', ['rev-parse', 'HEAD']);
  final process = await Process.start(
    Platform.resolvedExecutable,
    [
      'run',
      'experiment.dart',
      output.path,
      (revision.stdout as String).trim(),
      '${setup.elapsedMicroseconds / 1000}',
      repository.path,
    ],
    workingDirectory: fixture.path,
    mode: ProcessStartMode.inheritStdio,
  );
  exitCode = await process.exitCode;
}
