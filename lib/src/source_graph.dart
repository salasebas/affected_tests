import 'dart:collection';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'directives.dart';
import 'packages.dart';

const _testConfig = 'flutter_test_config.dart';

/// The files that a set of tests loads, by absolute path.
class SourceGraph {
  SourceGraph([this._lengths = const {}]);

  final Map<String, int> _lengths;
  final _tests = <String>{};
  final _dependents = <String, Set<String>>{};

  Iterable<String> get files => _dependents.keys;

  /// An import that the graph cannot follow, if there is one.
  String? problem;

  /// Builds the graph of [tests]. Adds to [directives] those of each file that it
  /// lacks when an import leads to it.
  static Future<SourceGraph> build(
    Set<String> tests,
    Set<String> otherTests,
    Map<String, List<String?>> directives,
    Resolution resolution,
    Map<String, int> lengths,
  ) async {
    final graph = SourceGraph(lengths);
    var pending = <String>[];
    void edge(String from, String to) {
      final dependents = graph._dependents[to];
      if (dependents == null) pending.add(to);
      (dependents ?? (graph._dependents[to] = {})).add(from);
    }

    final configs = <String, String?>{};
    String? configFor(String folder) => configs.putIfAbsent(folder, () {
      final config = p.join(folder, _testConfig);
      if (File(config).existsSync()) return config;
      final parent = p.dirname(folder);
      if (folder == parent ||
          File(p.join(folder, 'pubspec.yaml')).existsSync()) {
        return null;
      }
      return configFor(parent);
    });

    graph._tests.addAll(tests);
    for (final roots in [tests, otherTests]) {
      for (final test in roots) {
        edge(test, test);
        if (configFor(p.dirname(test)) case final config?) edge(test, config);
      }
      while (pending.isNotEmpty) {
        final paths = pending;
        pending = [];
        await readDirectives(directives, paths, lengths: lengths);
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

  /// Connects each loaded spelling of a changed file to its Git path. Resolve
  /// relative imports first, since they depend on the spelling Dart loads.
  static bool linkAliases(List<SourceGraph> graphs, Iterable<String> changed) {
    if (changed.isEmpty) return false;
    final loaded = {
      for (final graph in graphs)
        for (final path in graph.files)
          path: graph._lengths[path] ?? File(path).lengthSync(),
    };
    final bySize = <int, List<String>>{};
    for (final file in changed) {
      final size = loaded.remove(file) ?? FileStat.statSync(file).size;
      (bySize[size] ??= []).add(file);
    }
    final targets = <String, String>{};
    var linked = false;
    for (final MapEntry(key: path, value: size) in loaded.entries) {
      final candidates = bySize[size];
      if (candidates == null) continue;
      final source = File(path).resolveSymbolicLinksSync();
      for (final file in candidates) {
        final target = targets.putIfAbsent(
          file,
          () => File(file).resolveSymbolicLinksSync(),
        );
        if (!FileSystemEntity.identicalSync(source, target)) continue;
        for (final graph in graphs) {
          if (graph.contains(path)) (graph._dependents[file] ??= {}).add(path);
        }
        linked = true;
        break;
      }
    }
    return linked;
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
  Set<String> affected(Iterable<String> changed) =>
      _dependentsOf(changed).intersection(_tests);

  Iterable<String> importersOf(String file) => _dependentsOf(
    _dependents[file] ?? const {},
  ).where((path) => _dependents[path]!.any((from) => from != path));

  Set<String> _dependentsOf(Iterable<String> changed) {
    final visited = <String>{};
    final pending = changed.toList();
    while (pending.isNotEmpty) {
      final source = pending.removeLast();
      if (visited.add(source)) pending.addAll(_dependents[source] ?? const {});
    }
    return visited;
  }
}
