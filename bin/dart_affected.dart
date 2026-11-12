import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:dart_affected/src/selector.dart';

Future<void> main(List<String> arguments) async {
  final parser = ArgParser(allowTrailingOptions: false)
    ..addOption(
      'base',
      help: 'Git ref to compare with HEAD through their merge base.',
    )
    ..addOption('root', defaultsTo: '.', help: 'Package directory.')
    ..addFlag(
      'allow-full',
      negatable: false,
      help: 'Allow run to execute a full plan.',
    )
    ..addFlag('help', abbr: 'h', negatable: false);
  try {
    if (arguments.isEmpty) {
      throw const FormatException('Expected select or run.');
    }
    final command = arguments.first;
    if (command == '--help' || command == '-h') {
      stdout.writeln(
        'dart_affected <select|run> --base <ref> [--root <package>] [--allow-full] [-- <test command>]\n${parser.usage}',
      );
      return;
    }
    if (command != 'select' && command != 'run') {
      throw FormatException('Unknown command: $command.');
    }
    final separator = arguments.indexOf('--');
    final options = parser.parse(
      arguments.sublist(1, separator < 0 ? arguments.length : separator),
    );
    if (options.flag('help')) {
      stdout.writeln(parser.usage);
      return;
    }
    final base = options.option('base');
    final testCommand = separator < 0
        ? <String>[]
        : arguments.sublist(separator + 1);
    if (base == null ||
        base.isEmpty ||
        options.rest.isNotEmpty ||
        (command == 'select' &&
            (separator >= 0 || options.flag('allow-full'))) ||
        (command == 'run' && testCommand.isEmpty)) {
      throw const FormatException(
        'Use select --base <ref>, or run --base <ref> [--allow-full] -- <test command>.',
      );
    }
    Map<String, Object> plan;
    final root = options.option('root')!;
    try {
      plan = await selectPlan(root, base);
    } on Exception catch (error) {
      stderr.writeln('dart_affected: $error');
      exitCode = 65;
      return;
    }
    if (command == 'select') {
      stdout.writeln(jsonEncode(plan));
      return;
    }
    stderr.writeln(jsonEncode(plan));
    if (plan['mode'] == 'full' && !options.flag('allow-full')) {
      stderr.writeln(
        'Full suite requires --allow-full. No tests were launched.',
      );
      exitCode = 65;
      return;
    }
    final tests = plan['tests']! as List<String>;
    if (plan['mode'] == 'selected' && tests.isEmpty) return;
    final process = await Process.start(
      testCommand.first,
      [...testCommand.skip(1), if (plan['mode'] == 'selected') ...tests],
      workingDirectory: root,
      mode: ProcessStartMode.inheritStdio,
    );
    exitCode = await process.exitCode;
  } on FormatException catch (error) {
    stderr.writeln('dart_affected: ${error.message}\n${parser.usage}');
    exitCode = 64;
  } on ProcessException catch (error) {
    stderr.writeln('dart_affected: $error');
    exitCode = 65;
  }
}
