# Keep the current test order

Coverage helped when a new failure was late in the queue and the changed
line had run before. It offered no reliable advantage over the previous
failures on a retry. Keep the static plan and skip a production cache.
[Issue #4](https://github.com/salasebas/affected_tests/issues/4) still
applies. Reordering cannot recover the
[child-process failure](https://github.com/salasebas/affected_tests/blob/9fca72a2f3d4400978e468dd69613b8626220c68/bench/crystalball-pilot.md#failure-comparison)
that static selection missed.

## When priority helped

Each cell gives the median milliseconds to first failure and to exit.
The [five paired rounds](samples.md) include selection and map lookup.

| Edit | Current | Previous failures first | Coverage first |
| --- | ---: | ---: | ---: |
| Dart, drop a non-null value | 1205 / 1255 | 1185 / 1234 | 595 / 1255 |
| Dart, same failure in a new branch | 1217 / 1270 | 594 / 1234 | 1179 / 1228 |
| Dart, discard the aggregate | 646 / 1208 | 656 / 1259 | 639 / 1249 |
| Dart, passing edit | - / 1346 | - / 1316 | - / 1217 |
| AppFlowy, toolbar retry | 3640 / 4030 | 2623 / 4423 | 2533 / 4343 |

Coverage moved the late file from load position 20 to 1. The first
failure arrived 588 ms earlier at the paired median. The inserted branch
had no old line to rank. The previous failure still identified the file
and saved 630 ms. That history went stale on the aggregate defect.
The indirect failure in `async_map_buffer_test.dart` started in the
first four files in all three orders. Dart total times overlapped.

On the toolbar retry, both signals moved the same file from eighth
to first in the load queue. Both exposed the failure about a second
earlier. Coverage added 313 ms to total time at the paired median.
Previous failures first added 405 ms. All 75 selected runs matched
the full suite's failures. We saw no static omissions or new misses.

## What would pay for a map?

Adding coverage to a clean Dart run cost 614 ms at the paired median.
At 588 ms saved per late failure, two such failures repay one refresh.
Collecting solely for ranking costs 2,262 ms, or four such failures.
These are favorable cases. A pass saves no time to failure, and a retry
can already use the last failure. These edits establish no hit rate.

The isolated Flutter rebuild cost about 626 s more than a clean run.
At 1.154 s saved per toolbar failure, it would take roughly 540 such
failures to break even against current order. Against previous failures
first, the paired difference ranged from 130 ms slower to 237 ms faster.
There was no reliable saving to repay collection.

[GitLab](https://handbook.gitlab.com/handbook/engineering/infrastructure-platforms/developer-experience/test-intelligence/)
runs early jobs for mapped tests and prior failures. We compared those
signals within one invocation, following
[pytest's failed-first behavior](https://docs.pytest.org/en/stable/how-to/cache.html#rerunning-only-failures-or-failures-first)
at file level. Previous failures first promotes files that failed last
time. Coverage first promotes files that hit the replaced source line
on the clean revision. An insertion has no old line, so the order stays
the same. Both rules preserve plan order within each group.

## How to repeat the comparison

Follow the [benchmark setup](../README.md) with Flutter 3.50.4 and Dart
3.14.4. Use a clean checkout. Training replaces the pinned projects in
`build/bench/.cache`. Run one command at a time.

```sh
dart pub get
mkdir -p build
dart compile exe bin/affected_tests.dart -o build/selector
for project in stream_transform appflowy_editor; do
	dart run bench/ordering/train.dart "$project" || exit 1
	dart run bench/ordering/run.dart "$project" || exit 1
done
```

[Training](train.dart) checks the clean suite before any edit. Dart writes
[coverage per suite](https://github.com/dart-lang/test/blob/master/pkgs/test_core/lib/src/runner/coverage.dart).
[Flutter merges hit maps](https://github.com/flutter/flutter/blob/fd84ba6db81a704a5cc59ea539c3ecc244c930b3/packages/flutter_tools/lib/src/test/coverage_collector.dart#L85-L92),
so each editor file with tests gets its own process and LCOV output. Only positive
line counts enter the maps in `build/ordering`. Four files hit line 63
of `aggregate_sample.dart`, including `buffer_test` and `async_map_buffer_test`.
`async_where_test` did not. Both `diff_test` and `path_test` hit line 76 of
`path.dart`. The attributes test did not.

[Replay](run.dart) rotates which order runs first for five rounds.
Every run starts the clock before native selection, moves priority files
to the front in plan order, and runs the entire plan with `-j 4 -r json`.
Flutter also uses `--no-pub`. The first measurement stops at the first
[error event](https://github.com/dart-lang/test/blob/master/pkgs/test/doc/json_reporter.md).
Total ends at process exit and output drain. A separate full run checks
failure names and counts. Replay also checks every selected test's
location, result and skip status. It rejects load errors.
