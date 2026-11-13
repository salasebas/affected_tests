import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.length > 1 ||
      (args.isNotEmpty && !args.single.startsWith('--replay='))) {
    throw ArgumentError(
      'Usage: dart bench/crystalball_pilot.dart [--replay=results.json]',
    );
  }
  final repository = Directory.current.absolute.path;
  final dirty = await Process.run('git', [
    'status',
    '--porcelain',
    '--untracked-files=all',
    '--',
    'lib',
    'bin',
    'pubspec.yaml',
  ], workingDirectory: repository);
  if (dirty.exitCode != 0 || dirty.stdout.toString().isNotEmpty) {
    throw StateError('Commit selector changes before measuring.');
  }
  final output = Directory(
    '$repository/build/bench/.crystalball-${DateTime.now().toUtc().microsecondsSinceEpoch}',
  );
  final harness = Directory('${output.path}/harness');
  await harness.create(recursive: true);
  stderr.writeln('Crystalball-inspired pilot: ${output.path}');
  await File(
    '${output.path}/results.json',
  ).writeAsString(jsonEncode({'schema': 1, 'complete': false}));
  for (final file in Directory(
    'bench/crystalball',
  ).listSync().whereType<File>()) {
    final name = file.uri.pathSegments.last.replaceFirst(
      RegExp(r'\.dart\.txt$'),
      '.dart',
    );
    await file.copy('${harness.path}/$name');
  }
  final prepare = Stopwatch()..start();
  Future<void> setup(
    String executable,
    List<String> command,
    String directory,
  ) async {
    final result = await Process.run(
      executable,
      command,
      workingDirectory: directory,
    );
    await File('${output.path}/setup.log').writeAsString(
      '${jsonEncode([executable, ...command])}\n${result.stdout}${result.stderr}\n',
      mode: FileMode.append,
    );
    if (result.exitCode != 0) {
      throw StateError('Setup failed: ${output.path}/setup.log');
    }
  }

  final consumer = '${output.path}/http/pkgs/http_parser';
  await setup('git', [
    'clone',
    '--quiet',
    'https://github.com/dart-lang/http.git',
    '${output.path}/http',
  ], repository);
  await setup('git', [
    'checkout',
    '--quiet',
    '--detach',
    'c71cb6d164de518f1f6f3724539c24b0e3783440',
  ], '${output.path}/http');
  Map<String, dynamic>? replay;
  if (args.isNotEmpty) {
    replay =
        jsonDecode(
              await File(
                args.single.substring('--replay='.length),
              ).readAsString(),
            )
            as Map<String, dynamic>;
    if (replay['schema'] != 1 || replay['complete'] != true) {
      throw StateError('Replay requires a complete schema-1 record.');
    }
    await File(
      '$consumer/pubspec.lock',
    ).writeAsString(replay['consumer_lockfile'] as String);
    await File(
      '${harness.path}/pubspec.lock',
    ).writeAsString(replay['harness_lockfile'] as String);
    await File(
      '$repository/pubspec.lock',
    ).writeAsString(replay['selector_lockfile'] as String);
  }
  if (replay == null) {
    for (final entry in {
      'consumer': '$consumer/pubspec.lock',
      'harness': '${harness.path}/pubspec.lock',
      'selector': '$repository/pubspec.lock',
    }.entries) {
      await File(
        'bench/crystalball/locks/${entry.key}.lock.txt',
      ).copy(entry.value);
    }
  }
  final dart = Platform.resolvedExecutable;
  await setup(dart, ['pub', 'get', '--enforce-lockfile'], consumer);
  await setup(dart, ['pub', 'get', '--enforce-lockfile'], harness.path);
  await setup(dart, ['pub', 'get', '--enforce-lockfile'], repository);
  await setup(dart, [
    'compile',
    'exe',
    'collector.dart',
    '-o',
    '${output.path}/collector',
  ], harness.path);
  await setup(dart, [
    'compile',
    'exe',
    'bin/dart_affected.dart',
    '-o',
    '${output.path}/selector',
  ], repository);
  await setup(dart, ['analyze', '--fatal-infos', '.'], harness.path);
  prepare.stop();
  final process = await Process.start(
    dart,
    [
      'run',
      'experiment.dart',
      output.path,
      repository,
      consumer,
      '${prepare.elapsedMicroseconds / 1000}',
    ],
    workingDirectory: harness.path,
    mode: ProcessStartMode.inheritStdio,
  );
  exitCode = await process.exitCode;
}
