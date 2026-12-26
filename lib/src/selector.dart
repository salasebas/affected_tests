import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'git_changes.dart';
import 'ignored_files.dart';
import 'package_scope.dart' show slash;
import 'source_graph.dart';
import 'test_directory.dart';

Future<Map<String, Object>> selectPlan(
  String root,
  String base,
  List<Glob> fullOn,
  List<Glob> ignorePatterns,
  TestDirectory testDirectory, {
  required bool explain,
}) async {
  final directory = await Directory(root).resolveSymbolicLinks();
  return GitChanges.readDuring(
    directory,
    base,
    (repository, changes) => _selectPlan(
      directory,
      repository,
      changes,
      fullOn,
      ignorePatterns,
      testDirectory,
      explain: explain,
    ),
  );
}

Future<Map<String, Object>> _selectPlan(
  String directory,
  String repository,
  Future<GitChanges> pendingChanges,
  List<Glob> fullOn,
  List<Glob> ignorePatterns,
  TestDirectory testDirectory, {
  required bool explain,
}) async {
  if (!testDirectory.isStandard && !await testDirectory.existsIn(directory)) {
    throw FormatException(
      'Missing test directory: ${p.join(directory, testDirectory.name)}.',
    );
  }
  testDirectory = await testDirectory.forPackages([directory]);
  final graph = await SourceGraph.build(directory, repository, testDirectory);
  final changes = await pendingChanges;
  final ignored = await ignoredFiles(
    patterns: ignorePatterns,
    changes: changes,
    packageRoots: {
      directory,
      ...graph.dependencyRoots.where(
        (root) => p.isWithin(changes.repository, root),
      ),
    },
    sources: [
      ...graph.dependents.keys.map((path) => p.join(directory, path)),
      ...graph.missingAlternatives,
      ...graph.dependencyManifests,
    ],
  );
  final changed = changes.paths;
  final allTests = graph.tests.toList()..sort();
  Map<String, Object> plan(String mode, String reason, List<String> tests) => {
    'mode': mode,
    'reason': reason,
    'base': changes.base,
    'head': changes.head,
    'changed_files': changed,
    'ignored_files': ignored.toList()..sort(),
    'tests': tests,
    'total_tests': allTests.length,
  };
  final fullReason = changes.fullReason(fullOn, ignored);
  if (fullReason != null) return plan('full', fullReason, allTests);
  if (graph.problems.isNotEmpty) {
    return plan('full', graph.problems.first, allTests);
  }
  final sources = <String>[];
  late final reachingTests = graph.sourcesReaching(
    graph.tests.union(graph.otherTests),
  );
  for (final path in changed.where((path) => !ignored.contains(path))) {
    final absolute = p.joinAll([changes.repository, ...p.posix.split(path)]);
    final local = p
        .relative(absolute, from: directory)
        .split(p.separator)
        .join('/');
    if (!p.isWithin(directory, absolute) ||
        !testDirectory.isSource(local) ||
        p.posix.basename(local) == 'flutter_test_config.dart' ||
        local
            .split('/')
            .any(
              (part) => const ['fixtures', 'goldens', 'assets'].contains(part),
            ) ||
        !local.endsWith('.dart')) {
      return plan(
        'full',
        'Global input or path outside supported Dart sources: $path.',
        allTests,
      );
    }
    if (!graph.dependents.containsKey(local)) {
      return plan('full', 'Unmapped source change: $path.', allTests);
    }
    if (!reachingTests.contains(local)) {
      return plan(
        'full',
        'Unmapped source change has no dependent tests: $path.',
        allTests,
      );
    }
    sources.add(local);
  }
  final affected = graph.affected(sources);
  final selected = affected.toList()..sort();
  return {
    ...plan(
      'selected',
      selectedReason(changed, ignored, affected, testDirectory),
      selected,
    ),
    if (explain)
      'explanations': graph.shortestChains(
        sources,
        selected,
        (source) => slash(
          p.relative(p.join(directory, source), from: changes.repository),
        ),
      ),
  };
}
