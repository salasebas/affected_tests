import '../project.dart';
import '../replay.dart';

final streamPredicateFailures = {
  for (final name in [
    'allows predicates that go through event loop',
    'allows synchronous predicate',
    'can result in empty stream',
    'forwards errors emitted by the test callback',
    'forwards only events that pass the predicate',
    'forwards values to multiple listeners',
  ])
    '${streams.test}: $name',
};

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

List<Edit> streamEdits() {
  final barrelUsers = all.difference({'test/from_handlers_test.dart'});
  const flags = ['--check-extensions', '--explain'];
  Map<String, List<String>> chains(
    Set<String> extras,
    String path, [
    String? via,
  ]) => {
    for (final file in extras)
      file: [
        file,
        'lib/stream_transform.dart',
        ?via,
        path,
      ].map((file) => '${streams.package}/$file').toList(),
  };
  final buffer = aggregateFailures('buffer', 'asyncMapBuffer', [
    'general behavior groups values between trigger',
    'immediate polling emits empty list after emitting values',
  ]);
  final sample = aggregateFailures('sample', 'asyncMapSample', [
    'general behavior keeps most recent event between triggers',
    'immediate polling ignores trigger before values',
    'immediate polling ignores trigger if no pending values',
  ]);

  const debounce = 'test/debounce_test.dart';
  final debounceFailures = {
    for (final type in streamTypes)
      '$debounce: Stream type [$type] debounceBuffer Emits all values as a list',
    '$debounce: Stream type [broadcast] debounceBuffer multiple listeners all get values',
  };

  const aggregate = 'lib/src/aggregate_sample.dart';
  const extra = {
    'test/audit_test.dart',
    'test/concurrent_async_map_test.dart',
    'test/debounce_test.dart',
    'test/throttle_test.dart',
  };
  return [
    Edit(
      'predicate (default)',
      streams.source,
      streams.before,
      streams.after,
      failures: streamPredicateFailures,
      expected: barrelUsers,
    ),
    Edit(
      'predicate (extensions)',
      streams.source,
      streams.before,
      streams.after,
      failures: streamPredicateFailures,
      expected: {streams.test},
      flags: flags,
    ),
    for (final (name, edit, failures) in [
      ('discard aggregate', 'currentResults = aggregate(value, null)', buffer),
      (
        'keep first aggregate',
        'currentResults ??= aggregate(value, currentResults)',
        {...buffer, ...sample},
      ),
    ])
      Edit(
        name,
        aggregate,
        'currentResults = aggregate(value, currentResults)',
        edit,
        expected: {
          'test/async_map_buffer_test.dart',
          'test/async_map_sample_test.dart',
          'test/buffer_test.dart',
          'test/sample_test.dart',
          ...extra,
        },
        failures: failures,
        flags: flags,
        chains: chains(extra, aggregate, 'lib/src/async_map.dart'),
      ),
    Edit(
      'debounce',
      'lib/src/rate_limit.dart',
      'soFar = collect(value, soFar)',
      'soFar = collect(value, null)',
      expected: barrelUsers,
      failures: debounceFailures,
      flags: flags,
      chains: chains(
        barrelUsers.difference({debounce}),
        'lib/src/rate_limit.dart',
      ),
    ),
    Edit(
      'shared helper',
      'test/utils.dart',
      "['single subscription', 'broadcast']",
      "['broadcast', 'single subscription']",
      expected: helperUsers,
      failures: null,
    ),
    Edit(
      'test edit',
      streams.test,
      'e > 2',
      'e >= 3',
      expected: {streams.test},
      failures: null,
    ),
    Edit(
      'missing await',
      streams.source,
      streams.before,
      'if (test(element))',
      expected: barrelUsers,
      failures: [for (final test in barrelUsers) '$test: loading $test'],
      flags: flags,
      loadErrors: true,
    ),
  ];
}
