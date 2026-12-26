import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

const _maxWorkers = 4;
const _minBytesPerWorker = 128 * 1024;

/// The URIs in the directives of each of [paths], in the same order and with
/// every conditional branch. A URI is null when it is not a constant string.
///
/// Parses on several isolates when there is enough source to gain from it.
Future<List<List<String?>>> readDirectives(List<String> paths) async {
  final sizes = [for (final path in paths) File(path).lengthSync()];
  final workers = min(
    min(Platform.numberOfProcessors, _maxWorkers),
    sizes.fold(0, (total, size) => total + size) ~/ _minBytesPerWorker,
  );
  if (workers < 2) return paths.map(_parse).toList();
  final largestFirst = List.generate(paths.length, (index) => index)
    ..sort((a, b) => sizes[b].compareTo(sizes[a]));
  final loads = List.filled(workers, 0);
  final batches = List.generate(workers, (_) => <int>[]);
  for (final index in largestFirst) {
    final worker = loads.indexOf(loads.reduce(min));
    loads[worker] += sizes[index];
    batches[worker].add(index);
  }
  final parsed = List.filled(paths.length, const <String?>[]);
  await Future.wait([
    for (final batch in batches)
      _parseBatch([for (final index in batch) paths[index]]).then((results) {
        for (final (position, index) in batch.indexed) {
          parsed[index] = results[position];
        }
      }),
  ]);
  return parsed;
}

Future<List<List<String?>>> _parseBatch(List<String> paths) =>
    Isolate.run(() => paths.map(_parse).toList());

List<String?> _parse(String path) => [
  for (final directive in parseString(
    content: File(path).readAsStringSync(),
    throwIfDiagnostics: false,
  ).unit.directives.whereType<UriBasedDirective>()) ...[
    directive.uri.stringValue,
    if (directive is NamespaceDirective)
      for (final configuration in directive.configurations)
        configuration.uri.stringValue,
  ],
];
