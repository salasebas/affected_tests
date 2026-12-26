import 'dart:io';

import 'package:path/path.dart' as p;

const _standard = 'test';

class TestDirectory {
  TestDirectory._(this.name, this.unselected);

  TestDirectory(this.name)
    : unselected = {_standard, 'integration_test'}..remove(name) {
    if (name.isEmpty ||
        name.startsWith('-') ||
        name.contains(RegExp(r'[/\\?#%:]')) ||
        const ['.', '..', 'lib'].contains(name.toLowerCase())) {
      throw FormatException(
        "Invalid --test-dir '$name': use the name of one directory at the package root, other than lib, without ? # % or :.",
      );
    }
  }

  final String name;

  bool get isStandard => name == _standard;

  final Set<String> unselected;

  Set<String> get sources => {'lib', name, ...unselected};

  /// What a full run appends to the command, which runs [_standard] by itself.
  List<String> get fullRunArguments => isStandard ? const [] : [name];

  bool isSource(String packagePath) =>
      sources.any((directory) => packagePath.startsWith('$directory/'));

  bool isOther(String packagePath) =>
      unselected.any((directory) => packagePath.startsWith('$directory/'));

  /// Whether [package] contains the selected directory. A link or a name that
  /// differs in case would not match the paths that Git reports.
  Future<bool> existsIn(String package) async {
    if (await hasRealDirectory(package, name)) return true;
    final conflicts = await Directory(package)
        .list(followLinks: false)
        .where(
          (entity) =>
              p.basename(entity.path).toLowerCase() == name.toLowerCase(),
        )
        .toList();
    if (conflicts.isEmpty) return false;
    throw FormatException(
      '--test-dir must be a directory with this exact name, not a link or a file: ${conflicts.first.path}.',
    );
  }

  bool _containsPackage(Iterable<String> packages) => packages.any((package) {
    final directory = p.join(package, name);
    return packages.any(
      (other) => p.equals(directory, other) || p.isWithin(directory, other),
    );
  });

  /// Stops following [unselected] when a runner given the selected directory of
  /// one of [packages] could load their tests too, through a link or a nested
  /// package. Changes there then require a full plan.
  Future<TestDirectory> forPackages(Iterable<String> packages) async {
    var overlaps = _containsPackage(packages);
    for (final package in packages) {
      overlaps =
          overlaps || await FileSystemEntity.isLink(p.join(package, name));
    }
    return overlaps ? TestDirectory._(name, const {}) : this;
  }
}

Future<bool> hasRealDirectory(String parent, String name) => Directory(parent)
    .list(followLinks: false)
    .any((entity) => entity is Directory && p.basename(entity.path) == name);
