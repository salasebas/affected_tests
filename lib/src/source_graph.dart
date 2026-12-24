import 'dart:collection';
import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

class SourceGraph {
  final dependents = <String, Set<String>>{};
  final dependencies = <String, Set<String>>{};
  final sourceProblems = <String, List<String>>{};
  final tests = <String>{};
  final testRoots = <String, String>{};
  final dependencyRoots = <String>{};
  final problems = <String>[];
  final parts = <String>{};
  final partOwners = <String, Set<String>>{};

  void edge(String from, String to) {
    dependents.putIfAbsent(to, () => {}).add(from);
    dependencies.putIfAbsent(from, () => {}).add(to);
  }

  Map<String, int> _distancesFrom(Iterable<String> changed) {
    final distances = {for (final source in changed) source: 0};
    final pending = Queue.of(distances.keys);
    while (pending.isNotEmpty) {
      final source = pending.removeFirst();
      for (final next in dependents[source] ?? <String>{}) {
        if (distances.containsKey(next)) continue;
        distances[next] = distances[source]! + 1;
        pending.add(next);
      }
    }
    return distances;
  }

  Set<String> affected(Iterable<String> changed) =>
      _distancesFrom(changed).keys.toSet().intersection(tests);

  /// Maps each of [affectedTests] to its shortest dependency chain, from the
  /// test to a [changed] source, as [display] paths. Between equal lengths, the
  /// first path wins at the first entry that differs.
  Map<String, List<String>> shortestChains(
    Iterable<String> changed,
    Iterable<String> affectedTests,
    String Function(String) display,
  ) {
    final distances = _distancesFrom(changed);
    List<String> chain(String test) {
      final sources = [test];
      for (var distance = distances[test]! - 1; distance >= 0; distance--) {
        sources.add(
          dependencies[sources.last]!
              .where((source) => distances[source] == distance)
              .reduce((a, b) => display(a).compareTo(display(b)) < 0 ? a : b),
        );
      }
      return sources.map(display).toList();
    }

    return {for (final test in affectedTests) test: chain(test)};
  }

  Iterable<String> problemsForTests(Iterable<String> tests) sync* {
    yield* problems;
    final visited = <String>{};
    final pending = tests.toList();
    while (pending.isNotEmpty) {
      final source = pending.removeLast();
      if (!visited.add(source)) continue;
      yield* sourceProblems[source] ?? <String>[];
      pending.addAll(dependencies[source] ?? <String>{});
    }
  }

  void validateParts() {
    for (final part in parts) {
      if (partOwners[part]?.length != 1) {
        sourceProblems
            .putIfAbsent(part, () => [])
            .add('Unresolved or ambiguous part owner: $part.');
      }
    }
  }

