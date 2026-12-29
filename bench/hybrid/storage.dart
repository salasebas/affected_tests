import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../prediction/measure.dart' show output;
import '../prediction/predict.dart';
import '../replay.dart' show Json;

({T value, int us}) timed<T>(T Function() run) {
  final watch = Stopwatch()..start();
  final value = run();
  return (value: value, us: watch.elapsedMicroseconds);
}

Json hitsForSource(Json hits, String source) => {
  for (final test in hits.entries)
    if ((test.value as Json)[source] case final List<dynamic> lines)
      test.key: lines,
};

typedef Block = ({int offset, int length, String hash});

Block pack(File file, Json hits) {
  final sources = <String, Json>{};
  for (final test in hits.entries) {
    for (final source in (test.value as Json).entries) {
      (sources[source.key] ??= {})[test.key] = source.value;
    }
  }
  final bytes = BytesBuilder(copy: false);
  Block append(Json data) {
    final offset = bytes.length;
    final chunk = gzip.encode(utf8.encode(jsonEncode(data)));
    bytes.add(chunk);
    return (offset: offset, length: chunk.length, hash: digest(chunk));
  }

  final index = <String, Object>{};
  for (final source in sources.entries) {
    final block = append(source.value);
    index[source.key] = [block.offset, block.length, block.hash];
  }
  final root = append(index);
  file.writeAsBytesSync(bytes.takeBytes());
  return root;
}

Json readBlock(File file, Block block) {
  final reader = file.openSync();
  try {
    reader.setPositionSync(block.offset);
    final bytes = reader.readSync(block.length);
    if (digest(bytes) != block.hash) throw StateError('Bad block checksum');
    return jsonDecode(utf8.decode(gzip.decode(bytes))) as Json;
  } finally {
    reader.closeSync();
  }
}

int transfer(File file, File copy) {
  final time = timed(
    () => copy.writeAsBytesSync(file.readAsBytesSync(), flush: true),
  );
  if (digest(copy.readAsBytesSync()) != digest(file.readAsBytesSync())) {
    throw StateError('Transfer changed bytes');
  }
  return time.us;
}

void main(List<String> args) {
  final name = args.first;
  final manifest = File('${output.path}/$name.manifest.json');
  final file = File('${output.path}/$name.json.gz');
  final dir = output.createTempSync('storage-');
  try {
    final setup = timed(() {
      final meta = jsonDecode(manifest.readAsStringSync()) as Json;
      final artifact = (
        file: File('${dir.path}/received.gz'),
        hash: meta['sha256'] as String,
        active: (meta['active'] as List<dynamic>).cast<String>().toSet(),
      );
      return (artifact, meta['identity'] as Json);
    });
    final (artifact, identity) = setup.value;
    final copyUs = transfer(file, artifact.file);
    Json load() {
      final result = lookup(artifact, identity);
      return result.hits ??
          (throw StateError('Rejected $name: ${result.reason}'));
    }

    final resident = timed(load);
    final packed = File('${dir.path}/packed');
    final build = timed(() => pack(packed, resident.value));
    final received = File('${dir.path}/received.pack');
    final packedCopyUs = transfer(packed, received);
    final index = timed(() => readBlock(received, build.value));

    Json query(String source) {
      Json indexed() {
        final entry = index.value[source] as List<dynamic>?;
        if (entry == null) return <String, dynamic>{};
        return readBlock(received, (
          offset: entry[0] as int,
          length: entry[1] as int,
          hash: entry[2] as String,
        ));
      }

      final actions = {
        'repeated': () => hitsForSource(load(), source),
        'resident': () => hitsForSource(resident.value, source),
        'indexed': indexed,
      };
      final expected = hitsForSource(resident.value, source);
      final times = {for (final key in actions.keys) key: <int>[]};
      for (var round = 0; round < 6; round++) {
        final order = actions.keys.toList();
        for (final key in round.isEven ? order : order.reversed) {
          final result = timed(actions[key]!);
          if (jsonEncode(result.value) != jsonEncode(expected)) {
            throw StateError('Different coverage for $key: $source');
          }
          times[key]!.add(result.us);
        }
      }
      return {'source': source, 'tests': expected.length, 'us': times};
    }

    stdout.writeln(
      jsonEncode({
        'name': name,
        'base': identity['base'],
        'manifest_bytes': manifest.lengthSync(),
        'manifest_load_us': setup.us,
        'gzip_bytes': file.lengthSync(),
        'gzip_copy_us': copyUs,
        'resident_load_us': resident.us,
        'packed_bytes': packed.lengthSync(),
        'packed_build_us': build.us,
        'packed_copy_us': packedCopyUs,
        'index_bytes': build.value.length,
        'index_load_us': index.us,
        'sources': index.value.length,
        'queries': args.skip(1).map(query).toList(),
      }),
    );
  } finally {
    dir.deleteSync(recursive: true);
  }
}
