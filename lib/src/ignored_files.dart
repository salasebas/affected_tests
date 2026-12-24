import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'git_changes.dart';
import 'test_directory.dart';

const _packageMetadata = {
  'pubspec.yaml',
  'pubspec.lock',
  'pubspec_overrides.yaml',
  'dart_test.yaml',
};

String selectedReason(
  List<String> changed,
  Set<String> ignored,
  Set<String> selected,
  TestDirectory testDirectory,
) {
  if (changed.isEmpty) return 'No changed files; no tests to run.';
  if (changed.length == ignored.length) {
    return 'Every changed file is ignored; no tests to run.';
  }
  if (selected.isEmpty) {
    return 'Only tests outside ${testDirectory.name}/ depend on the changed Dart sources; no tests to run.';
  }
  return 'Tests transitively depend on the changed Dart sources.';
}

Future<Set<String>> ignoredFiles({
  required List<Glob> patterns,
  required GitChanges changes,
  required Set<String> packageRoots,
  required Iterable<String> sources,
  Set<String> resolutionRoots = const {},
}) async {
  if (patterns.isEmpty) return {};
  final tracked = await changes.trackedFiles();
  final protected = await _ProtectedInputs.read(
    changes.repository,
    packageRoots: packageRoots,
    resolutionRoots: resolutionRoots,
    sources: sources,
    links: {...tracked.links, ...changes.links},
  );
  final changed = changes.paths.toSet();
  final ignored = <String>{};
  for (final path in {...changed, ...tracked.paths}) {
    final pattern = patterns
        .where((pattern) => pattern.matches(path))
        .firstOrNull;
    if (pattern == null) continue;
    if (protected.contains(_absolute(changes.repository, path))) {
      throw FormatException(
        'Ignore pattern "$pattern" matches a protected input: $path.',
      );
    }
    if (changed.contains(path) && !changes.links.contains(path)) {
      ignored.add(path);
    }
  }
  return ignored;
}

String _absolute(String repository, String path) =>
    p.normalize(p.joinAll([repository, ...p.posix.split(path)]));

class _ProtectedInputs {
  _ProtectedInputs(this._repository);
  final String _repository;
  final _roots = <String>{};
  final _files = <String>{};

  static Future<_ProtectedInputs> read(
    String repository, {
    required Set<String> packageRoots,
    required Set<String> resolutionRoots,
    required Iterable<String> sources,
    required Set<String> links,
  }) async {
    final inputs = _ProtectedInputs(repository);
    inputs._roots.addAll(packageRoots.map((root) => root.toLowerCase()));
    for (final root in packageRoots) {
      for (final directory in ['lib', 'test']) {
        final resolved = await _resolve(p.join(root, directory));
        inputs._roots.add(resolved.toLowerCase());
      }
    }
    for (final source in sources) {
      await inputs._addFile(source);
    }
    for (final root in {...packageRoots, ...resolutionRoots}) {
      for (final name in [..._packageMetadata, 'flutter_test_config.dart']) {
        await inputs._addFile(p.join(root, name));
      }
      for (var directory = root; ; directory = p.dirname(directory)) {
        await inputs._addFile(
          p.join(directory, '.dart_tool', 'package_config.json'),
        );
        await inputs._addFile(p.join(directory, '.packages'));
        if (p.equals(directory, p.dirname(directory))) break;
      }
    }
    final pending = links.map((path) => _absolute(repository, path)).toSet();
    var expanded = true;
    while (expanded) {
      expanded = false;
      for (final link in pending.toList()) {
        if (!inputs._roots.any(
          (root) => p.isWithin(root, link.toLowerCase()),
        )) {
          continue;
        }
        pending.remove(link);
        expanded = true;
        final target = await _resolve(link);
        if (_isInputName(link)) inputs._add(target);
        inputs._roots.add(target.toLowerCase());
      }
    }
    return inputs;
  }

  bool contains(String path) {
    path = path.toLowerCase();
    return _files.contains(path) ||
        (_isInputName(path) && _roots.any((root) => p.isWithin(root, path)));
  }

  Future<void> _addFile(String path) async {
    _add(path);
    _add(await _resolve(path));
  }

  void _add(String path) {
    var current = p.normalize(path);
    while (p.isWithin(_repository, current) &&
        _files.add(current.toLowerCase())) {
      current = p.dirname(current);
    }
  }
}

bool _isInputName(String path) {
  final name = p.basename(path).toLowerCase();
  return _packageMetadata.contains(name) || name.endsWith('.dart');
}

Future<String> _resolve(String path, [int links = 0]) async {
  if (links > 100) throw FormatException('Symbolic link cycle: $path.');
  switch (await FileSystemEntity.type(path, followLinks: false)) {
    case FileSystemEntityType.link:
      final parent = await _resolve(p.dirname(path), links);
      final target = await Link(path).target();
      return _resolve(p.join(parent, target), links + 1);
    case FileSystemEntityType.notFound:
      if (p.dirname(path) == path) return path;
      final parent = await _resolve(p.dirname(path), links);
      return switch (p.basename(path)) {
        '.' => parent,
        '..' => p.dirname(parent),
        final name => p.join(parent, name),
      };
    default:
      return File(path).resolveSymbolicLinks();
  }
}
