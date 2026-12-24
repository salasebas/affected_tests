import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'git_changes.dart';
import 'ignored_files.dart';
import 'package_scope.dart' show slash;
import 'source_graph.dart';

Future<Map<String, Object>> selectPlan(
  String root,
  String base,
  List<Glob> fullOn,
  List<Glob> ignorePatterns, {
  required bool explain,
}) async {
  final directory = await Directory(root).resolveSymbolicLinks();
  final changes = await GitChanges.read(directory, base);
  final graph = await SourceGraph.build(directory, changes.repository);
  final ignored = await ignoredFiles(
    patterns: ignorePatterns,
    changes: changes,
    packageRoots: {
      directory,
      ...graph.dependencyRoots.where(
        (root) =>
            p.equals(changes.repository, root) ||
            p.isWithin(changes.repository, root),
      ),
    },
    sources: [
      ...graph.dependents.keys.map((path) => p.join(directory, path)),
      ...graph.missingAlternatives,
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
  for (final path in changed.where((path) => !ignored.contains(path))) {
    final absolute = p.joinAll([changes.repository, ...p.posix.split(path)]);
    final local = p
        .relative(absolute, from: directory)
        .split(p.separator)
        .join('/');
    if (!p.isWithin(directory, absolute) ||
        !(local.startsWith('lib/') || local.startsWith('test/')) ||
        p.posix.basename(local) == 'flutter_test_config.dart' ||
        local
            .split('/')
            .any(
              (part) => const ['fixtures', 'goldens', 'assets'].contains(part),
            ) ||
        !local.endsWith('.dart')) {
      return plan(
        'full',
        'Global input or path outside supported lib/ and test/ Dart sources: $path.',
        allTests,
      );
    }
    if (!graph.dependents.containsKey(local)) {
      return plan('full', 'Unmapped source change: $path.', allTests);
    }
    if (graph.affected([local]).isEmpty) {
      return plan(
        'full',
        'Unmapped source change has no dependent tests: $path.',
        allTests,
      );
    }
    sources.add(local);
  }
  final selected = graph.affected(sources).toList()..sort();
  return {
    ...plan('selected', selectedReason(changed, ignored), selected),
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
