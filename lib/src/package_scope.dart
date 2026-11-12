import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

String slash(String path) => path.split(p.separator).join('/');

class LocalPackage {
  LocalPackage(this.name, this.root, this.config, this.manifest);
  final String name;
  final String root;
  final PackageConfig config;
  final YamlMap manifest;
}

class PackageScope {
  final packages = <String, LocalPackage>{};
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
      final manifest = loadYaml(
        await File(p.join(directory, 'pubspec.yaml')).readAsString(),
      );
      if (manifest is! YamlMap || manifest['name'] is! String) {
        throw FormatException('Invalid package manifest: $directory.');
      }
      final config = await findPackageConfig(Directory(directory));
      final name = manifest['name'] as String;
      final own = config?[name];
      if (config == null ||
          own == null ||
          own.root.scheme != 'file' ||
          !p.equals(
            await Directory.fromUri(own.root).resolveSymbolicLinks(),
            directory,
          )) {
        throw FormatException(
          'Package configuration does not match $directory. Run pub get.',
        );
      }
      final previous = scope.packages[name];
      if (previous != null && !p.equals(previous.root, directory)) {
        throw FormatException('Conflicting local package name: $name.');
      }
      scope.packages[name] = LocalPackage(name, directory, config, manifest);
      final resolvedRoots = <String, String>{
        for (final package in config.packages)
          if (package.root.scheme == 'file')
            package.name: await Directory.fromUri(
              package.root,
            ).resolveSymbolicLinks(),
      };
      for (final package in config.packages) {
        if (package.root.scheme != 'file') continue;
        final path = resolvedRoots[package.name]!;
        if (p.equals(repository, path) || p.isWithin(repository, path)) {
          pending.add(path);
        }
      }
      final lock = File(p.join(directory, 'pubspec.lock'));
      if (await lock.exists()) {
        final content = loadYaml(await lock.readAsString());
        if (content is! YamlMap || content['packages'] is! YamlMap) {
          throw FormatException(
            'Invalid pubspec.lock in $directory. Run pub get.',
          );
        }
        for (final entry in (content['packages'] as YamlMap).entries) {
          if (entry.value is! YamlMap) {
            throw FormatException('Invalid lock entry: ${entry.key}.');
          }
          if ((entry.value as YamlMap)['source'] != 'path') continue;
          final path = resolvedRoots[entry.key];
          if (path == null) {
            throw FormatException(
              'Unresolved locked local dependency: ${entry.key}.',
            );
          }
          if (!p.equals(repository, path) && !p.isWithin(repository, path)) {
            scope.problems.add(
              'Local dependency is outside the Git repository: ${entry.key}.',
            );
          }
        }
      }
      final overridesFile = File(p.join(directory, 'pubspec_overrides.yaml'));
      if (await overridesFile.exists()) {
        final overrides = loadYaml(await overridesFile.readAsString());
        if (overrides is! YamlMap) {
          throw FormatException(
            'Invalid pubspec_overrides.yaml in $directory.',
          );
        }
        scope.problems.add(
          'Package overrides require the full suite: $directory.',
        );
      }
      final workspace = manifest['workspace'];
      if (workspace != null) {
        if (workspace is! YamlList ||
            workspace.any((value) => value is! String)) {
          throw FormatException('Invalid workspace in $directory.');
        }
        for (final member in workspace.cast<String>()) {
          if (member.contains(RegExp(r'[*?\[\]{}]'))) {
            scope.problems.add('Unsupported workspace glob: $member.');
            continue;
          }
          final path = await Directory(
            p.join(directory, member),
          ).resolveSymbolicLinks();
          if (!config.packages.any(
            (package) =>
                package.root.scheme == 'file' &&
                p.equals(resolvedRoots[package.name]!, path),
          )) {
            throw FormatException(
              'Workspace member is absent from package configuration: $member.',
            );
          }
          pending.add(path);
        }
      }
      for (final section in [
        'dependencies',
        'dev_dependencies',
        'dependency_overrides',
      ]) {
        final dependencies = manifest[section];
        if (dependencies == null) continue;
        if (dependencies is! YamlMap) {
          throw FormatException('Invalid $section in $directory.');
        }
        for (final entry in dependencies.entries) {
          final value = entry.value;
          if (value is! YamlMap || !value.containsKey('path')) continue;
          if (value['path'] is! String) {
            throw FormatException('Invalid path dependency: ${entry.key}.');
          }
          final path = await Directory(
            p.join(directory, value['path'] as String),
          ).resolveSymbolicLinks();
          final dependencyName = entry.key;
          if (dependencyName is! String) {
            throw FormatException('Invalid dependency name in $directory.');
          }
          final resolved = config[dependencyName];
          if (resolved == null ||
              resolved.root.scheme != 'file' ||
              !p.equals(
                await Directory.fromUri(resolved.root).resolveSymbolicLinks(),
                path,
              )) {
            throw FormatException(
              'Unresolved local dependency: ${entry.key}. Run pub get.',
            );
          }
          if (!p.equals(repository, path) && !p.isWithin(repository, path)) {
            scope.problems.add(
              'Local dependency is outside the Git repository: ${entry.key}.',
            );
          } else {
            pending.add(path);
          }
        }
      }
    }
    for (final package in scope.packages.values) {
      for (final other in scope.packages.values) {
        final resolved = package.config[other.name];
        if (resolved != null &&
            (resolved.root.scheme != 'file' ||
                !p.equals(
                  await Directory.fromUri(resolved.root).resolveSymbolicLinks(),
                  other.root,
                ))) {
          throw FormatException(
            'Inconsistent package resolution for ${other.name}.',
          );
        }
      }
    }
    return scope;
  }
}
