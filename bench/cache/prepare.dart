import 'dart:io';

import 'package:path/path.dart' as p;

import '../run.dart' show checkout, editor, fetch, streams;

Future<void> main() async {
  final locks = p.absolute('bench/locks');
  Directory.current = await Directory('build/cache79').create(recursive: true);
  for (final project in [streams, editor]) {
    await fetch(project);
    await checkout(project, project.revision, locks: locks);
  }
}
