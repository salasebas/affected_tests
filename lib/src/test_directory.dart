import 'dart:io';

import 'package:path/path.dart' as p;

const _standard = 'test';

class TestDirectory {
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
}

Future<bool> hasRealDirectory(String parent, String name) => Directory(parent)
    .list(followLinks: false)
    .any((entity) => entity is Directory && p.basename(entity.path) == name);