  static Future<SourceGraph> build(
    String root,
    String repository, {
    Map<String, ({String path, LanguageVersion? languageVersion})>? localRoots,
    PackageConfig? resolution,
  }) async {
    final graph = SourceGraph();
    final manifest = loadYaml(
      await File(p.join(root, 'pubspec.yaml')).readAsString(),
    );
    if (manifest is! YamlMap || manifest['name'] is! String) {
      throw const FormatException('pubspec.yaml must contain a package name.');
    }
    final name = manifest['name'] as String;
    final config = resolution ?? await findPackageConfig(Directory(root));
    if (config == null) {
      throw const FormatException(
        'Missing package configuration. Run pub get.',
      );
    }
    final sourceConfig = PackageConfig(
      config.packages.map((package) {
        if (package.root.scheme != 'file') return package;
        final directory = Directory.fromUri(package.root);
        if (!directory.existsSync()) return package;
        return Package(
          package.name,
          Directory(directory.resolveSymbolicLinksSync()).uri,
          packageUriRoot: Uri.parse(
            package.packageUriRoot.toString().substring(
              package.root.toString().length,
            ),
          ),
          languageVersion: package.languageVersion,
        );
      }),
    );
    final own = config[name];
    if (own == null ||
        own.root.scheme != 'file' ||
        !p.equals(
          await Directory.fromUri(own.root).resolveSymbolicLinks(),
          root,
        )) {
      throw const FormatException(
        'Package configuration does not match --root. Run pub get.',
      );
    }
    if (localRoots == null) {
      for (final section in [
        'dependencies',
        'dev_dependencies',
        'dependency_overrides',
      ]) {
        final dependencies = manifest[section];
        if (dependencies is YamlMap &&
            dependencies.values.any(
              (value) => value is YamlMap && value.containsKey('path'),
            )) {
          graph.problems.add('Unsupported local dependency in $section.');
        }
      }
      if (manifest.containsKey('workspace') ||
          manifest['resolution'] == 'workspace') {
        graph.problems.add(
          'Unsupported local dependencies in a Dart workspace.',
        );
      }
      final lock = File(p.join(root, 'pubspec.lock'));
      if (await lock.exists()) {
        final content = loadYaml(await lock.readAsString());
        if (content is! YamlMap || content['packages'] is! YamlMap) {
          throw const FormatException('Invalid pubspec.lock. Run pub get.');
        }
        if ((content['packages'] as YamlMap).values.any(
          (value) => value is YamlMap && value['source'] == 'path',
        )) {
          graph.problems.add('Unsupported local dependency in pubspec.lock.');
        }
      }
      for (final package in config.packages) {
        if (package.name != name &&
            package.root.scheme == 'file' &&
            (p.isWithin(repository, package.root.toFilePath()) ||
                p.equals(repository, package.root.toFilePath()))) {
          graph.problems.add('Unsupported local dependency: ${package.name}.');
        }
      }
    }
    final files = <String, File>{};
    final roots =
        localRoots?.values.map((entry) => entry.path).toList() ?? [root];
    String key(String path) => localRoots == null
        ? p.relative(path, from: root).split(p.separator).join('/')
        : path;
    for (final sourceRoot in roots) {
      final rootConfig = File(p.join(sourceRoot, 'flutter_test_config.dart'));
      if (await rootConfig.exists()) {
        files[key(rootConfig.path)] = rootConfig;
        graph.dependents[key(rootConfig.path)] = {};
        if (await FileSystemEntity.isLink(rootConfig.path)) {
          graph.problems.add('Unsupported symbolic link: ${rootConfig.path}.');
        }
      }
      for (final directory in ['lib', 'test']) {
        final folder = Directory(p.join(sourceRoot, directory));
        if (!await folder.exists()) continue;
        await for (final entity in folder.list(
          recursive: true,
          followLinks: false,
        )) {
          if (roots.any(
            (other) =>
                p.isWithin(sourceRoot, other) &&
                (p.equals(other, entity.path) ||
                    p.isWithin(other, entity.path)),
          )) {
            continue;
          }
          final path = key(entity.path);
          if (entity is Link) {
            graph.problems.add('Unsupported symbolic link: $path.');
          } else if (entity is File && path.endsWith('.dart')) {
            files[path] = entity;
            graph.dependents[path] = {};
            if (directory == 'test' && path.endsWith('_test.dart')) {
              graph.tests.add(path);
              graph.testRoots[path] = sourceRoot;
            }
          }
        }
      }
    }
    for (final test in graph.tests) {
      var directory = p.dirname(files[test]!.path);
      while (true) {
        final candidate = key(p.join(directory, 'flutter_test_config.dart'));
        if (files.containsKey(candidate)) {
          graph.edge(test, candidate);
          break;
        }
        if (p.equals(directory, graph.testRoots[test]!) ||
            File(p.join(directory, 'pubspec.yaml')).existsSync()) {
          break;
        }
        directory = p.dirname(directory);
      }
    }
    final pending = files.keys.toList();
    final packageRoots = <String, String>{};
    String? recordPackageRoot(Uri target) {
      final package = config.packageOf(target);
      if (package == null || package.root.scheme != 'file') return null;
      final root = packageRoots[package.name] ??= Directory.fromUri(
        package.root,
      ).resolveSymbolicLinksSync();
      graph.dependencyRoots.add(root);
      return root;
    }

    String? resolve(String from, String? value) {
      if (value == null) {
        graph.sourceProblems
            .putIfAbsent(from, () => [])
            .add('Unresolved directive in $from.');
        return null;
      }
      final uri = Uri.tryParse(value);
      if (uri == null || uri.hasQuery || uri.hasFragment || uri.hasAuthority) {
        graph.sourceProblems
            .putIfAbsent(from, () => [])
            .add('Unresolved URI in $from: $value.');
        return null;
      }
      if (uri.scheme == 'dart') return null;
      Uri? target;
      if (uri.scheme == 'package') {
        try {
          target = config.resolve(uri);
        } on ArgumentError {
          graph.sourceProblems
              .putIfAbsent(from, () => [])
              .add('Unresolved package URI in $from: $value.');
          return null;
        }
        if (localRoots == null &&
            target != null &&
            uri.pathSegments.first != name) {
          if (target.scheme != 'file' || !File.fromUri(target).existsSync()) {
            graph.sourceProblems
                .putIfAbsent(from, () => [])
                .add('Unresolved import in $from: $value.');
          }
          return null;
        }
      } else if (!uri.hasScheme && !uri.path.startsWith('/')) {
        target = files[from]!.uri.resolveUri(uri);
      }
      final targetRoot = target == null ? null : recordPackageRoot(target);
      if (target == null ||
          target.scheme != 'file' ||
          !File.fromUri(target).existsSync()) {
        graph.sourceProblems
            .putIfAbsent(from, () => [])
            .add('Unresolved import in $from: $value.');
        return null;
      }
      final resolvedPath = File.fromUri(target).resolveSymbolicLinksSync();
      final path = key(resolvedPath);
      if (files.containsKey(path)) return path;
      if (localRoots != null &&
          targetRoot != null &&
          !roots.any((root) => p.equals(root, targetRoot)) &&
          resolvedPath.endsWith('.dart')) {
        files[path] = File(resolvedPath);
        graph.dependents[path] = {};
        pending.add(path);
        return path;
      }
      graph.sourceProblems
          .putIfAbsent(from, () => [])
          .add('Unresolved or unsupported import in $from: $value.');
      return null;
    }

    final parsedPaths = <String>{};
    while (pending.isNotEmpty) {
      final path = pending.removeLast();
      if (!parsedPaths.add(path)) continue;
      final sourcePackage = sourceConfig.packageOf(files[path]!.absolute.uri);
      var language = sourcePackage?.languageVersion;
      if (localRoots != null) {
        final owners =
            localRoots.values
                .where(
                  (entry) => p.isWithin(entry.path, files[path]!.absolute.path),
                )
                .toList()
              ..sort((a, b) => b.path.length.compareTo(a.path.length));
        if (owners.isNotEmpty &&
            (sourcePackage == null ||
                p.isWithin(
                  sourcePackage.root.toFilePath(),
                  owners.first.path,
                ))) {
          language = owners.first.languageVersion;
        }
      }
      final parsed = parseString(
        content: await files[path]!.readAsString(),
        path: path,
        featureSet: language == null
            ? null
            : FeatureSet.fromEnableFlags2(
                sdkLanguageVersion: Version(language.major, language.minor, 0),
                flags: [],
              ),
        throwIfDiagnostics: false,
      );
      final errors = parsed.errors.where(
        (diagnostic) =>
            diagnostic.diagnosticCode.severity == DiagnosticSeverity.ERROR,
      );
      if (errors.isNotEmpty) {
        throw FormatException('Cannot parse $path: ${errors.first.message}');
      }
      for (final directive in parsed.unit.directives) {
        if (directive is UriBasedDirective) {
          final targets = [
            directive.uri,
            if (directive is NamespaceDirective)
              for (final configuration in directive.configurations)
                configuration.uri,
          ];
          for (final target in targets) {
            final dependency = resolve(path, target.stringValue);
            if (dependency == null) continue;
            graph.edge(path, dependency);
            if (directive is PartDirective) {
              graph.edge(dependency, path);
              graph.partOwners.putIfAbsent(dependency, () => {}).add(path);
            }
          }
        } else if (directive is PartOfDirective) {
          graph.parts.add(path);
          if (directive.uri != null) {
            final owner = resolve(path, directive.uri!.stringValue);
            if (owner != null) graph.edge(path, owner);
          }
        }
      }
    }
    graph.validateParts();
    if (localRoots == null) {
      graph.problems.addAll(
        graph.sourceProblems.values.expand((problems) => problems),
      );
    }
    return graph;
  }
}
