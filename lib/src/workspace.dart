import 'dart:io';
import 'dart:convert';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'git_changes.dart';
import 'ignored_files.dart';
import 'package_scope.dart';
import 'source_graph.dart';

Future<Map<String, Object>> selectWorkspace(
  String root,
  String base,
  List<String> packageRoots,
  List<Glob> fullOn,
  List<Glob> ignorePatterns, {
  required bool explain,
}) async {
  root = await Directory(root).resolveSymbolicLinks();
  final changes = await GitChanges.read(root, base);
  final scope = await PackageScope.read(root, changes.repository, packageRoots);
  final packages = scope.packages.values.toList()
    ..sort(
      (a, b) => slash(
        p.relative(a.root, from: changes.repository),
      ).compareTo(slash(p.relative(b.root, from: changes.repository))),
    );
  final graphs = <String, SourceGraph>{};
  final consumerGraphs = <String, SourceGraph>{};
  final packageTests = <String, Set<String>>{};
  final allTests = <String>{};
  SourceGraph? inventory;
  for (final package in packages) {
    if (inventory != null &&
        !inventory.testRoots.values.any(
          (root) => p.equals(root, package.root),
        )) {
      packageTests[package.name] = {};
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
          changes.repository,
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
    allTests.addAll(packageTests[package.name]!);
  }
  Set<String> affected(Iterable<String> sources) => {
    for (final package in packages)
      if (packageTests[package.name]!.isNotEmpty)
        ...consumerGraphs[package.name]!
            .affected(sources)
            .intersection(packageTests[package.name]!),
  };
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
      (graph) => [...graph.dependents.keys, ...graph.missingAlternatives],
    ),
    resolutionRoots: scope.resolutionRoots,
  );
  final changed = changes.paths;
  final sources = <String>[];
  var reason =
      changes.fullReason(fullOn, ignored) ??
      (scope.problems.isNotEmpty ? scope.problems.first : null) ??
      (packages
          .where((package) => consumerGraphs.containsKey(package.name))
          .expand(
            (package) => consumerGraphs[package.name]!.problemsForTests(
              packageTests[package.name]!,
            ),
          )
          .firstOrNull);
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
        !(local.startsWith('lib/') || local.startsWith('test/')) ||
        !local.endsWith('.dart') ||
        p.posix.basename(local) == 'flutter_test_config.dart' ||
        local
            .split('/')
            .any(
              (part) => const ['assets', 'goldens', 'fixtures'].contains(part),
            )) {
      reason ??=
          'Global input or path outside supported package sources: $path.';
    } else if (affected([absolute]).isEmpty) {
      reason ??= 'Unmapped source change: $path.';
    }
    sources.add(absolute);
  }
  final selected = reason == null ? affected(sources) : allTests;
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
    'reason': reason ?? selectedReason(changed, ignored),
    'base': changes.base,
    'head': changes.head,
    'changed_files': changed,
    'ignored_files': ignored.toList()..sort(),
    'total_tests': allTests.length,
    'packages': [for (final package in packages) packagePlan(package)],
  };
}

Future<int> runWorkspace(Map<String, Object> plan, List<String> command) async {
  var status = 0;
  for (final package
      in (plan['packages']! as List).cast<Map<String, Object>>()) {
    final tests = package['tests']! as List<String>;
    if (plan['mode'] == 'selected' && tests.isEmpty) continue;
    try {
      final process = await Process.start(
        command.first,
        [...command.skip(1), if (plan['mode'] == 'selected') ...tests],
        workingDirectory: package['working_directory']! as String,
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
