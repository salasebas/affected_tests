import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../run.dart' hide main, selector;

final helperUsers = {
  for (final name in [
    'async_expand',
    'async_map_buffer',
    'async_map_sample',
    'audit',
    'buffer',
    'concurrent_async_map',
    'debounce',
    'followd_by',
    'sample',
    'start_with',
    'switch',
    'take_until',
    'throttle',
  ])
    'test/${name}_test.dart',
};

final all = {
  ...helperUsers,
  streams.test,
  'test/combine_latest_all_test.dart',
  'test/combine_latest_test.dart',
  'test/from_handlers_test.dart',
  'test/merge_test.dart',
  'test/scan_test.dart',
  'test/tap_test.dart',
  'test/where_not_null_test.dart',
  'test/where_type_test.dart',
};

Future<void> main() async {
  final binary = p.absolute('build', 'selector');
  final locks = p.absolute('bench', 'locks');
  Directory.current = await Directory(
    'build/streams76',
  ).create(recursive: true);
  await fetch(streams);
  await checkout(streams, streams.revision, locks: locks);
  await runTests(
    streams.root,
    streams.runner,
    [],
    files: all.length,
    passes: true,
  );
  final barrelUsers = all.difference({'test/from_handlers_test.dart'});

  Future<void> replay(
    String path,
    String before,
    String after,
    Set<String> required,
    int errors, {
    bool allowLoadFailures = false,
  }) async {
    final file = File(p.join(streams.root, path));
    final source = await file.readAsString();
    if (!source.contains(before)) throw StateError('Missing $before in $path');
    await file.writeAsString(source.replaceFirst(before, after));
    try {
      final output = await run(binary, [
        'select',
        '--base',
        streams.revision,
        '--explain',
      ], streams.root);
      final plan = jsonDecode(output) as Map<String, dynamic>;
      if (plan['mode'] != 'selected') throw StateError('$plan');
      final package = (plan['packages'] as List).single as Map;
      final tests = (package['tests'] as List).cast<String>().toSet();
      final extra = tests.difference(required);
      final missing = required.difference(tests);
      if (missing.isNotEmpty || !all.containsAll(tests)) {
        throw StateError('Missing $missing in $plan');
      }
      for (final test in extra) {
        final chain = (package['explanations'][test] as List).join(' ');
        final expected = [
          test,
          'lib/stream_transform.dart',
          streams.source,
        ].map((file) => '${streams.package}/$file').join(' ');
        if (after != streams.after ||
            !barrelUsers.contains(test) ||
            chain != expected) {
          throw StateError('Unexpected dependency: $chain');
        }
      }
      final groups = {
        'selected': tests.toList(),
        'full': <String>[],
        if (extra.isNotEmpty) 'required': required.toList(),
      };
      final times = {for (final key in groups.keys) key: <double>[]};
      Set<String>? failures = allowLoadFailures
          ? {for (final test in required) '$test: loading $test'}
          : null;
      for (var i = 0; i < repetitions; i++) {
        for (final key
            in i.isEven ? groups.keys : groups.keys.toList().reversed) {
          final paths = groups[key]!;
          final result = await runTests(
            streams.root,
            streams.runner,
            paths,
            files: paths.isEmpty ? all.length : paths.length,
            passes: errors == 0,
            allowLoadFailures: allowLoadFailures,
          );
          failures ??= result.failures;
          if (result.failures.length != errors ||
              !failures.containsAll(result.failures)) {
            throw StateError(
              'Expected $errors identical failures: ${result.failures}',
            );
          }
          times[key]!.add(result.ms);
        }
      }
      stdout.writeln(
        jsonEncode({
          'edit': after,
          'mode': plan['mode'],
          'required': required.length,
          'selected': tests.length,
          'extra': extra.toList()..sort(),
          'failures': failures!.toList()..sort(),
          'runner_ms': {
            for (final entry in times.entries)
              entry.key: entry.value.map((ms) => ms.round()).toList(),
          },
        }),
      );
    } finally {
      await file.writeAsString(source);
    }
  }

  await replay(streams.source, streams.before, streams.after, {
    streams.test,
  }, 6);
  await replay(
    'test/utils.dart',
    "['single subscription', 'broadcast']",
    "['broadcast', 'single subscription']",
    helperUsers,
    0,
  );
  await replay(streams.test, 'e > 2', 'e >= 3', {streams.test}, 0);
  await replay(
    streams.source,
    streams.before,
    'if (test(element))',
    barrelUsers,
    barrelUsers.length,
    allowLoadFailures: true,
  );
}
