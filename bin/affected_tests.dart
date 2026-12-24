import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:affected_tests/src/execution.dart';
import 'package:affected_tests/src/selector.dart';
import 'package:affected_tests/src/test_directory.dart';
import 'package:affected_tests/src/workspace.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> arguments) async {
  final parser = ArgParser(allowTrailingOptions: false)
    ..addOption(
      'base',
      help: 'Git ref to compare with HEAD through their merge base.',
    )
    ..addOption('root', defaultsTo: '.', help: 'Package directory.')
    ..addOption(
      'test-dir',
      defaultsTo: 'test',
      valueHelp: 'name',
      help:
          'Directory at the package root whose tests are selected. A full run appends any other name than test to the command.',
    )
    ..addFlag(
      'workspace',
      negatable: false,
      help: 'Select across resolved local packages.',
    )
    ..addMultiOption(
      'package',
      splitCommas: false,
      help:
          'Limit --workspace to --root, these roots, and their resolved local packages; disables repository discovery.',
    )
    ..addMultiOption(
      'full-on',
      splitCommas: false,
      valueHelp: 'glob',
      help:
          'Require a full plan when a changed repository-relative path matches; repeatable.',
    )
    ..addFlag(
      'explain',
      negatable: false,
      help:
          'Add the shortest import chain from each selected test to a changed file (select only).',
    )
    ..addMultiOption(
      'ignore',
      splitCommas: false,
      valueHelp: 'glob',
      help:
          'Exclude matching repository-relative paths from selection. Use only for files that cannot affect the tests. Repeatable.',
    )
    ..addOption(
      'timings',
      help:
          'Opt in to timing history at this package-relative or absolute path.',
    )
    ..addOption(
      'shards',
      defaultsTo: '1',
      help: 'Maximum runner processes for a timed run.',
    )
    ..addOption(
      'concurrency',
      defaultsTo: '1',
      help: 'Total suite concurrency budget across timed workers.',
    )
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
        'affected_tests <select|run> --base <ref> [--root <package>] [--test-dir <name>] [--full-on <glob>] [--ignore <glob>] [--allow-full] [-- <test command>]\n${parser.usage}',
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
    final timings = options.option('timings');
    final shards = int.tryParse(options.option('shards')!);
    final concurrency = int.tryParse(options.option('concurrency')!);
    final scheduling =
        timings != null ||
        options.wasParsed('shards') ||
        options.wasParsed('concurrency');
    if (scheduling &&
        (command != 'run' ||
            timings == null ||
            timings.isEmpty ||
            shards == null ||
            shards < 1 ||
            concurrency == null ||
            concurrency < 1)) {
      throw const FormatException(
        'Timed execution requires run --timings <file>, with positive --shards and --concurrency.',
      );
    }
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
    final explain = options.flag('explain');
    if (explain && command != 'select') {
      throw const FormatException('--explain requires select.');
    }
    final workspace = options.flag('workspace');
    if ((!workspace && options.multiOption('package').isNotEmpty) ||
        (workspace && scheduling)) {
      throw const FormatException(
        '--package requires --workspace; workspace timing is not supported.',
      );
    }
    final testDirectory = TestDirectory(options.option('test-dir')!);
    if (scheduling && !testDirectory.isStandard) {
      throw const FormatException('--timings supports only --test-dir test.');
    }
    if (scheduling) validateTimedCommand(testCommand, shards!);
    List<Glob> globs(String option) => [
      for (final pattern in options.multiOption(option))
        _parsePattern(option, pattern),
    ];
    final fullOn = globs('full-on');
    final ignore = globs('ignore');
    Map<String, Object> plan;
    final root = options.option('root')!;
    try {
      plan = workspace
          ? await selectWorkspace(
              root,
              base,
              options.multiOption('package'),
              fullOn,
              ignore,
              testDirectory,
              explain: explain,
            )
          : await selectPlan(
              root,
              base,
              fullOn,
              ignore,
              testDirectory,
              explain: explain,
            );
    } on Exception catch (error) {
      stderr.writeln('affected_tests: $error');
      exitCode = 65;
      return;
    }
    if (command == 'select') {
      stdout.writeln(jsonEncode(plan));
      return;
    }
    stderr.writeln(jsonEncode(plan));
    if (plan['mode'] == 'full' && (scheduling || !options.flag('allow-full'))) {
      stderr.writeln(
        scheduling
            ? 'Timed execution requires a selected plan. Run a full plan without --timings. No tests were launched.'
            : 'Full suite requires --allow-full. No tests were launched.',
      );
      exitCode = 65;
      return;
    }
    if (workspace) {
      exitCode = await runWorkspace(plan, testCommand, testDirectory);
      return;
    }
    final tests = plan['tests']! as List<String>;
    if (plan['mode'] == 'selected' && tests.isEmpty) return;
    if (scheduling) {
      exitCode = await runTimedTests(
        root: root,
        command: testCommand,
        tests: tests,
        timingsPath: timings!,
        shards: shards!,
        concurrency: concurrency!,
      );
      return;
    }
    final process = await Process.start(
      testCommand.first,
      [
        ...testCommand.skip(1),
        ...plan['mode'] == 'full' ? testDirectory.fullRunArguments : tests,
      ],
      workingDirectory: root,
      mode: ProcessStartMode.inheritStdio,
    );
    exitCode = await process.exitCode;
  } on FormatException catch (error) {
    stderr.writeln('affected_tests: ${error.message}\n${parser.usage}');
    exitCode = 64;
  } on ProcessException catch (error) {
    stderr.writeln('affected_tests: $error');
    exitCode = 65;
  }
}

bool _hasUnmatchableAlternative(String pattern) {
  final literals = RegExp(r'(?:\\.|\[(?:\\.|[^\]])*\]|[^/{},.])+');
  final braces = RegExp(r'\{([^{}]*)\}');
  final names = RegExp(r'[x.]*x[x.]*|\.{3,}');
  final unescaped = pattern.replaceAllMapped(
    RegExp(r'\\(.)'),
    (match) => const ['/', '.'].contains(match[1]) ? match[1]! : match[0]!,
  );
  var shapes = {unescaped.replaceAll(literals, 'x')};
  while (shapes.any(braces.hasMatch)) {
    shapes = {
      for (final shape in shapes)
        for (final option in braces.firstMatch(shape)![1]!.split(','))
          shape.replaceFirst(braces, option).replaceAll(names, 'x'),
    };
  }
  return shapes.any(
    (shape) => shape.split('/').any(const ['', '.', '..'].contains),
  );
}

Glob _parsePattern(String option, String pattern) {
  try {
    final glob = Glob(
      pattern,
      context: p.Context(style: p.Style.posix, current: '/'),
    );
    if (_hasUnmatchableAlternative(pattern)) {
      throw const FormatException(
        "use repository-relative paths without empty, '.' or '..' segments.",
      );
    }
    return glob..matches('');
  } on FormatException catch (error) {
    throw FormatException("Invalid --$option '$pattern': ${error.message}");
  } on StateError {
    throw FormatException(
      "Invalid --$option '$pattern': leading braces cannot contain an empty alternative.",
    );
  }
}
