import 'dart:convert';
import 'dart:io';

import '../replay.dart';

class Captures {
  Captures(this.root);

  final String root;
  final _ignored = <String, bool>{};
  final _hits = <String, Json>{};

  void record(String test, String message) {
    const marker = 'affected_tests.hits ';
    if (!message.startsWith(marker)) return;
    if (_hits.containsKey(test)) {
      throw StateError('Duplicate capture for $test');
    }
    final sources = jsonDecode(message.substring(marker.length)) as Json;
    sources.removeWhere(
      (path, _) => _ignored[path] ??= File(
        '$root/$path',
      ).readAsStringSync().contains('coverage:ignore-file'),
    );
    _hits[test] = sources;
  }

  Json finish(List<String> files) {
    verifyFailures('Captures', files, _hits.keys);
    return {for (final file in files) file: _hits[file]!};
  }
}

Map<String, int> save(Json hits, String prefix) {
  final serialize = Stopwatch()..start();
  final bytes = utf8.encode(jsonEncode(hits));
  final compressed = gzip.encode(bytes);
  final pending = File('$prefix.partial')..writeAsBytesSync(compressed);
  pending.renameSync('$prefix.json.gz');
  return {
    'write_ms': serialize.elapsedMilliseconds,
    'map_bytes': bytes.length,
    'gzip_bytes': compressed.length,
  };
}

Map<String, int> compare(Json reference, Json hits) {
  var missing = 0;
  var extra = 0;
  var changed = 0;
  for (final test in reference.keys) {
    final expected = reference[test] as Json;
    final actual = hits[test] as Json;
    final before = missing + extra;
    for (final path in {...expected.keys, ...actual.keys}) {
      final a = (expected[path] as List? ?? []).cast<int>().toSet();
      final b = (actual[path] as List? ?? []).cast<int>().toSet();
      final lost = a.difference(b);
      final added = b.difference(a);
      if (lost.isNotEmpty || added.isNotEmpty) {
        stderr.writeln('$test $path missing $lost extra $added');
      }
      missing += lost.length;
      extra += added.length;
    }
    if (missing + extra != before) changed++;
  }
  return {'changed_files': changed, 'missing': missing, 'extra': extra};
}
