import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;

import 'package_scope.dart' show manifestDependencies, readManifest;

/// The resolved packages outside the selection scope.
class ExternalPackages {
  final manifests = <String>[];
  final _roots = <String, String>{};
  final _dependencies = <String, Set<String>>{};
  final _related = <String>{};

  static Future<ExternalPackages> read(
    PackageConfig config,
    List<String> localRoots,
  ) async {
    final external = ExternalPackages();
    final dependents = <String, Set<String>>{};
    final pending = <String>[];
    for (final package in config.packages) {
      if (package.root.scheme != 'file') continue;
      final root = package.root.toFilePath();
      if (localRoots.any((local) => p.equals(local, root))) {
        pending.add(package.name);
        continue;
      }
      final manifest = p.join(root, 'pubspec.yaml');
      external.manifests.add(manifest);
      if (!File(manifest).existsSync()) {
        pending.add(package.name);
        continue;
      }
      final content = await readManifest(root);
      if (content['name'] != package.name) {
        throw FormatException(
          'Package configuration does not match $root. Run pub get.',
        );
      }
      final dependencies = manifestDependencies(
        content['dependencies'],
        'dependencies',
        root,
      ).keys.toSet();
      external._roots[package.name] = root;
      external._dependencies[package.name] = dependencies;
      for (final dependency in dependencies) {
        dependents.putIfAbsent(dependency, () => {}).add(package.name);
      }
    }
    while (pending.isNotEmpty) {
      final name = pending.removeLast();
      if (external._related.add(name)) pending.addAll(dependents[name] ?? {});
    }
    return external;
  }

  /// Whether the manifests rule out that [package] imports a local package,
  /// directly or through other packages.
  bool isUnrelated(String package) => !_related.contains(package);

  /// The roots of the packages that [package] depends on, directly or not.
  Set<String> dependencyRoots(String package) {
    final visited = <String>{};
    final pending = [package];
    while (pending.isNotEmpty) {
      final name = pending.removeLast();
      if (visited.add(name)) pending.addAll(_dependencies[name] ?? {});
    }
    return {for (final name in visited) ?_roots[name]};
  }
}
