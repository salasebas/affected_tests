import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/error/error.dart' show DiagnosticSeverity;
import 'package:package_config/package_config.dart';
import 'package:pub_semver/pub_semver.dart';

enum DirectiveKind { library, part, partOf }

/// The URIs of one directive, with every conditional branch. A URI is null when
/// it is not a constant string. A `part of` that names a library has none.
typedef Directive = ({DirectiveKind kind, List<String?> uris});

typedef Source = ({String name, String path, LanguageVersion? language});

const _maxWorkers = 4;
const _minBytesPerWorker = 128 * 1024;

/// Parses [sources] on several isolates. The result keeps their order.
///
/// Throws for the first source in that order that is unreadable or invalid.
Future<List<List<Directive>>> readDirectives(List<Source> sources) async {
  final sizes = [for (final source in sources) File(source.path).lengthSync()];
  final workers = min(
    min(Platform.numberOfProcessors, _maxWorkers),
    sizes.fold(0, (total, size) => total + size) ~/ _minBytesPerWorker,
  );
  if (workers < 2) return sources.map(_parse).toList();
  final largestFirst = List.generate(sources.length, (index) => index)
    ..sort((a, b) => sizes[b].compareTo(sizes[a]));
  final loads = List.filled(workers, 0);
  final batches = List.generate(workers, (_) => <int>[]);
  for (final index in largestFirst) {
    final worker = loads.indexOf(loads.reduce(min));
    loads[worker] += sizes[index];
    batches[worker].add(index);
  }
  final parsed = List<List<Directive>?>.filled(sources.length, null);
  await Future.wait([
    for (final batch in batches)
      _parseBatch([for (final index in batch) sources[index]]).then((results) {
        for (final (position, index) in batch.indexed) {
          parsed[index] = results[position];
        }
      }),
  ]);
  return [
    for (final (index, source) in sources.indexed)
      parsed[index] ?? _parse(source),
  ];
}

Future<List<List<Directive>?>> _parseBatch(List<Source> sources) =>
    Isolate.run(() => sources.map(_tryParse).toList());

List<Directive>? _tryParse(Source source) {
  try {
    return _parse(source);
  } on Exception {
    return null;
  }
}

List<Directive> _parse(Source source) {
  final language = source.language;
  final parsed = parseString(
    content: File(source.path).readAsStringSync(),
    path: source.name,
    featureSet: language == null
        ? null
        : FeatureSet.fromEnableFlags2(
            sdkLanguageVersion: Version(language.major, language.minor, 0),
            flags: [],
          ),
    throwIfDiagnostics: false,
  );
  final error = parsed.errors
      .where(
        (diagnostic) =>
            diagnostic.diagnosticCode.severity == DiagnosticSeverity.ERROR,
      )
      .firstOrNull;
  if (error != null) {
    throw FormatException('Cannot parse ${source.name}: ${error.message}');
  }
  return [
    for (final directive in parsed.unit.directives)
      if (directive is UriBasedDirective)
        (
          kind: directive is PartDirective
              ? DirectiveKind.part
              : DirectiveKind.library,
          uris: [
            directive.uri.stringValue,
            if (directive is NamespaceDirective)
              for (final configuration in directive.configurations)
                configuration.uri.stringValue,
          ],
        )
      else if (directive is PartOfDirective)
        (
          kind: DirectiveKind.partOf,
          uris: [if (directive.uri case final uri?) uri.stringValue],
        ),
  ];
}
