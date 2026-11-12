# Historical test timing and balanced execution

## Recommendation

Keep the existing selector output as the source of truth. Add a separate timing store and a runner layer that accepts the selected file list, estimates each file's cost, partitions the whole files deterministically, and executes each group under a caller-specified worker limit. Start with opt-in execution and one worker by default. This is the smallest design that preserves selection correctness while allowing measurement of parallel gains.

The public `package:test` JSON reporter is suitable for collecting timings: it emits newline-delimited JSON; `suite` identifies the test file by path; `testStart` and `testDone` identify test intervals; each event's `time` is milliseconds since the runner started. Virtual loading tests have empty `groupIDs`; exclude them so compilation and runner preparation do not become a test cost. Include `setUpAll` and `tearDownAll` events with real group IDs, even when hidden. Ignore skipped events and merge overlapping intervals within each suite. Attribute elapsed intervals by suite ID and aggregate by normalized relative path. The protocol is asynchronous and events may interleave, so correlate by test ID and suite ID rather than line adjacency. [JSON reporter protocol](https://github.com/dart-lang/test/blob/master/pkgs/test/doc/json_reporter.md), [load-suite reporter implementation](https://github.com/dart-lang/test/blob/master/pkgs/test_core/lib/src/runner/reporter/json.dart)

This timing deliberately excludes checkout, dependency resolution, and other caller preparation: those happen before launching the test runner and are outside the reporter clock. Do not use whole-process duration as the file weight. Keep preparation and process startup visible as separate wall-clock measurements in benchmarks; startup is excluded from per-file weights but must be included in the end-to-end comparison of extra workers.

For grouping, sort by estimated duration descending, then path ascending; repeatedly append the next file to the currently lightest group, breaking load ties by file count and then group index. This is deterministic LPT (longest processing time first) for indivisible files. Clamp group count to `min(requested workers, selected file count)`; fewer files than workers simply yields fewer non-empty groups. No file is split or omitted. Keep grouping pure and verify the union equals the selected list with no duplicates.

