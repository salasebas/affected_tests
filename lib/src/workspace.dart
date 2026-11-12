import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_changes.dart';
import 'package_scope.dart';
import 'source_graph.dart';

Future<Map<String, Object>> selectWorkspace(
  String root,
  String base,
  List<String> packageRoots,
) async {
  root = await Directory(root).resolveSymbolicLinks();
  final changes = await GitChanges.read(root, base);
  final scope = await PackageScope.read(root, changes.repository, packageRoots);
  final graph = SourceGraph();
  final packageTests = <String, Set<String>>{};
  final packages = scope.packages.values.toList()
    ..sort(
      (a, b) => slash(
        p.relative(a.root, from: changes.repository),
      ).compareTo(slash(p.relative(b.root, from: changes.repository))),
    );
  for (final package in packages) {
    final local = await SourceGraph.build(
      package.root,
      changes.repository,
      localRoots: {for (final entry in packages) entry.name: entry.root},
    );
    String absolute(String path) => p.isAbsolute(path)
        ? path
        : p.joinAll([package.root, ...p.posix.split(path)]);
    for (final entry in local.dependents.entries) {
      final target = absolute(entry.key);
      graph.dependents.putIfAbsent(target, () => {});
      for (final dependent in entry.value) {
        graph.edge(absolute(dependent), target);
      }
    }
    graph.parts.addAll(local.parts.map(absolute));
    for (final entry in local.partOwners.entries) {
      graph.partOwners
          .putIfAbsent(absolute(entry.key), () => {})
          .addAll(entry.value.map(absolute));
    }
    packageTests[package.name] = local.tests.map(absolute).toSet();
    graph.tests.addAll(packageTests[package.name]!);
    graph.problems.addAll(local.problems);
  }
  graph.validateParts();
  final changed = changes.paths.toList()..sort();
  final sources = <String>[];
  var reason =
      changes.fullReason ??
      (scope.problems.isNotEmpty ? scope.problems.first : null) ??
      (graph.problems.isNotEmpty ? graph.problems.first : null);
  for (final path in changed) {
    final absolute = p.joinAll([changes.repository, ...p.posix.split(path)]);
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
    } else if (!graph.dependents.containsKey(absolute) ||
        graph.affected([absolute]).isEmpty) {
      reason ??= 'Unmapped source change: $path.';
    }
    sources.add(absolute);
  }
  final selected = reason == null ? graph.affected(sources) : graph.tests;
  return {
    'mode': reason == null ? 'selected' : 'full',
    'reason':
        reason ??
        (changed.isEmpty
            ? 'No changed files; no tests to run.'
            : 'Tests transitively depend on the changed Dart sources.'),
    'base': changes.base,
    'head': changes.head,
    'changed_files': changed,
    'total_tests': graph.tests.length,
    'packages': [
      for (final package in packages)
        {
          'name': package.name,
          'root': slash(p.relative(package.root, from: changes.repository)),
          'working_directory': package.root,
          'tests':
              selected
                  .intersection(packageTests[package.name]!)
                  .map((test) => slash(p.relative(test, from: package.root)))
                  .toList()
                ..sort(),
          'total_tests': packageTests[package.name]!.length,
        },
    ],
  };
}

Future<int> runWorkspace(Map<String, Object> plan, List<String> command) async {
  var status = 0;
  for (final package
      in (plan['packages']! as List).cast<Map<String, Object>>()) {
    final tests = package['tests']! as List<String>;
    if (tests.isEmpty) continue;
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
      stderr.writeln('dart_affected: $error');
      if (status == 0) status = 65;
    }
  }
  return status;
}
