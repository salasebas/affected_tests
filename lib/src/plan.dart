import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'directives.dart';
import 'git_changes.dart';
import 'packages.dart';
import 'source_graph.dart';
import 'test_directory.dart';

typedef Plan = Map<String, Object>;
typedef ExtensionCheck =
    Future<String?> Function(
      GitChanges changes,
      Map<String, String> changed,
      List<SourceGraph> graphs,
      Set<String> selected,
    );

/// Selects tests for the package at [root], or for every package in the
/// repository that contains it with [workspace].
Future<({String repository, Plan plan})> selectTests(
  String root,
  String base, {
  required bool workspace,
  required TestDirectory testDirectory,
  required bool explain,
  required List<Glob> fullOn,
  required List<Glob> ignore,
  ExtensionCheck? checkExtensions,
  bool isolatedPackages = false,
}) async {
  root = await Directory(root).resolveSymbolicLinks();
  bool ignored(String path) => ignore.any((glob) => glob.matches(path));
  return GitChanges.readDuring(root, base, (repository, pending) async {
    final packages = await readPackages(
      repository,
      workspace ? null : root,
      ignored,
      testDirectory,
    );
    if (!testDirectory.isStandard) {
      final roots = [
        for (final package in packages)
          if (await testDirectory.existsIn(package.root)) package.root,
      ];
      if (roots.isEmpty) {
        throw FormatException(
          'Missing test directory: ${testDirectory.name}/.',
        );
      }
    }
    final graphs = await _buildGraphs(packages);
    final changes = await pending;
    final changed = {
      for (final path in changes.paths)
        if (!ignored(path)) path: p.normalize(p.join(repository, path)),
    };
    var fullReason =
        _forced(changes.paths, fullOn) ??
        _workspaceProblem(packages) ??
        graphs.map((graph) => graph.problem).nonNulls.firstOrNull;
    var hasAliases = false;
    if (fullReason == null) {
      try {
        hasAliases = SourceGraph.linkAliases(graphs, changed.values);
      } on FileSystemException catch (error) {
        fullReason = 'Cannot identify source file: ${error.path}.';
      }
    }
    final isolated = <String>[];
    if (isolatedPackages) {
      final targets = [
        for (final package in packages)
          if (_runsInFullPlan(package.root, testDirectory, packages.length))
            package,
      ];
      final isolation = PackageIsolation(
        repository,
        targets,
        graphs.expand((graph) => graph.files),
      );
      isolated.addAll(
        changed.keys.where((path) => isolation.excludes(changed[path]!)),
      );
      isolated.forEach(changed.remove);
    }
    fullReason ??= _untraceable(changed, packages, graphs);
    final chains = {
      if (explain && fullReason == null)
        for (final graph in graphs)
          ...graph.shortestChains(
            changed.values,
            (path) => _slash(p.relative(path, from: repository)),
          ),
    };
    final selected = {
      if (explain)
        ...chains.keys
      else if (fullReason == null)
        for (final graph in graphs) ...graph.affected(changed.values),
    };
    final member = checkExtensions == null || hasAliases
        ? null
        : await checkExtensions(changes, changed, graphs, selected);
    final Plan plan = {
      'mode': fullReason == null ? 'selected' : 'full',
      'reason':
          fullReason ??
          switch ((changes.paths.isEmpty, changed.isEmpty, selected.isEmpty)) {
            _ when member != null =>
              'Tests that can use the changed extension member $member.',
            (true, _, _) => 'No changed files; no tests to run.',
            (_, true, _) when isolated.isNotEmpty =>
              'No inputs remain after package isolation and ignores.',
            (_, true, _) => 'Every changed file is ignored; no tests to run.',
            (_, _, true) =>
              'Only tests outside ${testDirectory.name}/ depend on the changed Dart sources; no tests to run.',
            _ => 'Tests that import the changed files.',
          },
      'base': changes.base,
      'head': changes.head,
      'changed_files': changes.paths,
      if (isolated.isNotEmpty) 'isolated_files': isolated,
      'packages': [
        for (final package in packages)
          {
            'name': package.name,
            'root': _slash(p.relative(package.root, from: repository)),
            'tests': [
              for (final test in package.tests)
                if (fullReason != null || selected.contains(test))
                  _slash(p.relative(test, from: package.root)),
            ]..sort(),
            if (explain && fullReason == null)
              'explanations': {
                for (final test in package.tests)
                  if (selected.contains(test))
                    _slash(p.relative(test, from: package.root)): chains[test],
              },
            'total_tests': package.tests.length,
          },
      ],
    };
    return (repository: repository, plan: plan);
  });
}

