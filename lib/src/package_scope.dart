import 'dart:io';

import 'package:glob/glob.dart';
import 'package:glob/list_local_fs.dart';
import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Whether `lib/` or `test/` contains the package-relative [path].
bool isPackageSource(String path) =>
    path.startsWith('lib/') || path.startsWith('test/');

String slash(String path) => path.split(p.separator).join('/');

class LocalPackage {
  LocalPackage(this.name, this.root, this.config);
  final String name;
  final String root;
  final PackageConfig config;
}

class PackageScope {
  final packages = <String, LocalPackage>{};
  final resolutionRoots = <String>{};
  final problems = <String>[];

  static Future<PackageScope> read(
    String root,
    String repository,
    List<String> additionalRoots,
  ) async {
    final scope = PackageScope();
    final pending = [root, ...additionalRoots];
    if (additionalRoots.isEmpty) {
      final result = await Process.run('git', [
        'ls-files',
        '-z',
        '--cached',
        '--others',
        '--exclude-standard',
        '--',
        'pubspec.yaml',
        '**/pubspec.yaml',
      ], workingDirectory: repository);
      if (result.exitCode != 0) {
        throw FormatException(
          'Cannot discover repository packages: ${result.stderr}',
        );
      }
      for (final manifest
          in (result.stdout as String)
              .split('\x00')
              .where((path) => path.isNotEmpty)) {
        pending.add(
          p.dirname(p.joinAll([repository, ...p.posix.split(manifest)])),
        );
      }
    }
    final visited = <String>{};
    final resolutions = <String, _Resolution>{};
    while (pending.isNotEmpty) {
      final directory = await Directory(
        pending.removeLast(),
      ).resolveSymbolicLinks();
      if (!p.equals(repository, directory) &&
          !p.isWithin(repository, directory)) {
        throw FormatException(
          'Package is outside the Git repository: $directory.',
        );
      }
      if (!visited.add(directory)) continue;
      var owner = directory;
      _Resolution? resolution;
      while (true) {
        resolution = resolutions[owner];
        if (resolution != null) break;
        final config = await findPackageConfig(
          Directory(owner),
          recurse: false,
        );
        if (config != null) {
          resolution = await _Resolution.read(owner, config);
          resolutions[owner] = resolution;
          break;
        }
        final parent = p.dirname(owner);
        if (parent == owner) {
          throw const FormatException(
            'Missing package configuration. Run pub get.',
          );
        }
        owner = parent;
      }
      final manifest =
          resolution.manifests[directory] ?? await readManifest(directory);
      if (!p.equals(directory, owner) &&
          !resolution.manifests.containsKey(directory)) {
        throw FormatException(
          'Missing independent package resolution for $directory. Run pub get.',
        );
      }
      final name = manifest['name'] as String;
      final ownRoot = resolution.roots[name];
      if (ownRoot == null || !p.equals(ownRoot, directory)) {
        throw FormatException(
          'Package configuration does not match $directory. Run pub get.',
        );
      }
      final previous = scope.packages[name];
      if (previous != null && !p.equals(previous.root, directory)) {
        throw FormatException('Conflicting local package name: $name.');
      }
      scope.packages[name] = LocalPackage(name, directory, resolution.config);
      scope.resolutionRoots.addAll([
        ...resolution.manifests.keys,
        ...resolution.roots.values.where(
          (root) => p.equals(repository, root) || p.isWithin(repository, root),
        ),
      ]);
      scope.problems.addAll(resolution.problems);
      if (!p.equals(repository, owner) && !p.isWithin(repository, owner)) {
        scope.problems.add(
          'Package resolution metadata is outside the Git repository: $owner.',
        );
      }
      final localPaths = <String>{...resolution.lockedPaths};
      if (manifest['workspace'] != null) {
        localPaths.addAll(
          await _workspaceMembers(directory, manifest, resolution.roots),
        );
      }
      final dependencies = <String, ({Object? value, String root})>{};
      for (final section in ['dependencies', 'dev_dependencies']) {
        final entries = manifestDependencies(
          manifest[section],
          section,
          directory,
        );
        for (final entry in entries.entries) {
          dependencies[entry.key] = (value: entry.value, root: directory);
        }
      }
      dependencies.addAll(resolution.overrides);
      for (final entry in dependencies.entries) {
        final value = entry.value.value;
        if (value is! YamlMap || !value.containsKey('path')) continue;
        if (value['path'] is! String) {
          throw FormatException('Invalid path dependency: ${entry.key}.');
        }
        final path = await Directory(
          p.join(entry.value.root, value['path'] as String),
        ).resolveSymbolicLinks();
        final resolved = resolution.roots[entry.key];
        if (resolved == null || !p.equals(resolved, path)) {
          throw FormatException(
            'Unresolved local dependency: ${entry.key}. Run pub get.',
          );
        }
        localPaths.add(path);
      }
      for (final path in localPaths) {
        if (!p.equals(repository, path) && !p.isWithin(repository, path)) {
          scope.problems.add(
            'Local dependency is outside the Git repository: $path.',
          );
        } else {
          pending.add(path);
        }
      }
    }
    return scope;
  }
}

