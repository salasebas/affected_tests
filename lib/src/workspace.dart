import 'dart:io';
import 'dart:convert';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'git_changes.dart';
import 'ignored_files.dart';
import 'package_scope.dart';
import 'source_graph.dart';
import 'test_directory.dart';

Future<Map<String, Object>> selectWorkspace(
  String root,
  String base,
  List<String> packageRoots,
  List<Glob> fullOn,
  List<Glob> ignorePatterns,
  TestDirectory testDirectory, {
  required bool explain,
}) async {
  root = await Directory(root).resolveSymbolicLinks();
  return GitChanges.readDuring(
    root,
    base,
    (repository, changes) => _selectWorkspace(
      root,
      repository,
      changes,
      packageRoots,
      fullOn,
      ignorePatterns,
      testDirectory,
      explain: explain,
    ),
  );
}

Future<Map<String, Object>> _selectWorkspace(
  String root,
  String repository,
  Future<GitChanges> pendingChanges,
  List<String> packageRoots,
  List<Glob> fullOn,
  List<Glob> ignorePatterns,
  TestDirectory testDirectory, {
  required bool explain,
}) async {
  final scope = await PackageScope.read(root, repository, packageRoots);
  final packages = scope.packages.values.toList()
    ..sort(
      (a, b) => slash(
        p.relative(a.root, from: repository),
      ).compareTo(slash(p.relative(b.root, from: repository))),
    );
  if (!testDirectory.isStandard) {
    final roots = [
      for (final package in packages)
        if (await testDirectory.existsIn(package.root)) package.root,
    ];
    if (roots.isEmpty) {
      throw FormatException(
        'No package in the scope has the test directory ${testDirectory.name}/.',
      );
    }
  }
  final scopedRoots = [for (final package in packages) package.root];
  testDirectory = await testDirectory.forPackages(scopedRoots);
  final graphs = <String, SourceGraph>{};
  final consumerGraphs = <String, SourceGraph>{};
  final packageTests = <String, Set<String>>{};
  final packageOtherTests = <String, Set<String>>{};
  final allTests = <String>{};
  SourceGraph? inventory;
  for (final package in packages) {
    if (inventory != null &&
        !inventory.testRoots.values.any(
          (root) => p.equals(root, package.root),
        )) {
      packageTests[package.name] = {};
      packageOtherTests[package.name] = {};
      continue;
    }
    final entries = package.config.packages.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final identity = jsonEncode([
      for (final entry in entries)
        [
          entry.name,
          entry.root.toString(),
          entry.packageUriRoot.toString(),
          entry.languageVersion.toString(),
        ],
    ]);
    final graph =
        graphs[identity] ??
        await SourceGraph.build(
          package.root,
          repository,
          testDirectory,
          localRoots: {
            for (final entry in packages)
              entry.name: (
                path: entry.root,
                languageVersion: entry.config[entry.name]!.languageVersion,
              ),
          },
          resolution: package.config,
        );
    inventory ??= graph;
    graphs[identity] = graph;
    consumerGraphs[package.name] = graph;
    packageTests[package.name] = {
      for (final test in graph.tests)
        if (p.equals(graph.testRoots[test]!, package.root)) test,
    };
    packageOtherTests[package.name] = {
      for (final test in graph.otherTests)
        if (p.equals(graph.testRoots[test]!, package.root)) test,
    };
    allTests.addAll(packageTests[package.name]!);
  }
  final graphTests = <SourceGraph, Set<String>>{};
  final graphOtherTests = <SourceGraph, Set<String>>{};
  for (final MapEntry(key: name, value: graph) in consumerGraphs.entries) {
    graphTests.putIfAbsent(graph, () => {}).addAll(packageTests[name]!);
    graphOtherTests
        .putIfAbsent(graph, () => {})
        .addAll(packageOtherTests[name]!);
  }
  final changes = await pendingChanges;
  final ignored = await ignoredFiles(
    patterns: ignorePatterns,
    changes: changes,
    packageRoots: {
      for (final package in packages) package.root,
      for (final graph in graphs.values)
        ...graph.dependencyRoots.where(
          (root) =>
              p.equals(changes.repository, root) ||
              p.isWithin(changes.repository, root),
        ),
    },
    sources: graphs.values.expand(
      (graph) => [
        ...graph.dependents.keys,
        ...graph.missingAlternatives,
        ...graph.dependencyManifests,
      ],
    ),
    resolutionRoots: scope.resolutionRoots,
  );
  String? separateResolution() {
    for (final outer in packages) {
      final directory = p.join(outer.root, testDirectory.name);
      for (final nested in packages) {
        if (packageTests[nested.name]!.isNotEmpty &&
            !identical(outer.config, nested.config) &&
            (p.equals(directory, nested.root) ||
                p.isWithin(directory, nested.root))) {
          return '${nested.name} has tests inside ${testDirectory.name}/ of ${outer.name} but resolves its dependencies separately.';
        }
      }
    }
    return null;
  }

  final changed = changes.paths;
  final sources = <String>[];
  var reason =
      changes.fullReason(fullOn, ignored) ??
      (scope.problems.isNotEmpty ? scope.problems.first : null) ??
      separateResolution() ??
      (packages
          .where((package) => consumerGraphs.containsKey(package.name))
          .expand(
            (package) => consumerGraphs[package.name]!.problemsForTests(
              packageTests[package.name]!,
            ),
          )
          .firstOrNull);
  late final reachingTests = {
    for (final MapEntry(key: graph, value: tests) in graphTests.entries)
      ...graph.sourcesReaching(tests.union(graphOtherTests[graph]!)),
  };
  for (final path in changed.where((path) => !ignored.contains(path))) {
    final absolute = p.normalize(
      p.joinAll([changes.repository, ...p.posix.split(path)]),
    );
    LocalPackage? owner;
    for (final package in packages) {
      if (p.isWithin(package.root, absolute) &&
          (owner == null || package.root.length > owner.root.length)) {
        owner = package;
      }
    }
    final local = owner == null
        ? ''
        : slash(p.relative(absolute, from: owner.root));
    if (owner == null ||
        !testDirectory.isSource(local) ||
        !local.endsWith('.dart') ||
        p.posix.basename(local) == 'flutter_test_config.dart' ||
        [
          owner.root,
          for (final package in packages)
            if (p.isWithin(p.join(package.root, testDirectory.name), absolute))
              package.root,
        ].any(
          (root) => p
              .split(p.relative(absolute, from: root))
              .any(const ['assets', 'goldens', 'fixtures'].contains),
        )) {
      reason ??=
          'Global input or path outside supported package sources: $path.';
    } else if (!reachingTests.contains(absolute)) {
      reason ??= 'Unmapped source change: $path.';
    }
    sources.add(absolute);
  }
  final selected = reason == null
      ? {
          for (final MapEntry(key: graph, value: tests) in graphTests.entries)
            ...graph.affected(sources).intersection(tests),
        }
      : allTests;
  Map<String, Object> packagePlan(LocalPackage package) {
    final tests = selected.intersection(packageTests[package.name]!);
    String local(String test) => slash(p.relative(test, from: package.root));
    return {
      'name': package.name,
      'root': slash(p.relative(package.root, from: changes.repository)),
      'working_directory': package.root,
      'tests': tests.map(local).toList()..sort(),
      if (explain && reason == null)
        'explanations': {
          if (tests.isNotEmpty)
            for (final MapEntry(key: test, value: chain)
                in consumerGraphs[package.name]!
                    .shortestChains(
                      sources,
                      tests.toList()..sort(),
                      (path) =>
                          slash(p.relative(path, from: changes.repository)),
                    )
                    .entries)
              local(test): chain,
        },
      'total_tests': packageTests[package.name]!.length,
    };
  }

  return {
    'mode': reason == null ? 'selected' : 'full',
    'reason':
        reason ?? selectedReason(changed, ignored, selected, testDirectory),
    'base': changes.base,
    'head': changes.head,
    'changed_files': changed,
    'ignored_files': ignored.toList()..sort(),
    'total_tests': allTests.length,
    'packages': [for (final package in packages) packagePlan(package)],
  };
}

Future<int> runWorkspace(
  Map<String, Object> plan,
  List<String> command,
  TestDirectory testDirectory,
) async {
  final full = plan['mode'] == 'full';
  var status = 0;
  for (final package
      in (plan['packages']! as List).cast<Map<String, Object>>()) {
    final tests = package['tests']! as List<String>;
    final directory = package['working_directory']! as String;
    if (full
        ? !testDirectory.isStandard && !await testDirectory.existsIn(directory)
        : tests.isEmpty) {
      continue;
    }
    try {
      final process = await Process.start(
        command.first,
        [...command.skip(1), ...full ? testDirectory.fullRunArguments : tests],
        workingDirectory: directory,
        mode: ProcessStartMode.inheritStdio,
      );
      final result = await process.exitCode;
      if (status == 0) status = result;
    } on ProcessException catch (error) {
      stderr.writeln('affected_tests: $error');
      if (status == 0) status = 65;
    }
  }
  return status;
}
