import 'dart:collection';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'directives.dart';
import 'packages.dart';

const _testConfig = 'flutter_test_config.dart';

/// The files that a set of tests loads, by absolute path.
class SourceGraph {
  final _tests = <String>{};
  final _dependents = <String, Set<String>>{};

  /// An import that the graph cannot follow, if there is one.
  String? problem;

  /// Builds the graph of [tests]. Reads [sources] first and together, because
  /// that is faster than reading each file when an import leads to it.
  static Future<SourceGraph> build(
    Set<String> tests,
    Set<String> otherTests,
    Set<String> sources,
    Resolution resolution,
  ) async {
    final directives = <String, List<String?>>{};
    Future<void> read(List<String> paths) async => directives.addAll(
      Map.fromIterables(paths, await readDirectives(paths)),
    );
    await read(sources.toList());
    final graph = SourceGraph();
    var pending = <String>[];
    void edge(String from, String to) {
      final dependents = graph._dependents[to];
      if (dependents == null) pending.add(to);
      (dependents ?? (graph._dependents[to] = {})).add(from);
    }

    graph._tests.addAll(tests);
    for (final roots in [tests, otherTests]) {
      for (final test in roots) {
        edge(test, test);
        if (_testConfigFor(test) case final config?) edge(test, config);
      }
      while (pending.isNotEmpty) {
        final paths = pending;
        pending = [];
        await read([
          for (final path in paths)
            if (!directives.containsKey(path)) path,
        ]);
        for (final path in paths) {
          final base = resolution.uriOf(path);
          for (final uri in directives[path]!) {
            final target = uri == null ? null : resolution.locate(base, uri);
            if (target == null) {
              if (roots == tests && resolution.isLocal(path)) {
                graph.problem ??= 'Unresolved import in $path: $uri.';
              }
            } else if (target.scheme == 'file') {
              edge(path, p.fromUri(target));
            }
          }
        }
      }
    }
    return graph;
  }

  /// Breadth-first search gives the shortest chain. Break ties by display path.
  Map<String, List<String>> shortestChains(
    Iterable<String> changed,
    String Function(String) displayPath,
  ) {
    final displayed = <String, String>{};
    String display(String path) => displayed[path] ??= displayPath(path);
    final distances = {for (final source in changed) source: 0};
    final pending = Queue.of(distances.keys);
    final towardsChange = <String, String>{};
    while (pending.isNotEmpty) {
      final source = pending.removeFirst();
      final distance = distances[source]! + 1;
      for (final next in _dependents[source] ?? const <String>{}) {
        if (!distances.containsKey(next)) {
          distances[next] = distance;
          towardsChange[next] = source;
          pending.add(next);
        } else if (distances[next] == distance &&
            display(source).compareTo(display(towardsChange[next]!)) < 0) {
          towardsChange[next] = source;
        }
      }
    }
    return {
      for (final test in _tests)
        if (distances.containsKey(test))
          test: [
            for (String? path = test; path != null; path = towardsChange[path])
              display(path),
          ],
    };
  }

  /// Whether a test loads [path].
  bool contains(String path) => _dependents.containsKey(path);

  /// The tests that load any of [changed].
  Set<String> affected(Iterable<String> changed) {
    final visited = <String>{};
    final pending = changed.toList();
    while (pending.isNotEmpty) {
      final source = pending.removeLast();
      if (visited.add(source)) pending.addAll(_dependents[source] ?? const {});
    }
    return visited.intersection(_tests);
  }
}

/// The configuration that `flutter test` loads implicitly for [test].
String? _testConfigFor(String test) {
  for (var folder = p.dirname(test); ; folder = p.dirname(folder)) {
    final config = p.join(folder, _testConfig);
    if (File(config).existsSync()) return config;
    if (folder == p.dirname(folder) ||
        File(p.join(folder, 'pubspec.yaml')).existsSync()) {
      return null;
    }
  }
}
