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

Future<void> main(List<String> args) async {
  final baseline = args.isEmpty ? null : p.absolute(args.single);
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
      final binaries = {'before': ?baseline, 'selected': binary};
      final groups = <String, List<String>>{'full': []};
      final total = {for (final key in binaries.keys) key: <int>[]};
      final times = {
        for (final key in ['full', ...binaries.keys]) key: <double>[],
      };
      Set<String>? failures = allowLoadFailures
          ? {for (final test in required) '$test: loading $test'}
          : null;
      for (var i = 0; i < repetitions; i++) {
        for (final key
            in i.isEven ? times.keys : times.keys.toList().reversed) {
          final watch = Stopwatch()..start();
          if (binaries[key] case final selector?) {
            final output = await run(selector, [
              'select',
              '--base',
              streams.revision,
              '--explain',
              if (key == 'selected') '--check-extensions',
            ], streams.root);
            final plan = jsonDecode(output) as Map<String, dynamic>;
            final package = (plan['packages'] as List).single as Map;
            final tests = (package['tests'] as List).cast<String>();
            final expected = key == 'before' && after == streams.after
                ? barrelUsers
                : required;
            if (plan['mode'] != 'selected' ||
                tests.length != expected.length ||
                !tests.toSet().containsAll(expected)) {
              throw StateError('Expected $expected in $plan');
            }
            for (final test in tests.where(
              (file) => !required.contains(file),
            )) {
              final chain = (package['explanations'][test] as List).join(' ');
              final wanted = [
                test,
                'lib/stream_transform.dart',
                streams.source,
              ].map((file) => '${streams.package}/$file').join(' ');
              if (chain != wanted) {
                throw StateError('Unexpected dependency: $chain');
              }
            }
            groups[key] = tests;
          }
          final paths = groups[key]!;
          final result = await runTests(
            streams.root,
            streams.runner,
            paths,
            files: paths.isEmpty ? all.length : paths.length,
            passes: errors == 0,
            allowLoadFailures: allowLoadFailures,
          );
          total[key]?.add(watch.elapsedMilliseconds);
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
          'mode': 'selected',
          'required': required.length,
          'selected': groups['selected']!.length,
          if (baseline != null) 'before': groups['before']!.length,
          'total_ms': total,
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
