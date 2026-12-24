import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

Future<void> main() async {
  try {
    exitCode = await _run(Platform.environment);
  } on FormatException catch (error) {
    stderr.writeln('affected_tests action: ${error.message}');
    exitCode = 64;
  }
}

Future<int> _run(Map<String, String> environment) async {
  final extra = _words('options', environment['AFFECTED_OPTIONS']!);
  for (final input in const ['base', 'root']) {
    if (extra.any((word) => word.split('=').first == '--$input')) {
      throw FormatException('Set $input with its own input, not in options.');
    }
  }
  final options = [
    '--base=${environment['AFFECTED_BASE']!}',
    '--root=${environment['AFFECTED_ROOT']!}',
    ...extra,
  ];
  final command = _words('command', environment['AFFECTED_COMMAND']!);
  if (command.isNotEmpty &&
      const {
        '.bat',
        '.cmd',
      }.contains(p.extension(command.first).toLowerCase())) {
    throw const FormatException(
      'command cannot be a batch file, because Windows runs it in a shell.',
    );
  }
  final allowFull = switch (environment['AFFECTED_ALLOW_FULL']!) {
    'true' => true,
    'false' => false,
    final value => throw FormatException(
      "allow-full must be true or false, not '$value'.",
    ),
  };
  final cli = Platform.script.resolve('../bin/affected_tests.dart');

  final selection = await Process.start(Platform.resolvedExecutable, [
    cli.toFilePath(),
    'select',
    ...options,
  ]);
  final (json, _) = await (
    selection.stdout.transform(utf8.decoder).join(),
    stderr.addStream(selection.stderr),
  ).wait;
  final status = await selection.exitCode;
  if (status != 0) return status;

  final plan = jsonDecode(json) as Map<String, dynamic>;
  await _writeOutputs(File(environment['GITHUB_OUTPUT']!), plan);
  if (command.isEmpty) {
    stdout.writeln(jsonEncode(plan));
    return 0;
  }

  final run = await Process.start(Platform.resolvedExecutable, [
    cli.toFilePath(),
    'run',
    ...options,
    if (allowFull) '--allow-full',
    '--',
    ...command,
  ], mode: ProcessStartMode.inheritStdio);
  return run.exitCode;
}

List<String> _words(String input, String value) {
  if (value.contains(RegExp('["\']'))) {
    throw FormatException(
      '$input is split on whitespace without a shell, so it cannot contain quotes.',
    );
  }
  return value.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
}

Future<void> _writeOutputs(File file, Map<String, dynamic> plan) async {
  final packages =
      (plan['packages'] as List?)?.cast<Map<String, dynamic>>() ?? [plan];
  final tests = plan['tests'] as List?;
  final outputs = {
    'mode': plan['mode'] as String,
    'reason': plan['reason'] as String,
    'tests': tests == null ? '' : jsonEncode(tests),
    'selected-count': packages.fold(
      0,
      (count, package) => count + (package['tests'] as List).length,
    ),
    'total-count': plan['total_tests'],
    'plan': jsonEncode(plan),
  };
  final random = Random.secure();
  final delimiter = [
    for (var i = 0; i < 4; i++) random.nextInt(1 << 32).toRadixString(16),
  ].join('_');
  await file.writeAsString(
    [
      for (final MapEntry(:key, :value) in outputs.entries)
        '$key<<$delimiter\n$value\n$delimiter\n',
    ].join(),
    mode: FileMode.append,
  );
}
