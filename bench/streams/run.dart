import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../run.dart' hide main, selector;
import '../test_results.dart' show verifyOutcomes;

const streamTypes = ['broadcast', 'single subscription'];

Set<String> aggregateFailures(
  String method,
  String mapper,
  List<String> cases,
) => {
  for (final type in streamTypes)
    'test/async_map_${method}_test.dart: $mapper for stream type: [$type] '
        'buffers values while work is ongoing',
  for (final trigger in streamTypes)
    for (final values in streamTypes)
      for (final name in [
        ...cases,
        'long polling two triggers in a row - emit buffere then emit next value',
      ])
        'test/${method}_test.dart: Trigger type: [$trigger], Values type: [$values] $name',
};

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
    Set<String> failures, {
    Set<String> beforeExtras = const {},
    String? beforeVia,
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
      for (var i = 0; i < repetitions; i++) {
        final round = <String, TestRun>{};
        for (final key
            in i.isEven ? times.keys : times.keys.toList().reversed) {
          final watch = Stopwatch()..start();
          if (binaries[key] case final selector?) {
            final output = await run(selector, [
              'select',
              '--base',
              streams.revision,
              '--explain',
              '--check-extensions',
            ], streams.root);
            final plan = jsonDecode(output) as Map<String, dynamic>;
            final package = (plan['packages'] as List).single as Map;
            final tests = (package['tests'] as List).cast<String>();
            final expected = key == 'before'
                ? {...required, ...beforeExtras}
                : required;
            if (plan['mode'] != 'selected' ||
                package['total_tests'] != all.length ||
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
                ?beforeVia,
                path,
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
            passes: failures.isEmpty,
            allowLoadFailures: allowLoadFailures,
          );
          total[key]?.add(watch.elapsedMilliseconds);
          if (result.failures.length != failures.length ||
              !failures.containsAll(result.failures)) {
            throw StateError(
              'Unexpected failures for $after ($key). '
              'Missing ${failures.difference(result.failures)}, '
              'extra ${result.failures.difference(failures)}',
            );
          }
          if (allowLoadFailures) {
            for (final failure in failures) {
              final messages = result.loadErrors[failure];
              if (messages == null ||
                  messages.length != 1 ||
                  !messages.single.contains('$path:') ||
                  !messages.single.contains('FutureOr<bool>') ||
                  !messages.single.contains(after)) {
                throw StateError(
                  'Unexpected load error for $failure: $messages',
                );
              }
            }
          }
          times[key]!.add(result.ms);
          round[key] = result;
        }
        for (final key in binaries.keys) {
          verifyOutcomes(
            round['full']!.outcomes,
            round[key]!.outcomes,
            groups[key]!.toSet(),
          );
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
          'failures': failures.toList()..sort(),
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

  await replay(
    streams.source,
    streams.before,
    streams.after,
    {streams.test},
    {
      for (final name in [
        'allows predicates that go through event loop',
        'allows synchronous predicate',
        'can result in empty stream',
        'forwards errors emitted by the test callback',
        'forwards only events that pass the predicate',
        'forwards values to multiple listeners',
      ])
        '${streams.test}: $name',
    },
  );
  final buffer = aggregateFailures('buffer', 'asyncMapBuffer', [
    'general behavior groups values between trigger',
    'immediate polling emits empty list after emitting values',
  ]);
  final sample = aggregateFailures('sample', 'asyncMapSample', [
    'general behavior keeps most recent event between triggers',
    'immediate polling ignores trigger before values',
    'immediate polling ignores trigger if no pending values',
  ]);
  for (final (edit, failures) in [
    ('currentResults = aggregate(value, null)', buffer),
    (
      'currentResults ??= aggregate(value, currentResults)',
      {...buffer, ...sample},
    ),
  ]) {
    await replay(
      'lib/src/aggregate_sample.dart',
      'currentResults = aggregate(value, currentResults)',
      edit,
      {
        'test/async_map_buffer_test.dart',
        'test/async_map_sample_test.dart',
        'test/buffer_test.dart',
        'test/sample_test.dart',
      },
      failures,
      beforeExtras: {
        'test/audit_test.dart',
        'test/concurrent_async_map_test.dart',
        'test/debounce_test.dart',
        'test/throttle_test.dart',
      },
      beforeVia: 'lib/src/async_map.dart',
    );
  }
  const debounce = 'test/debounce_test.dart';
  final debounceFailures = {
    for (final type in streamTypes)
      '$debounce: Stream type [$type] debounceBuffer Emits all values as a list',
    '$debounce: Stream type [broadcast] debounceBuffer multiple listeners all get values',
  };
  await replay(
    'lib/src/rate_limit.dart',
    'soFar = collect(value, soFar)',
    'soFar = collect(value, null)',
    {debounce},
    debounceFailures,
    beforeExtras: barrelUsers.difference({debounce}),
  );
  await replay(
    'test/utils.dart',
    "['single subscription', 'broadcast']",
    "['broadcast', 'single subscription']",
    helperUsers,
    {},
  );
  await replay(streams.test, 'e > 2', 'e >= 3', {streams.test}, {});
  await replay(
    streams.source,
    streams.before,
    'if (test(element))',
    barrelUsers,
    {for (final test in barrelUsers) '$test: loading $test'},
    allowLoadFailures: true,
  );
}
