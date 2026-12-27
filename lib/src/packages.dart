import 'dart:convert';
import 'dart:io';

import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;

import 'git_changes.dart';
import 'test_directory.dart';

/// The packages that one `pub get` resolved.
class Resolution {
  Resolution(this._config, this._traced);
  final PackageConfig _config;

  /// Packages that can supply a Git input and their dependents.
  final Set<String> _traced;
  final _files = <Uri, Uri?>{};

  static Future<Resolution> read(File file, String repository) async {
    final config = await loadPackageConfig(file);
    // Dart 3.8 and later write this file next to the package configuration. One
    // written by hand lacks it: https://github.com/dart-lang/build has some.
    final graph = File(p.join(file.parent.path, 'package_graph.json'));
    final fixed = graph.existsSync()
        ? await _fixedPackages(file.parent.parent)
        : const <String>{};
    final traced = {
      for (final package in config.packages)
        if (!fixed.contains(package.name) ||
            _isWithin(repository, p.fromUri(package.root)))
          package.name,
    };
    if (fixed.isEmpty) return Resolution(config, traced);
    final dependents = <String, List<String>>{};
    final content = jsonDecode(await graph.readAsString()) as Map;
    for (final {'name': String name, 'dependencies': List<dynamic> dependencies}
        in (content['packages'] as List).cast<Map<String, dynamic>>()) {
      for (final dependency in dependencies.cast<String>()) {
        dependents.putIfAbsent(dependency, () => []).add(name);
      }
    }
    final pending = traced.toList();
    while (pending.isNotEmpty) {
      for (final name in dependents[pending.removeLast()] ?? const <String>[]) {
        if (traced.add(name)) pending.add(name);
      }
    }
    return Resolution(config, traced);
  }

  /// Whether [file] is in the `lib/` directory of a package.
  bool isLibrary(Uri file) => _config.toPackageUri(file) != null;

  late final _names = p.PathMap<String>.of({
    for (final package in _config.packages)
      p.fromUri(package.root): package.name,
  });

  String? nameOf(String root) => _names[root];

  /// The URI that a program loads [path] by. A library in `lib/` is a `package:`
  /// URI, whose `..` stops at `lib/`.
  Uri uriOf(String path) {
    final file = Uri.file(path);
    return _config.toPackageUri(file) ?? file;
  }

  /// The file that [uri] loads from [base], or null if it does not exist. The
  /// result keeps its `dart:` or `package:` scheme when no file that Git reports
  /// can be behind it.
  Uri? locate(Uri base, String uri) {
    final target = base.resolve(uri);
    if (target.scheme == 'dart') return target;
    return _files.putIfAbsent(target, () {
      final isPackage = target.scheme == 'package';
      final file = isPackage ? _config.resolve(target) : target;
      if (file == null || !File.fromUri(file).existsSync()) return null;
      return isPackage && !_traced.contains(target.pathSegments.first)
          ? target
          : file;
    });
  }
}

Future<Set<String>> _fixedPackages(Directory root) async {
  final lock = File(p.join(root.path, 'pubspec.lock'));
  if (!lock.existsSync()) return const {};
  try {
    final text = await lock.readAsString();
    if (!text.trimLeft().startsWith('{')) {
      return _matchFixedPackages(text.replaceAll('\r\n', '\n'));
    }
    // flutter create writes JSON before pub get rewrites the lockfile.
    // https://github.com/flutter/flutter/blob/ab2912035e160d9cad6306df307576da6128ebdb/packages/flutter_tools/lib/src/commands/create.dart#L1649-L1652
    final data = jsonDecode(text);
    return {
      if (data case {'packages': Map<String, dynamic> packages})
        for (final MapEntry(:key, :value) in packages.entries)
          if (value case {'source': 'hosted' || 'git' || 'sdk'}) key,
    };
  } on FormatException {
    return const {};
  }
}

