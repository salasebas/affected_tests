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

import 'external_packages.dart';
import 'package_scope.dart' show manifestDependencies, readManifest;
import 'test_directory.dart';

class SourceGraph {
  final dependents = <String, Set<String>>{};
  final dependencies = <String, Set<String>>{};
  final sourceProblems = <String, List<String>>{};
  final tests = <String>{};
  final otherTests = <String>{};
  final testRoots = <String, String>{};
  final dependencyRoots = <String>{};
  final dependencyManifests = <String>{};
  final missingAlternatives = <String>{};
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

  Set<String> affectedOtherTests(Iterable<String> changed) =>
      _distancesFrom(changed).keys.toSet().intersection(otherTests);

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

  Iterable<String> problemsForTests(Iterable<String> tests) => [
    ...problems,
    for (final source in _reachableFrom(tests)) ...?sourceProblems[source],
  ];

  Set<String> _reachableFrom(Iterable<String> tests) {
    final visited = <String>{};
    final pending = tests.toList();
    while (pending.isNotEmpty) {
      final source = pending.removeLast();
      if (!visited.add(source)) continue;
      pending.addAll(dependencies[source] ?? <String>{});
    }
    return visited;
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
    String repository,
    TestDirectory testDirectory, {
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
        final packageRoot = directory.resolveSymbolicLinksSync();
        final libraryRoot = p.relative(
          package.packageUriRoot.toFilePath(),
          from: directory.path,
        );
        return Package(
          package.name,
          Directory(packageRoot).uri,
          packageUriRoot: Directory(
            p.normalize(p.join(packageRoot, libraryRoot)),
          ).uri,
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
      final cached = <Object?>{};
      final lock = File(p.join(root, 'pubspec.lock'));
      if (await lock.exists()) {
        final content = loadYaml(await lock.readAsString());
        if (content is! YamlMap || content['packages'] is! YamlMap) {
          throw const FormatException('Invalid pubspec.lock. Run pub get.');
        }
        for (final entry in (content['packages'] as YamlMap).entries) {
          final source = entry.value is YamlMap ? entry.value['source'] : null;
          if (source == 'path') {
            graph.problems.add('Unsupported local dependency in pubspec.lock.');
          } else if (const ['hosted', 'git'].contains(source)) {
            cached.add(entry.key);
          }
        }
      }
      bool contains(String directory, String path) =>
          p.equals(directory, path) || p.isWithin(directory, path);
      for (final package in config.packages) {
        if (package.name == name || package.root.scheme != 'file') continue;
        final packageRoot = sourceConfig[package.name]!.root.toFilePath();
        if (contains(repository, package.root.toFilePath()) ||
            contains(repository, packageRoot)) {
          if (!cached.contains(package.name) ||
              contains(packageRoot, root) ||
              testDirectory.sources.any(
                (directory) => contains(p.join(root, directory), packageRoot),
              )) {
            graph.problems.add(
              'Unsupported local dependency: ${package.name}.',
            );
            continue;
          }
          graph.dependencyRoots.add(packageRoot);
          final library = Directory.fromUri(
            sourceConfig[package.name]!.packageUriRoot,
          );
          if (await library.exists() &&
              (!p.equals(await library.resolveSymbolicLinks(), library.path) ||
                  await library
                      .list(recursive: true, followLinks: false)
                      .any((entity) => entity is Link))) {
            graph.problems.add(
              'Unsupported symbolic link in dependency: ${package.name}.',
            );
          }
        }
        graph.dependencyManifests.add(p.join(packageRoot, 'pubspec.yaml'));
        final dependency = await readManifest(packageRoot);
        if (dependency['name'] != package.name) {
          throw FormatException(
            'Package configuration does not match $packageRoot. Run pub get.',
          );
        }
        final dependencies = manifestDependencies(
          dependency['dependencies'],
          'dependencies',
          packageRoot,
        );
        if (dependencies.containsKey(package.name)) {
          throw FormatException('Package depends on itself: $packageRoot.');
        }
        if (dependencies.containsKey(name)) {
          graph.problems.add(
            'Dependency ${package.name} depends on $name. '
            'Use --workspace to follow its imports.',
          );
        }
      }
    }
    final files = <String, File>{};
    final roots =
        localRoots?.values.map((entry) => entry.path).toList() ?? [root];
    final external = localRoots == null
        ? null
        : await ExternalPackages.read(sourceConfig, roots);
    graph.dependencyManifests.addAll(external?.manifests ?? const []);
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
      for (final directory in testDirectory.sources) {
        final other = testDirectory.unselected.contains(directory);
        final folder = Directory(p.join(sourceRoot, directory));
        if (other
            ? !await hasRealDirectory(sourceRoot, directory)
            : !await folder.exists()) {
          continue;
        }
        // The test runner loads every test below its directory, including those
        // of nested packages.
        final scannedElsewhere = [
          for (final nested in roots)
            if (p.isWithin(sourceRoot, nested))
              directory == testDirectory.name
                  ? p.join(nested, directory)
                  : nested,
        ];
        await for (final entity in folder.list(
          recursive: true,
          followLinks: false,
        )) {
          if (scannedElsewhere.any(
            (path) =>
                p.equals(path, entity.path) || p.isWithin(path, entity.path),
          )) {
            continue;
          }
          final path = key(entity.path);
          if (entity is Link) {
            if (other) continue;
            graph.problems.add('Unsupported symbolic link: $path.');
          } else if (entity is File && path.endsWith('.dart')) {
            files[path] = entity;
            graph.dependents[path] = {};
            if (directory != 'lib' && path.endsWith('_test.dart')) {
              (other ? graph.otherTests : graph.tests).add(path);
              graph.testRoots[path] = sourceRoot;
            }
          }
        }
      }
    }
    for (final test in graph.testRoots.keys) {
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
      final package = sourceConfig.packageOf(target);
      if (package == null || package.root.scheme != 'file') return null;
      final root = packageRoots[package.name] ??= Directory.fromUri(
        package.root,
      ).resolveSymbolicLinksSync();
      graph.dependencyRoots.add(root);
      if (external != null && external.isUnrelated(package.name)) {
        graph.dependencyRoots.addAll(external.dependencyRoots(package.name));
      }
      return root;
    }

    String? include(String from, String value, Uri target) {
      final resolvedPath = File.fromUri(target).resolveSymbolicLinksSync();
      if (target.toFilePath() != resolvedPath) {
        graph.sourceProblems
            .putIfAbsent(from, () => [])
            .add('Import path is not the real file path in $from: $value.');
        return null;
      }
      final path = key(resolvedPath);
      if (files.containsKey(path)) return path;
      final targetRoot = recordPackageRoot(target);
      if (localRoots != null &&
          targetRoot != null &&
          !roots.any((root) => p.equals(root, targetRoot)) &&
          resolvedPath.endsWith('.dart')) {
        if (external!.isUnrelated(sourceConfig.packageOf(target)!.name)) {
          return null;
        }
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

    Set<String> resolve(String from, String? value) {
      if (value == null) {
        graph.sourceProblems
            .putIfAbsent(from, () => [])
            .add('Unresolved directive in $from.');
        return {};
      }
      final uri = Uri.tryParse(value);
      // Dart counts an empty path segment when resolving `../`, but the file
      // system does not, so the file's path cannot stand in for its URI.
      if (uri == null ||
          uri.hasQuery ||
          uri.hasFragment ||
          uri.hasAuthority ||
          uri.path.contains('//')) {
        graph.sourceProblems
            .putIfAbsent(from, () => [])
            .add('Unresolved URI in $from: $value.');
        return {};
      }
      if (uri.scheme == 'dart') return {};
      final targets = <Uri>{};
      if (uri.scheme == 'package') {
        final Uri? target;
        try {
          target = sourceConfig.resolve(uri);
        } on ArgumentError {
          graph.sourceProblems
              .putIfAbsent(from, () => [])
              .add('Unresolved package URI in $from: $value.');
          return {};
        }
        if (localRoots == null &&
            target != null &&
            uri.pathSegments.first != name) {
          if (target.scheme != 'file' || !File.fromUri(target).existsSync()) {
            graph.sourceProblems
                .putIfAbsent(from, () => [])
                .add('Unresolved import in $from: $value.');
          }
          return {};
        }
        if (target != null) targets.add(target);
      } else if (!uri.hasScheme && !uri.path.startsWith('/')) {
        // Dart resolves a library's relative URIs against the URI it was loaded
        // by: its file path, or the package: URI, which never climbs above the
        // package, of any package whose lib/ contains it. Packages can nest.
        final source = files[from]!.absolute.uri;
        targets.add(source.resolveUri(uri));
        for (final package in sourceConfig.packages) {
          final libraryRoot = package.packageUriRoot.toString();
          if (!'$source'.startsWith(libraryRoot)) continue;
          final libraryPath = '$source'.substring(libraryRoot.length);
          final packageSource = Uri(
            scheme: 'package',
            path: '${package.name}/$libraryPath',
          );
          targets.add(sourceConfig.resolve(packageSource.resolveUri(uri))!);
        }
      }
      targets.forEach(recordPackageRoot);
      final missing = targets
          .where(
            (target) =>
                target.scheme != 'file' || !File.fromUri(target).existsSync(),
          )
          .toSet();
      targets.removeAll(missing);
      if (targets.isEmpty) {
        graph.sourceProblems
            .putIfAbsent(from, () => [])
            .add('Unresolved import in $from: $value.');
        return {};
      }
      graph.missingAlternatives.addAll(
        missing
            .where((target) => target.scheme == 'file')
            .map((target) => target.toFilePath()),
      );
      return {for (final target in targets) ?include(from, value, target)};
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
            for (final dependency in resolve(path, target.stringValue)) {
              graph.edge(path, dependency);
              if (directive is PartDirective) {
                graph.edge(dependency, path);
                graph.partOwners.putIfAbsent(dependency, () => {}).add(path);
              }
            }
          }
        } else if (directive is PartOfDirective) {
          graph.parts.add(path);
          if (directive.uri != null) {
            for (final owner in resolve(path, directive.uri!.stringValue)) {
              graph.edge(path, owner);
            }
          }
        }
      }
    }
    graph.validateParts();
    if (localRoots == null) {
      final reachable = graph._reachableFrom(graph.tests);
      for (final MapEntry(key: source, value: problems)
          in graph.sourceProblems.entries) {
        if (testDirectory.isOther(source) && !reachable.contains(source)) {
          continue;
        }
        graph.problems.addAll(problems);
      }
    }
    return graph;
  }
}
