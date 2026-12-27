import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../project.dart';
import '../replay.dart';
import 'measure.dart';

String digest(List<int> bytes) => sha256.convert(bytes).toString();

Json identity(Replay project) => {
  'format': 1,
  'base': project.revision,
  'sdk': Platform.version,
  if (project.runner == 'flutter')
    'flutter': digest(
      File(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/flutter.version.json',
      ).readAsBytesSync(),
    ),
  'runner': project.runner,
  'os': Platform.operatingSystem,
  'lock': digest(File('${project.root}/pubspec.lock').readAsBytesSync()),
};

typedef Artifact = ({File file, String hash, Set<String> active});

String? reject(Artifact artifact, Json expected, Json envelope) {
  final meta = envelope['identity'] as Json;
  for (final entry in expected.entries) {
    if (meta[entry.key] != entry.value) return entry.key;
  }
  final keys = (envelope['hits'] as Json).keys.toSet();
  if (keys.length != artifact.active.length ||
      !keys.containsAll(artifact.active)) {
    return 'incomplete';
  }
  return null;
}

({Json? hits, String? reason}) lookup(Artifact artifact, Json expected) {
  if (!artifact.file.existsSync()) return (hits: null, reason: 'missing');
  final data = artifact.file.readAsBytesSync();
  if (digest(data) != artifact.hash) return (hits: null, reason: 'checksum');
  final body = jsonDecode(utf8.decode(gzip.decode(data))) as Json;
  final reason = reject(artifact, expected, body);
  return (hits: reason == null ? body['hits'] as Json : null, reason: reason);
}

Artifact save(String name, Replay project, Set<String> active, Json hits) {
  verifyFailures('Coverage inventory', active, hits.keys);
  final meta = identity(project);
  final watch = Stopwatch()..start();
  final bytes = utf8.encode(jsonEncode({'identity': meta, 'hits': hits}));
  final compressed = gzip.encode(bytes);
  final file = File('${output.path}/$name.json.gz')
    ..writeAsBytesSync(compressed);
  final artifact = (file: file, hash: digest(compressed), active: active);
  final saveUs = watch.elapsedMicroseconds;
  final transferUs = <int>[];
  final copy = File('${file.path}.received');
  for (var i = 0; i < repetitions; i++) {
    watch.reset();
    copy.writeAsBytesSync(file.readAsBytesSync(), flush: true);
    transferUs.add(watch.elapsedMicroseconds);
    if (digest(copy.readAsBytesSync()) != artifact.hash) {
      throw StateError('Transfer changed bytes');
    }
  }
  final probes = <String, int>{};
  void check(String reason, Artifact candidate, Json expected) {
    watch.reset();
    final result = lookup(candidate, expected);
    probes[reason] = watch.elapsedMicroseconds;
    if ((result.reason ?? 'ok') != reason) {
      throw StateError('$reason: ${result.reason}');
    }
  }

  check('ok', artifact, meta);
  for (final key in ['format', 'base', 'sdk', 'lock']) {
    check(key, artifact, {...meta, key: 'mismatch'});
  }
  check('missing', (
    file: File('${file.path}.absent'),
    hash: artifact.hash,
    active: active,
  ), meta);
  check('checksum', (file: file, hash: 'bad', active: active), meta);
  final partial = File('${file.path}.partial')
    ..writeAsBytesSync(
      gzip.encode(
        utf8.encode(
          jsonEncode({
            'identity': meta,
            'hits': Map.of(hits)..remove(active.first),
          }),
        ),
      ),
    );
  check('incomplete', (
    file: partial,
    hash: digest(partial.readAsBytesSync()),
    active: active,
  ), meta);
  File('${output.path}/$name.manifest.json').writeAsStringSync(
    jsonEncode({
      'identity': meta,
      'sha256': artifact.hash,
      'active': active.toList()..sort(),
      'bytes': bytes.length,
      'gzip': compressed.length,
      'save_us': saveUs,
      'copy_us': transferUs,
      'probes_us': probes,
    }),
  );
  return artifact;
}

Artifact saved(String name) {
  final manifest = File('${output.path}/$name.manifest.json');
  final meta = jsonDecode(manifest.readAsStringSync()) as Json;
  return (
    file: File('${output.path}/$name.json.gz'),
    hash: meta['sha256'] as String,
    active: (meta['active'] as List).cast<String>().toSet(),
  );
}

typedef Choice = ({Set<String> paths, String? reason});

Future<Choice> predict(
  Replay project,
  Set<String> plan,
  Artifact? artifact,
  String policy,
) async {
  Choice keep(String reason) => (paths: plan, reason: reason);
  if (artifact == null) return keep('missing');
  final map = lookup(artifact, identity(project));
  if (map.reason != null) return keep(map.reason!);
  final diff = await run('git', [
    'diff',
    '--relative',
    '--no-renames',
    '--unified=0',
    project.revision,
    '--',
    '.',
  ], project.root);
  final owners = <String>{};
  final hunk = RegExp(r'^@@ -(\d+)(?:,(\d+))? ', multiLine: true);
  for (final patch
      in diff.split(RegExp(r'^diff --git ', multiLine: true)).skip(1)) {
    final path = RegExp(
      r'^\+\+\+ b/(.+)$',
      multiLine: true,
    ).firstMatch(patch)?[1];
    if (path == null) return keep('deleted');
    if (plan.contains(path)) {
      owners.add(path);
      continue;
    }
    if (!path.startsWith('lib/') || !path.endsWith('.dart')) {
      return keep('other input');
    }
    final ranges = hunk.allMatches(patch).toList();
    for (final match in ranges) {
      final start = int.parse(match[1]!);
      final count = int.parse(match[2] ?? '1');
      final found = <String>{};
      for (final test in plan) {
        final lines = ((map.hits![test] as Json?)?[path] as List?)?.cast<int>();
        if (lines != null &&
            (policy == 'file' ||
                lines.any((n) => n >= start && n < start + count))) {
          found.add(test);
        }
      }
      if (found.isEmpty && policy == 'guarded') return keep('uncovered hunk');
      owners.addAll(found);
    }
  }
  if (owners.isEmpty) return keep('no hits');
  return (paths: plan.intersection(owners), reason: null);
}
