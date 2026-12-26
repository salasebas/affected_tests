import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:affected_tests/src/cli.dart';
import 'package:affected_tests/src/plan.dart';
import 'package:path/path.dart' as p;

Future<void> main({ExtensionCheck? checkExtensions}) async {
  try {
    await _run(checkExtensions);
  } on FormatException catch (error) {
    stderr.writeln('affected_tests action: ${error.message}');
    exitCode = 64;
  }
}

Future<void> _run(ExtensionCheck? checkExtensions) async {
  final {
    'AFFECTED_OPTIONS': options,
    'AFFECTED_BASE': base,
    'AFFECTED_ROOT': root,
    'AFFECTED_COMMAND': rawCommand,
    'AFFECTED_ALLOW_FULL': rawAllowFull,
    'GITHUB_OUTPUT': output,
  } = Platform.environment;
  final extra = _words('options', options);
  for (final input in const ['base', 'root']) {
    if (extra.any((word) => word.split('=').first == '--$input')) {
      throw FormatException('Set $input with its own input, not in options.');
    }
  }
  final command = _words('command', rawCommand);
  if (command.isNotEmpty &&
      const {
        '.bat',
        '.cmd',
      }.contains(p.extension(command.first).toLowerCase())) {
    throw const FormatException(
      'command cannot be a batch file, because Windows runs it in a shell.',
    );
  }
  final allowFull = switch (rawAllowFull) {
    'true' => true,
    'false' => false,
    final value => throw FormatException(
      "allow-full must be true or false, not '$value'.",
    ),
  };
  await runCli(
    ['select', '--base=$base', '--root=$root', ...extra],
    checkExtensions: checkExtensions,
    onSelected: (plan) async {
      await _writeOutputs(
        File(output),
        plan,
        workspace: extra.contains('--workspace'),
      );
      return (command: command, allowFull: allowFull);
    },
  );
}

List<String> _words(String input, String value) {
  if (value.contains(RegExp('["\']'))) {
    throw FormatException(
      '$input is split on whitespace without a shell, so it cannot contain quotes.',
    );
  }
  return value.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
}

Future<void> _writeOutputs(
  File file,
  Plan plan, {
  required bool workspace,
}) async {
  final packages = plan['packages'] as List<Plan>;
  int count(int Function(Plan package) of) =>
      packages.fold(0, (total, package) => total + of(package));
  final outputs = {
    'mode': plan['mode'] as String,
    'reason': plan['reason'] as String,
    'tests': workspace ? '' : jsonEncode(packages.single['tests']),
    'selected-count': count((package) => (package['tests'] as List).length),
    'total-count': count((package) => package['total_tests'] as int),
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