/// One graph for each resolution, because packages of a workspace share theirs.
/// They share the directives, because a file has the same ones in all of them.
/// Reads every source first and together, because that is faster than reading
/// each file when an import leads to it.
Future<List<SourceGraph>> _buildGraphs(List<LocalPackage> packages) async {
  final directives = <String, List<String?>>{};
  final lengths = <String, int>{};
  await readDirectives(directives, lengths: lengths, {
    for (final package in packages) ...package.sources,
  });
  return [
    for (final resolution in {
      for (final package in packages) package.resolution,
    })
      await SourceGraph.build(
        {
          for (final package in packages)
            if (package.resolution == resolution) ...package.tests,
        },
        {
          for (final package in packages)
            if (package.resolution == resolution) ...package.otherTests,
        },
        directives,
        resolution,
        lengths,
      ),
  ];
}

String? _forced(List<String> paths, List<Glob> fullOn) {
  for (final path in paths) {
    for (final glob in fullOn) {
      if (glob.matches(path)) return "$path matches --full-on '$glob'.";
    }
  }
  return null;
}

String? _workspaceProblem(List<LocalPackage> packages) {
  for (final outer in packages) {
    final directory = p.join(outer.root, outer.directory.name);
    if (FileSystemEntity.isLinkSync(directory)) {
      return 'Linked test directory: $directory.';
    }
    for (final nested in outer.nested) {
      if (nested.tests.isNotEmpty && nested.resolution != outer.resolution) {
        return '${nested.name} resolves its dependencies separately inside ${outer.directory.name}/.';
      }
    }
  }
  return null;
}

/// The general rule: a file that is not a source in `lib/` or `test/`, or that
/// no test imports, can affect any test.
String? _untraceable(
  Map<String, String> changed,
  List<LocalPackage> packages,
  List<SourceGraph> graphs,
) {
  final byRoot = PackagesByRoot(packages);
  final resolutions = {for (final package in packages) package.resolution};
  for (final MapEntry(key: path, value: file) in changed.entries) {
    final around = byRoot.around(file);
    final uri = p.toUri(file);
    final isSource =
        (around.any(
              (package) => package.hasTestFile(file) || package.isOther(file),
            ) ||
            resolutions.any((resolution) => resolution.isLibrary(uri))) &&
        !around.any((package) => package.nestsPackageOf(file));
    if (!isSource || p.basename(file) == 'flutter_test_config.dart') {
      return 'Global input or path outside supported package sources: $path.';
    }
    if (!graphs.any((graph) => graph.contains(file))) {
      return 'No test imports $path.';
    }
  }
  return null;
}

String _slash(String path) => p.split(path).join('/');

bool _runsInFullPlan(String root, TestDirectory directory, int packageCount) =>
    packageCount == 1 || Directory(p.join(root, directory.name)).existsSync();

/// Runs [command] once in each package with something to run, in up to [jobs]
/// packages at a time, and returns the first exit code that is not 0, in plan
/// order. A full plan adds no files to the command.
Future<int> runTests(
  String repository,
  Plan plan,
  List<String> command,
  TestDirectory testDirectory, {
  required int jobs,
}) async {
  final full = plan['mode'] == 'full';
  final packages = plan['packages'] as List<Plan>;
  final runs = <(String, List<String>)>[];
  for (final package in packages) {
    final tests = package['tests'] as List<String>;
    final directory = p.join(repository, package['root'] as String);
    if (full
        ? !_runsInFullPlan(directory, testDirectory, packages.length)
        : tests.isEmpty) {
      continue;
    }
    runs.add((
      directory,
      [...command.skip(1), ...full ? testDirectory.fullRunArguments : tests],
    ));
  }
  final launch = jobs == 1 || runs.length == 1 ? _runLive : _runGrouped;
  final statuses = List.filled(runs.length, 0);
  final pending = runs.indexed.iterator;
  Future<void> work() async {
    while (pending.moveNext()) {
      final (index, (directory, arguments)) = pending.current;
      try {
        statuses[index] = await launch(command.first, arguments, directory);
      } on ProcessException catch (error) {
        stderr.writeln('affected_tests: $error');
        statuses[index] = 65;
      }
    }
  }

  await [for (final _ in runs.take(jobs)) work()].wait;
  return statuses.firstWhere((status) => status != 0, orElse: () => 0);
}

Future<int> _runLive(
  String executable,
  List<String> arguments,
  String directory,
) async {
  final process = await Process.start(
    executable,
    arguments,
    workingDirectory: directory,
    mode: ProcessStartMode.inheritStdio,
  );
  return process.exitCode;
}

/// Prints the output when the command ends, so that packages that run together
/// do not mix their lines.
Future<int> _runGrouped(
  String executable,
  List<String> arguments,
  String directory,
) async {
  final result = await Process.run(
    executable,
    arguments,
    workingDirectory: directory,
    stdoutEncoding: null,
    stderrEncoding: null,
  );
  stdout.add(result.stdout as List<int>);
  stderr.add(result.stderr as List<int>);
  return result.exitCode;
}