// Pub sorts keys and writes scalar values on one line. If the document
// differs, trace every dependency instead of guessing which ones to skip.
// https://github.com/dart-lang/pub/blob/eca8f8ada939be70f0be3189db31e421dd0be7fd/lib/src/lock_file.dart#L358-L410
const _scalar = r'(?:[\w-]+|"(?:[^"\\\n]|\\.)*")';
final _lockHeader = RegExp(r'(?:#[^\n]*\n)*packages:\n');
final _lockEntry = RegExp(
  r'  ([a-z_]\w*):\n'
  '(?:    dependency: $_scalar\n)?'
  '(?:    description:(?: $_scalar\n|\n(?:      [\\w-]+: $_scalar\n)+))?'
  r'    source: (hosted|git|sdk|path)\n'
  '(?:    version: $_scalar\n)?',
);
final _sdkConstraints = RegExp('(?:sdks:\n(?:  \\w+: $_scalar\n)+)?\$');

Set<String> _matchFixedPackages(String text) {
  final header = _lockHeader.matchAsPrefix(text);
  if (header == null) return const {};
  var offset = header.end;
  final names = <String>{};
  final paths = <String>[];
  while (text.startsWith('  ', offset)) {
    final entry = _lockEntry.matchAsPrefix(text, offset);
    if (entry == null) return const {};
    final name = entry[1]!;
    if (const {'true', 'false', 'null'}.contains(name) || !names.add(name)) {
      return const {};
    }
    if (entry[2] == 'path') paths.add(name);
    offset = entry.end;
  }
  if (_sdkConstraints.matchAsPrefix(text, offset) == null) return const {};
  return names..removeAll(paths);
}

bool _isWithin(String directory, String path) =>
    p.equals(directory, path) || p.isWithin(directory, path);

class LocalPackage {
  LocalPackage(this.name, this.root, this.resolution, this.directory);
  final TestDirectory directory;
  final String name;
  final String root;
  final Resolution resolution;

  /// The packages inside the test directory of this one.
  final nested = <LocalPackage>[];

  /// Dart files in the library and test directories.
  late final sources = {
    for (final name in directory.sources)
      if (Directory(p.join(root, name)) case final folder
          when folder.existsSync())
        for (final entity in folder.listSync(recursive: true))
          if (entity is File && entity.path.endsWith('.dart')) entity.path,
  };

  late final tests = {
    for (final path in sources)
      if (path.endsWith('_test.dart') && hasTestFile(path)) path,
  };

  bool isOther(String path) =>
      directory.unselected.any((name) => p.isWithin(p.join(root, name), path));
  late final otherTests = {
    for (final path in sources)
      if (path.endsWith('_test.dart') && isOther(path)) path,
  };
  bool hasTestFile(String path) =>
      p.isWithin(p.join(root, directory.name), path);

  /// Whether [path] belongs to another package inside the test directory, which a test can
  /// run as a separate process.
  bool nestsPackageOf(String path) {
    if (!hasTestFile(path)) return false;
    for (var folder = p.dirname(path); hasTestFile(folder);) {
      if (File(p.join(folder, 'pubspec.yaml')).existsSync()) return true;
      folder = p.dirname(folder);
    }
    return false;
  }
}

/// Reads the package at [root], or every package in the repository if it is
/// null. A package that [ignored] matches can be unresolved.
Future<List<LocalPackage>> readPackages(
  String repository,
  String? root,
  bool Function(String manifest) ignored,
  TestDirectory directory, {
  Future<void> Function(List<LocalPackage>)? scan,
}) async {
  final resolutions = <String, Resolution>{};
  Future<LocalPackage?> read(String root) async {
    for (var folder = root; ; folder = p.dirname(folder)) {
      final file = File(p.join(folder, '.dart_tool', 'package_config.json'));
      if (file.existsSync()) {
        final resolution = resolutions[folder] ??= await Resolution.read(
          file,
          repository,
        );
        final name = resolution.nameOf(root);
        return name == null
            ? null
            : LocalPackage(name, root, resolution, directory);
      }
      if (folder == p.dirname(folder)) return null;
    }
  }

  if (root != null) {
    final packages = [await read(root) ?? _unresolved(root)];
    await scan?.call(packages);
    return packages;
  }

  Future<String> manifests(String kind) => runGit(repository, [
    'ls-files',
    '-z',
    kind,
    '--exclude-standard',
    '--',
    'pubspec.yaml',
    '**/pubspec.yaml',
  ]);

  final others = manifests('--others')..ignore();
  final packages = <LocalPackage>[];
  final seen = <String>{};
  for (final paths in [manifests('--cached'), others]) {
    final batch = <LocalPackage>[];
    for (final manifest in (await paths).split('\x00')) {
      if (manifest.isEmpty || !seen.add(manifest)) continue;
      final root = p.dirname(p.normalize(p.join(repository, manifest)));
      final package = await read(root);
      if (package != null) {
        batch.add(package);
      } else if (!ignored(manifest) &&
          Directory(p.join(root, directory.name)).existsSync()) {
        _unresolved(root);
      }
    }
    if (batch.isNotEmpty) await scan?.call(batch);
    packages.addAll(batch);
  }
  packages.sort((a, b) => a.root.compareTo(b.root));
  final byRoot = PackagesByRoot(packages);
  for (final package in packages) {
    for (final outer in byRoot.around(package.root)) {
      if (outer.hasTestFile(package.root)) {
        outer.nested.add(package);
        outer.tests.removeWhere(package.hasTestFile);
      }
    }
  }
  return packages;
}