Use a small versioned JSON timing store keyed by package-relative path, with runner identity/version, observation time, and successful observation metadata. Define stale records explicitly (for example, incompatible runner identity or expired age) and treat absent, malformed, or stale entries as unknown. Update weights only from complete successful runs; do not replace good history with a failed, interrupted, skipped-only, or malformed report. Missing or stale records affect estimates only, never selection: retain every selected path and assign unknowns a deterministic fallback estimate (the median of valid observed file durations, with a 1 ms minimum, or 1 ms if no valid history exists). A stale store can therefore reduce balance but cannot lose tests. Mercurius uses source ancestry checks and treats unmapped specs conservatively; that is useful precedent for invalidating history, not a reason to copy its thresholds or worker policy. [Mercurius `test_selection.rb`](https://github.com/compitienda/compitienda/blob/main/apps/mercurius/lib/test_selection.rb) (retrieved successfully with `gh api`).

## Native runner options

`dart test` supports `--total-shards` and `--shard-index`; it can shard individual test cases, or whole suites with `--shard-by-suite`. The docs describe suite sharding as useful for avoiding loading every suite in each shard, but this is not a historical-duration-aware assignment. `--test-randomize-ordering-seed` only shuffles test order; it does not balance work. Explicit test paths can be combined with the documented shard invocation, but that still delegates partitioning to the runner and cannot express LPT weights. [Official `package:test` running and sharding docs](https://github.com/dart-lang/test/blob/master/pkgs/test/README.md)

Flutter's `flutter test` exposes `--total-shards`, `--shard-index`, `--test-randomize-ordering-seed`, `--reporter json`, and `--file-reporter`. Its tool source maps the shard values into `TestFilterSpecification` and passes the random seed and reporter into the execution specification. This confirms availability at the Flutter CLI layer; validate semantics against the minimum Flutter version supported by a consumer before relying on native sharding. Native shards can be benchmarked as a baseline, but explicit LPT file groups are needed for historical file weights. [Flutter test command source](https://github.com/flutter/flutter/blob/master/packages/flutter_tools/lib/src/commands/test.dart)

## Execution and failure policy

Treat worker count as a resource limit supplied by the caller; do not infer it from CPU count or copy Mercurius's thresholds. Flutter tests may contend for memory, devices, ports, or shared fixtures even when CPU is available. Launch no more than the requested number of concurrent runner processes. Preserve runner arguments and environment for every worker. Wait for all started workers, report each command's exit status, and return nonzero if any worker fails or cannot start; a missing final JSON `done` event is incomplete even if output parsing found no failed test. Keep stdout/stderr and per-worker JSON separate or safely multiplexed. Update history only after every worker succeeds with a complete report. Save measured durations and keep skipped or platform-filtered files at their valid prior timing or the unknown estimate, so one unmeasured file does not block its peers.

## Benchmark before changing defaults

Use the existing pinned AppFlowy Editor fixture (196 files) and Dart `args` fixture already documented in `bench/README.md`. Warm dependency/build preparation once, record it separately, then compare: serial selected execution; LPT groups at several caller-allowed worker counts; native suite sharding where supported; and the complete suite. Repeat in randomized order and report medians plus spread, exact SDK/runner versions, hardware, selected files, worker count, and failures. Measure the full selected workflow from launch through the slowest worker, including each extra runner's startup and scheduling overhead; separately show cold preparation if a fresh CI job will pay it. Also include selector time when claiming user-visible change-to-result improvement. Retain current defaults unless end-to-end selected execution improves repeatably without a resource or correctness regression. Existing benchmark evidence shows broad selections and warmed runner comparisons matter, while preparation is already recorded separately. [Benchmark method and fixtures](README.md), [public consumer pilot](consumer.md).

## Source access

The issue's Mercurius reference was accessible through GitHub CLI and inspected directly. The Dart JSON protocol is documented in the `dart-lang/test` source. The Flutter CLI source was retrieved from the official `flutter/flutter` repository. The `dart.dev/go/test-docs/json_reporter.md` redirect was not accessible through the web fetcher, so the equivalent first-party protocol document in the package repository is linked above.

## Other project comparison

[`pytest-split`'s `LeastDurationAlgorithm`](https://github.com/jerry-git/pytest-split/blob/main/src/pytest_split/algorithms.py)
uses the same descending-duration assignment to the least-loaded group. It sorts
by name before duration to make ties deterministic, and gives unknown tests an
estimate from the relevant known tests. This supports a small, pure grouping
function here. We use whole Dart files, a median fallback to limit outlier bias,
and an explicit file-count tie break so zero-duration files still populate groups.
Unlike pytest-split's shared-nothing CI groups, this executor also divides a
single caller-supplied concurrency budget between local runner processes.

## Observed Flutter constraint

The real-suite experiment found that concurrent `flutter test --no-pub` processes
in one checkout race on shared native assets. A repeated two-process run failed
with `PathNotFoundException` copying `build/native_assets/macos/native_assets.json`
to `build/unit_test_assets/NativeAssetsManifest.json`; the other worker completed.
The [Flutter command implementation at the measured SDK revision](https://github.com/flutter/flutter/blob/ab2912035e160d9cad6306df307576da6128ebdb/packages/flutter_tools/lib/src/commands/test.dart#L532-L555)
builds native assets and uses a shared `build/unit_test_assets` directory.
`--no-test-assets` does not skip native asset construction. The build directory
configuration also does not isolate all of these paths. Adding copies of whole
projects or modifying Flutter configuration would expand this feature beyond
local test scheduling.

The implementation therefore rejects multiple local Flutter runners. Flutter
still gets timing collection and longest-file-first ordering within one runner's
native concurrency. Dart supports the bounded multi-process groups. External
Flutter shards need isolated checkouts or CI jobs and a separately designed
preparation contract. No default changes are justified by the unsafe experiment.