Future<YamlMap> readManifest(String root) async {
  final manifest = loadYaml(
    await File(p.join(root, 'pubspec.yaml')).readAsString(),
  );
  if (manifest is! YamlMap || manifest['name'] is! String) {
    throw FormatException('Invalid package manifest: $root.');
  }
  return manifest;
}

final _packageName = RegExp(r'^[a-zA-Z_]\w*(\.[a-zA-Z_]\w*)*$');

Map<String, Object?> manifestDependencies(
  Object? value,
  String section,
  String root,
) {
  if (value == null) return {};
  if (value is! YamlMap ||
      value.entries.any(
        (entry) =>
            entry.key is! String ||
            !_packageName.hasMatch(entry.key as String) ||
            (entry.value is! String? && entry.value is! YamlMap),
      )) {
    throw FormatException('Invalid $section in $root.');
  }
  return {for (final entry in value.entries) entry.key as String: entry.value};
}

Future<Set<String>> _workspaceMembers(
  String root,
  YamlMap manifest,
  Map<String, String> resolvedRoots,
) async {
  final workspace = manifest['workspace'];
  if (workspace == null) return {};
  if (workspace is! YamlList || workspace.any((value) => value is! String)) {
    throw FormatException('Invalid workspace in $root.');
  }
  final members = <String>{};
  for (final pattern in workspace.cast<String>()) {
    var found = false;
    await for (final entity in Glob(
      pattern,
    ).list(root: root, followLinks: false)) {
      if (!await File(p.join(entity.path, 'pubspec.yaml')).exists()) continue;
      final directory = await Directory(entity.path).resolveSymbolicLinks();
      final member = await readManifest(directory);
      final resolved = resolvedRoots[member['name']];
      if (resolved == null || !p.equals(resolved, directory)) {
        throw FormatException(
          'Workspace member is absent from package configuration: ${entity.path}.',
        );
      }
      members.add(directory);
      found = true;
    }
    if (!found) {
      throw FormatException(
        'Workspace member is absent from the filesystem: $pattern.',
      );
    }
  }
  return members;
}

class _Resolution {
  _Resolution(this.config);
  final PackageConfig config;
  final roots = <String, String>{};
  final manifests = <String, YamlMap>{};
  final overrides = <String, ({Object? value, String root})>{};
  final lockedPaths = <String>{};
  final problems = <String>[];

  static Future<_Resolution> read(String root, PackageConfig config) async {
    final resolution = _Resolution(config);
    for (final package in config.packages) {
      if (package.root.scheme == 'file') {
        resolution.roots[package.name] = await Directory.fromUri(
          package.root,
        ).resolveSymbolicLinks();
      }
    }
    final pending = [root];
    while (pending.isNotEmpty) {
      final directory = pending.removeLast();
      if (resolution.manifests.containsKey(directory)) continue;
      var manifest = await readManifest(directory);
      final file = File(p.join(directory, 'pubspec_overrides.yaml'));
      if (await file.exists()) {
        final content = loadYaml(await file.readAsString());
        if (content is! YamlMap) {
          throw FormatException(
            'Invalid pubspec_overrides.yaml in $directory.',
          );
        }
        manifest = YamlMap.wrap({
          ...manifest,
          for (final field in [
            'dependency_overrides',
            'workspace',
            'resolution',
          ])
            if (content.containsKey(field)) field: content[field],
        });
        resolution.problems.add(
          'Package overrides require the full suite: $directory.',
        );
      }
      final resolved = resolution.roots[manifest['name']];
      if (resolved == null || !p.equals(resolved, directory)) {
        throw FormatException(
          'Package configuration does not match $directory. Run pub get.',
        );
      }
      resolution.manifests[directory] = manifest;
      pending.addAll(
        await _workspaceMembers(directory, manifest, resolution.roots),
      );
      for (final entry in manifestDependencies(
        manifest['dependency_overrides'],
        'dependency_overrides',
        directory,
      ).entries) {
        if (resolution.overrides.containsKey(entry.key)) {
          throw FormatException(
            'Conflicting dependency overrides: ${entry.key}.',
          );
        }
        resolution.overrides[entry.key] = (value: entry.value, root: directory);
      }
    }
    final lock = File(p.join(root, 'pubspec.lock'));
    if (await lock.exists()) {
      final content = loadYaml(await lock.readAsString());
      if (content is! YamlMap || content['packages'] is! YamlMap) {
        throw FormatException('Invalid pubspec.lock in $root. Run pub get.');
      }
      for (final entry in (content['packages'] as YamlMap).entries) {
        if (entry.value is! YamlMap) {
          throw FormatException('Invalid lock entry: ${entry.key}.');
        }
        if ((entry.value as YamlMap)['source'] != 'path') continue;
        final path = resolution.roots[entry.key];
        if (path == null) {
          throw FormatException(
            'Unresolved locked local dependency: ${entry.key}.',
          );
        }
        resolution.lockedPaths.add(path);
      }
    }
    return resolution;
  }
}