class PackageIsolation {
  PackageIsolation(this._repository, this._targets, this._loaded);

  final String _repository;
  final List<LocalPackage> _targets;
  final Iterable<String> _loaded;
  late final _protected = _protectedDirectories();

  p.PathSet? _protectedDirectories() {
    final resolutions = {for (final target in _targets) target.resolution};
    final files = _loaded.toSet();
    final directories = {
      for (final resolution in resolutions) ...resolution._names.keys.nonNulls,
    };
    final protected = p.PathSet();
    void protect(String path) {
      for (var dir = path; p.isWithin(_repository, dir); dir = p.dirname(dir)) {
        if (!protected.add(dir)) break;
      }
    }

    try {
      for (final root in directories) {
        final manifest = p.join(root, 'pubspec.yaml');
        if (FileSystemEntity.isLinkSync(manifest)) files.add(manifest);
      }
      directories.addAll(files.map(p.dirname));
      for (final directory in directories) {
        protect(directory);
        protect(Directory(directory).resolveSymbolicLinksSync());
      }
      for (final file in files) {
        final type = FileSystemEntity.typeSync(file, followLinks: false);
        if (type == FileSystemEntityType.file) continue;
        if (type != FileSystemEntityType.link) return null;
        protect(p.dirname(File(file).resolveSymbolicLinksSync()));
      }
    } on FileSystemException {
      return null;
    }
    return protected;
  }

  String? _owner(String path) {
    for (var dir = p.dirname(path); _isWithin(_repository, dir);) {
      if (File(p.join(dir, 'pubspec.yaml')).existsSync()) return dir;
      if (p.equals(dir, _repository)) break;
      dir = p.dirname(dir);
    }
    return null;
  }

  bool excludes(String file) {
    if (_targets.any((target) => p.isWithin(target.root, file))) return false;
    final root = _owner(file);
    if (root == null || p.equals(root, _repository)) return false;
    if (FileSystemEntity.isLinkSync(file)) return false;
    final protected = _protected;
    if (protected == null || protected.contains(root)) return false;
    if (p.equals(p.dirname(file), root)) {
      return file.endsWith('.md') ||
          (p.basename(file) == 'pubspec.yaml' && _owner(root) == null);
    }
    const sources = ['lib', 'test', 'bin'];
    return file.endsWith('.dart') &&
        sources.any((dir) => p.isWithin(p.join(root, dir), file));
  }
}

class PackagesByRoot {
  PackagesByRoot(List<LocalPackage> packages)
    : _packages = p.PathMap.of({
        for (final package in packages) package.root: package,
      });

  final Map<String?, LocalPackage> _packages;

  /// The packages with [path] inside their roots, innermost first.
  Iterable<LocalPackage> around(String path) sync* {
    for (var folder = path; folder != p.dirname(folder);) {
      folder = p.dirname(folder);
      if (_packages[folder] case final package?) yield package;
    }
  }
}

Never _unresolved(String root) =>
    throw FormatException('Unresolved package: $root. Run pub get.');
