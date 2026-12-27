# Which stream tests need to run?

For the debounce edit, the new selector ran one file instead of 21 and
caught all three failures. Median elapsed time fell from 983 to 882 ms.
For the two `aggregateSample` edits, the selection fell from eight files
to four and median time rose by 167 and 160 ms. Inverting the `asyncWhere`
predicate took 224 ms longer with the same one-file selection.

## Five rounds per edit

Both native executables ran `select --explain --check-extensions` on the
same [stream_transform checkout](https://github.com/dart-lang/tools/tree/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform).
Arrows show [f62fa2b](https://github.com/salasebas/affected_tests/tree/f62fa2b5c738ce3552f3dd42d05134832f159381)
→ `89079f9`. Times are medians in milliseconds. Brackets give the minimum
and maximum. The full runner used all 22 files without a selector.

| Edit | Files | Failures | Runner | Total at f62fa2b | Total at 89079f9 | Full runner |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Invert the `asyncWhere` predicate | 1 → 1 | 6 | 427 → 430 | 583 [573, 594] | 807 [802, 821] | 982 |
| Discard the previous aggregate | 8 → 4 | 14 | 682 → 627 | 838 [827, 863] | 1005 [980, 1025] | 1028 |
| Keep the first aggregate with `??=` | 8 → 4 | 32 | 699 → 636 | 851 [826, 871] | 1011 [1002, 1018] | 1014 |
| Discard the previous debounce buffer | 21 → 1 | 3 | 909 → 507 | 983 [971, 1003] | 882 [869, 893] | 973 |
| Reverse the shared `streamTypes` list | 13 → 13 | 0 | 815 → 811 | 871 [847, 909] | 856 [834, 905] | 984 |
| Change `e > 2` to `e >= 3` in one test | 1 → 1 | 0 | 430 → 433 | 488 [480, 497] | 483 [476, 496] | 1031 |
| Remove `await` from `asyncWhere` | 21 → 21 | 21 load errors | 566 → 562 | 733 [699, 748] | 764 [755, 785] | 644 |

The [samples](results.json) record `runner_ms` for the test process and
`total_ms` from starting the selector through checking its plan, running
the tests and reading the JSON report. Compilation, dependency setup and
cross-run comparisons happen outside those timers.

### Why fewer files can take longer

The [default selector](../startup/README.md#warm-selections) keeps all 21
importers for these library edits. With `--check-extensions`, each fresh
process starts from those 21 files and checks which tests can call the
edited member. Both versions did that work to select the same single
file for `asyncWhere`.

The [older check](https://github.com/salasebas/affected_tests/blob/f62fa2b5c738ce3552f3dd42d05134832f159381/lib/src/extension_impact.dart#L45-L66)
matched names and ran `dart analyze` before dropping files.
The [new check](../../lib/src/resolved_extension_users.dart#L25-L108)
also resolves declarations and their callers while `dart analyze` checks
the edited file. Subtracting runner time from total time in each round
gives a median of 157–158 ms outside the runner at `f62fa2b` and 374–380 ms
at `89079f9` for the predicate and aggregate edits. This includes process
startup and report handling. The runner saved only 55–63 ms on the
aggregate edits. Running all 22 files beat the new total in two rounds
for the first aggregate edit and three for the second.

Debounce saved 402 ms of median runner time. That covered the increase
from 71 to 376 ms outside the runner. The new total beat the old one in
all five rounds. The predicate, both aggregate edits and the compile
failure took longer in all five. Removing `await` forced both selectors
to keep all 21 importers after analysis. For this error, running the full
suite directly was faster in every round. The two passing edits bypassed
declaration resolution and had overlapping total time ranges.

## What the replay checked

The clean suite passed 477 tests. Odd rounds ran the full suite, `f62fa2b`,
then `89079f9`. Even rounds reversed that order. All 70 plans matched the
expected file sets. The [replay](run.dart#L124-L137) checked import chains
only for extra files in 15 `f62fa2b` plans across the two aggregate edits
and the debounce edit.

It checked each failure by file and test name. Each selected run matched
the full run for its files on test name, line, column, status and number
of occurrences. Each full run also matched the clean inventory for every
file that loaded.

Without `await`, all 15 runs reported the same 21 load failures. Each
file reported one compiler error at `lib/src/where.dart:48:19` because
`if (test(element))` passed a `FutureOr<bool>` where Dart required a
`bool`. All 14 tests in `from_handlers_test.dart` still passed in every
full run. Neither selector ran that file.

## Replay

We used Dart 3.14.0 on an arm64 Mac with 18 logical CPUs. No other
benchmark ran during this window. Both builds used the same 49 dependency
versions, including analyzer 14.8.0. The
[stream_transform lockfile](../locks/stream_transform.lock) pins the
test dependencies. Use Git, jq and a clone containing `f62fa2b`.

The commands build the second selector from `HEAD`. To match the selector
and replay IDs below, [use the measured revision](../README.md#replay-the-measured-revision).

```sh
git ls-tree HEAD bin lib pubspec.yaml bench/run.dart bench/test_results.dart \
  bench/streams/run.dart bench/locks/stream_transform.lock
```

```text
100644 blob fa827a7b4985af129536abe70fc304854bc2f153	bench/locks/stream_transform.lock
100644 blob a79b229b81806bc442e962d2d7073aed9c50ffae	bench/run.dart
100644 blob aef0ff9f750266aa94dd9acb92ae7f574a320b29	bench/streams/run.dart
100644 blob 2b87ccce653a7e5506f0ed2751d0d875cc1ab30c	bench/test_results.dart
040000 tree 070a6f6e590cd2793a40022ad264a881ce9fdece	bin
040000 tree ec55c8444334dd2c8e824094f3b96fc9baaab647	lib
100644 blob eadb97849d8d05ea68b49014fdf5855f5d29e152	pubspec.yaml
```

Run from the repository root. The two executables build in separate
directories. The second build starts from the first build's lockfile.

```sh
set -e
mkdir -p build
work=$(mktemp -d "$PWD/build/streams.XXXXXXXX")
mkdir "$work/before" "$work/after"
git archive f62fa2b bin lib pubspec.yaml | tar -x -C "$work/before"
git archive HEAD bin lib pubspec.yaml bench/run.dart bench/test_results.dart \
  bench/streams/run.dart bench/locks/stream_transform.lock | tar -x -C "$work/after"
(
  cd "$work/before"
  dart pub get --no-example
  dart compile exe bin/affected_tests.dart -o selector
)
cp "$work/before/pubspec.lock" "$work/after/"
(
  cd "$work/after"
  dart pub get --no-example
  mkdir -p build
  dart compile exe bin/affected_tests.dart -o build/selector
  dart bench/streams/run.dart "$work/before/selector" > "$work/samples.jsonl"
)
jq -s . "$work/samples.jsonl" > build/streams.json
```

Omit the selector argument to compare just the new build with the
full suite. The [earlier four-edit comparison](https://github.com/salasebas/affected_tests/blob/f62fa2b5c738ce3552f3dd42d05134832f159381/bench/streams/README.md)
used `139c6c5` and `f62fa2b`.

## Why these files?

- [`buffer` and `sample`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/rate_limit.dart#L266-L309)
  call [`aggregateSample`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/aggregate_sample.dart#L39-L64).
  In [`async_map.dart`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/async_map.dart#L42-L78),
  `asyncMapBuffer` calls `buffer` and `asyncMapSample` calls `aggregateSample`
  directly. A marker in `aggregateSample` recorded 187 calls from
  `buffer_test.dart`, `async_map_buffer_test.dart`, `sample_test.dart` and
  `async_map_sample_test.dart`. Passing `null` causes failures only in the
  first two files. Keeping the first value also breaks 18 tests in the other two.
- The four extra paths at f62fa2b go through [`async_map.dart`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/async_map.dart#L7-L10).
  The tests for audit, throttle, and debounce use other methods in
  `rate_limit.dart`. [`concurrentAsyncMap`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/async_map.dart#L97-L115)
  uses `transformByHandlers`. None calls `aggregateSample`.
- Only [`debounce` and `debounceBuffer`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/rate_limit.dart#L57-L79)
  call [`_debounceAggregate`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/rate_limit.dart#L313-L351).
  Only `debounce_test.dart` uses them. Discarding prior values breaks
  [list collection for both stream types and the broadcast listener test](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/test/debounce_test.dart#L248-L300).
  At `f62fa2b` the selector [stops narrowing when the method name repeats](https://github.com/salasebas/affected_tests/blob/f62fa2b5c738ce3552f3dd42d05134832f159381/lib/src/extension_impact.dart#L124-L127),
  so it keeps all 21 files that import the [public library](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/stream_transform.dart#L10).
- Only `async_where_test.dart` calls [`asyncWhere`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/where.dart#L41-L58).
  Without `await`, the condition has type `FutureOr<bool>`. All importers
  must compile it. Only [`from_handlers_test.dart`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/test/from_handlers_test.dart#L7)
  bypasses the public library.
- The 13 files in `helperUsers` iterate over [`streamTypes`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/test/utils.dart#L19)
  to register tests. No file imports `async_where_test.dart`, so editing
  its predicate requires just that test file.
