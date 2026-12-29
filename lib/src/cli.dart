import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:affected_tests/src/execution.dart';
import 'package:affected_tests/src/plan.dart';
import 'package:affected_tests/src/test_directory.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

typedef TestRun = ({List<String> command, bool allowFull});

Future<void> runCli(
  List<String> arguments, {
  Future<TestRun> Function(Plan plan, bool workspace)? onSelected,
}) async {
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
    ..addFlag(
      'isolated-packages',
      negatable: false,
      help:
          'Skip unrelated Dart package changes. Use only when tests, generators and subprocesses never read from unrelated packages.',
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
    ..addFlag(
      'name-first',
      negatable: false,
      help:
          'Pass selected tests whose names match changed Dart files first (run only, incompatible with --timings).',
    )
    ..addOption(
      'timings',
      help:
          'Pass slower files first using timing history at this package-relative or absolute path.',
    )
    ..addFlag(
      'experimental-version-cache',
      negatable: false,
      help:
          'Reuse a pinned stable Flutter version in a fixed environment (run --timings with flutter test only).',
    )
    ..addOption(
      'jobs',
      defaultsTo: '1',
      valueHelp: 'count',
      help:
          'Packages that run tests at the same time with --workspace. Above 1, each prints its output when it ends. select ignores it.',
    )
    ..addFlag(
      'allow-full',
      defaultsTo: true,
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
        'affected_tests <select|run> --base <ref> [--root <package>] [--isolated-packages] [--test-dir <name>] [--full-on <glob>] [--ignore <glob>] [--no-allow-full] [-- <test command>]\n${parser.usage}',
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
      if (onSelected != null) {
        throw const FormatException('--help does not produce a plan.');
      }
      stdout.writeln(parser.usage);
      return;
    }
    final base = options.option('base');
    final testCommand = separator < 0
        ? <String>[]
        : arguments.sublist(separator + 1);
    final timings = options.option('timings');
    final nameFirst = options.flag('name-first');
    if (nameFirst && (command != 'run' || timings != null)) {
      throw const FormatException(
        '--name-first requires run without --timings.',
      );
    }
    if (timings != null && (command != 'run' || timings.isEmpty)) {
      throw const FormatException(
        'Timed execution requires run --timings <file>.',
      );
    }
    if (base == null ||
        base.isEmpty ||
        options.rest.isNotEmpty ||
        (command == 'select' &&
            (separator >= 0 || options.wasParsed('allow-full'))) ||
        (command == 'run' && testCommand.isEmpty)) {
      throw const FormatException(
        'Use select --base <ref>, or run --base <ref> [--no-allow-full] -- <test command>.',
      );
    }
    final explain = options.flag('explain');
    TestRun? validateRun(TestRun run) {
      if (run.command.isEmpty) return null;
      if (explain) throw const FormatException('--explain requires select.');
      return run;
    }

    final cliRun = validateRun((
      command: testCommand,
      allowFull: options.flag('allow-full'),
    ));
    final workspace = options.flag('workspace');
    if (workspace && timings != null) {
      throw const FormatException('Workspace timing is not supported.');
    }
    if (options.wasParsed('jobs') && !workspace) {
      throw const FormatException('--jobs requires --workspace.');
    }
    final jobs = int.tryParse(options.option('jobs')!);
    if (jobs == null || jobs < 1) {
      throw const FormatException('--jobs must be a positive integer.');
    }
    final testDirectory = TestDirectory(options.option('test-dir')!);
    if (timings != null && !testDirectory.isStandard) {
      throw const FormatException('--timings supports only --test-dir test.');
    }
    if (timings != null) validateTimedCommand(testCommand);
    final versionCache = options.flag('experimental-version-cache');
    if (versionCache && (timings == null || !isFlutterCommand(testCommand))) {
      throw const FormatException(
        '--experimental-version-cache requires run --timings <file> -- flutter test.',
      );
    }
    List<Glob> globs(String option) => [
      for (final pattern in options.multiOption(option))
        _parsePattern(option, pattern),
    ];
    final fullOn = globs('full-on');
    final ignore = globs('ignore');
    final String repository;
    final Plan plan;
    final root = options.option('root')!;
    try {
      (:repository, :plan) = await selectTests(
        root,
        base,
        workspace: workspace,
        isolatedPackages: options.flag('isolated-packages'),
        fullOn: fullOn,
        ignore: ignore,
        testDirectory: testDirectory,
        explain: explain,
      );
    } on Exception catch (error) {
      stderr.writeln('affected_tests: $error');
      exitCode = 65;
      return;
    }
    final run = onSelected == null
        ? cliRun
        : validateRun(await onSelected(plan, workspace));
    if (run == null) {
      stdout.writeln(jsonEncode(plan));
      return;
    }
    stderr.writeln(jsonEncode(plan));
    if (plan['mode'] == 'full' && (timings != null || !run.allowFull)) {
      stderr.writeln(
        timings != null
            ? 'Timed execution requires a selected plan. Run a full plan without --timings. No tests were launched.'
            : 'Full suite blocked by --no-allow-full. No tests were launched.',
      );
      exitCode = 65;
      return;
    }
    if (timings != null) {
      final tests =
          (plan['packages'] as List<Plan>).single['tests'] as List<String>;
      if (tests.isEmpty) return;
      exitCode = await runTimedTests(
        root: root,
        command: run.command,
        tests: tests,
        timingsPath: timings,
        versionCache: versionCache,
      );
      return;
    }
    exitCode = await runTests(
      repository,
      plan,
      run.command,
      testDirectory,
      jobs: jobs,
      nameFirst: nameFirst,
    );
  } on FormatException catch (error) {
    stderr.writeln('affected_tests: ${error.message}\n${parser.usage}');
    exitCode = 64;
  } on ProcessException catch (error) {
    stderr.writeln('affected_tests: $error');
    exitCode = 65;
  }
}

Glob _parsePattern(String option, String pattern) {
  if (pattern.startsWith(RegExp(r'\.?/')) || pattern.endsWith('/')) {
    throw FormatException(
      "Invalid --$option '$pattern': match files by their path from the repository root.",
    );
  }
  try {
    return Glob(
      pattern,
      context: p.Context(style: p.Style.posix, current: '/'),
    );
  } on FormatException catch (error) {
    throw FormatException("Invalid --$option '$pattern': ${error.message}");
  }
}
