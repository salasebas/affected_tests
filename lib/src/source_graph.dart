import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

class SourceGraph {
  final dependents = <String, Set<String>>{};
  final tests = <String>{};
  final problems = <String>[];
  final parts = <String>{};
  final partOwners = <String, Set<String>>{};

  void edge(String from, String to) {
    dependents.putIfAbsent(to, () => {}).add(from);
  }

  Set<String> affected(Iterable<String> changed) {
    final reached = changed.toSet();
    final pending = reached.toList();
    while (pending.isNotEmpty) {
      for (final next in dependents[pending.removeLast()] ?? <String>{}) {
        if (reached.add(next)) pending.add(next);
      }
    }
    return reached.intersection(tests);
  }

  void validateParts() {
    for (final part in parts) {
      if (partOwners[part]?.length != 1) {
        problems.add('Unresolved or ambiguous part owner: $part.');
      }
    }
  }

  static Future<SourceGraph> build(
    String root,
    String repository, {
    Map<String, String>? localRoots,
  }) async {
    final graph = SourceGraph();
    final manifest = loadYaml(
      await File(p.join(root, 'pubspec.yaml')).readAsString(),
    );
    if (manifest is! YamlMap || manifest['name'] is! String) {
      throw const FormatException('pubspec.yaml must contain a package name.');
    }
    final name = manifest['name'] as String;
    final config = await findPackageConfig(Directory(root));
    if (config == null) {
      throw const FormatException(
        'Missing package configuration. Run pub get.',
      );
    }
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
    final rootConfig = File(p.join(root, 'flutter_test_config.dart'));
    if (await rootConfig.exists()) {
      files['flutter_test_config.dart'] = rootConfig;
      graph.dependents['flutter_test_config.dart'] = {};
      if (await FileSystemEntity.isLink(rootConfig.path)) {
        graph.problems.add(
          'Unsupported symbolic link: flutter_test_config.dart.',
        );
      }
    }
    for (final directory in ['lib', 'test']) {
      final folder = Directory(p.join(root, directory));
      if (!await folder.exists()) continue;
      await for (final entity in folder.list(
        recursive: true,
        followLinks: false,
      )) {
        if (localRoots != null &&
            localRoots.values.any(
              (other) =>
                  p.isWithin(root, other) &&
                  (p.equals(other, entity.path) ||
                      p.isWithin(other, entity.path)),
            )) {
          continue;
        }
        final path = p
            .relative(entity.path, from: root)
            .split(p.separator)
            .join('/');
        if (entity is Link) {
          graph.problems.add('Unsupported symbolic link: $path.');
        } else if (entity is File && path.endsWith('.dart')) {
          files[path] = entity;
          graph.dependents[path] = {};
          if (path.startsWith('test/') && path.endsWith('_test.dart')) {
            graph.tests.add(path);
          }
        }
      }
    }

    for (final test in graph.tests) {
      var directory = p.posix.dirname(test);
      while (true) {
        final candidate = p.posix.normalize(
          p.posix.join(directory, 'flutter_test_config.dart'),
        );
        if (files.containsKey(candidate)) {
          graph.edge(test, candidate);
          break;
        }
        if (directory == '.' ||
            File(p.join(root, directory, 'pubspec.yaml')).existsSync()) {
          break;
        }
        directory = p.posix.dirname(directory);
      }
    }

    String? resolve(String from, String? value) {
      if (value == null) {
        graph.problems.add('Unresolved directive in $from.');
        return null;
      }
      final uri = Uri.tryParse(value);
      if (uri == null || uri.hasQuery || uri.hasFragment || uri.hasAuthority) {
        graph.problems.add('Unresolved URI in $from: $value.');
        return null;
      }
      if (uri.scheme == 'dart') return null;
      Uri? target;
      if (uri.scheme == 'package') {
        try {
          target = config.resolve(uri);
        } on ArgumentError {
          graph.problems.add('Unresolved package URI in $from: $value.');
          return null;
        }
        if (target != null && uri.pathSegments.first != name) {
          if (localRoots != null &&
              target.scheme == 'file' &&
              File.fromUri(target).existsSync()) {
            final path = File.fromUri(target).resolveSymbolicLinksSync();
            if (localRoots.values.any(
              (root) => p.isWithin(p.join(root, 'lib'), path),
            )) {
              return path;
            }
            if (p.isWithin(repository, path)) {
              graph.problems.add('Unsupported local import in $from: $value.');
            }
          }
          if (target.scheme != 'file' || !File.fromUri(target).existsSync()) {
            graph.problems.add('Unresolved import in $from: $value.');
          }
          return null;
        }
      } else if (!uri.hasScheme && !uri.path.startsWith('/')) {
        target = files[from]!.uri.resolveUri(uri);
      }
      if (target == null || target.scheme != 'file') {
        graph.problems.add('Unresolved import in $from: $value.');
        return null;
      }
      final targetFile = File.fromUri(target);
      if (!targetFile.existsSync()) {
        graph.problems.add('Unresolved import in $from: $value.');
        return null;
      }
      final resolvedPath = targetFile.resolveSymbolicLinksSync();
      if (localRoots != null &&
          !p.isWithin(root, resolvedPath) &&
          localRoots.values.any(
            (localRoot) =>
                p.isWithin(p.join(localRoot, 'lib'), resolvedPath) ||
                p.isWithin(p.join(localRoot, 'test'), resolvedPath),
          )) {
        return resolvedPath;
      }
      final path = p
          .relative(resolvedPath, from: root)
          .split(p.separator)
          .join('/');
      if (!files.containsKey(path)) {
        graph.problems.add(
          'Unresolved or unsupported import in $from: $value.',
        );
        return null;
      }
      return path;
    }

    for (final entry in files.entries) {
      final path = entry.key;
      final parsed = parseString(
        content: await entry.value.readAsString(),
        path: path,
        throwIfDiagnostics: false,
      );
      if (parsed.errors.isNotEmpty) {
        throw FormatException(
          'Cannot parse $path: ${parsed.errors.first.message}',
        );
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
    if (localRoots == null) graph.validateParts();
    return graph;
  }
}
