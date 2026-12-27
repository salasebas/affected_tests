# Which stream tests need to run?

With `--check-extensions`, the selector ran one file instead of 21 for the
`asyncWhere` edit and eight instead of 21 for each `aggregateSample` edit.
Both CLI versions selected the same files and caught every failure.
Median total time per edit changed by at most 107 ms in either direction,
within the spread of the five rounds.

## Five rounds per edit

Both native executables ran `select --explain --check-extensions` on the
same [stream_transform checkout](https://github.com/dart-lang/tools/tree/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform).
The table compares [f62fa2b](https://github.com/salasebas/affected_tests/tree/f62fa2b5c738ce3552f3dd42d05134832f159381)
with `556a412`. Times are medians in milliseconds. Brackets give the
minimum and maximum. The full runner used all 22 files without a selector.

| Edit | Files | Failures | Runner | Total at f62fa2b | Total at 556a412 | Full runner |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Invert the `asyncWhere` predicate | 1 | 6 | 667 | 1010 [992, 1190] | 1033 [953, 1179] | 1331 |
| Discard the previous aggregate | 8 | 14 | 1016 | 1278 [1214, 1472] | 1374 [1190, 1468] | 1247 |
| Keep the first aggregate with `??=` | 8 | 32 | 1057 | 1560 [1309, 1626] | 1453 [1435, 1691] | 1543 |
| Discard the previous debounce buffer | 21 | 3 | 1454 | 1569 [1462, 1625] | 1537 [1461, 1608] | 1521 |
| Reverse the shared `streamTypes` list | 13 | 0 | 1151 | 1215 [1153, 1337] | 1208 [1182, 1263] | 1418 |
| Change `e > 2` to `e >= 3` in one test | 1 | 0 | 689 | 749 [717, 770] | 744 [718, 794] | 1344 |
| Remove `await` from `asyncWhere` | 21 | 21 load errors | 898 | 1222 [1216, 1328] | 1267 [1219, 1436] | 940 |

The [samples](results.json) record `runner_ms` for the test process and
`total_ms` from starting the selector through checking its plan, running
the tests and reading the JSON report. Compilation, dependency setup and
cross-run comparisons happen outside those timers.

### When the check costs more than it saves

The [default selector](../startup/README.md#warm-selections) keeps all 21
importers for these library edits. With `--check-extensions`, the
[check](../../lib/src/extension_impact.dart) matches names, then runs
`dart analyze` before it drops a file. For the predicate and aggregate
edits, that left a median of 348 to 408 ms outside the runner at `556a412`.
The two passing test edits need no analysis and spent 55 to 58 ms.

Running one file for `asyncWhere` beat the full suite in all five rounds.
Running eight files for the aggregate edits beat it in seven of ten.
Without `await`, analysis fails and the selector keeps all 21 files. The
full suite was faster in every round for that edit.

## What the replay checked

The clean suite passed 477 tests. Odd rounds ran the full suite, `f62fa2b`,
then `556a412`. Even rounds reversed that order. All 70 plans matched the
expected file sets. The [replay](run.dart) also checked the import chain of
each extra file in the plans for the two aggregate edits and the debounce edit.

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

We used Dart 3.14.0 on an arm64 Mac with 18 logical CPUs.
Both builds used the same dependency versions. The
[stream_transform lockfile](../locks/stream_transform.lock) pins the
test dependencies. Use Git, jq and a clone containing `f62fa2b`.

The commands build the second selector from `HEAD`. To match the
published results, [use the measured revision](../README.md#replay-the-measured-revision).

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
- The other four files reach it through [`async_map.dart`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/async_map.dart#L7-L10).
  The tests for audit, throttle, and debounce use other methods in
  `rate_limit.dart`. [`concurrentAsyncMap`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/async_map.dart#L97-L115)
  uses `transformByHandlers`. None calls `aggregateSample`. The check matches
  names, so it keeps all four.
- Only [`debounce` and `debounceBuffer`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/rate_limit.dart#L57-L79)
  call [`_debounceAggregate`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/rate_limit.dart#L313-L351).
  Only `debounce_test.dart` uses them. Discarding prior values breaks
  [list collection for both stream types and the broadcast listener test](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/test/debounce_test.dart#L248-L300).
  The selector [stops narrowing when the method name repeats](../../lib/src/extension_impact.dart),
  so it keeps all 21 files that import the [public library](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/stream_transform.dart#L10).
- Only `async_where_test.dart` calls [`asyncWhere`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/where.dart#L41-L58).
  Without `await`, the condition has type `FutureOr<bool>`. All importers
  must compile it. Only [`from_handlers_test.dart`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/test/from_handlers_test.dart#L7)
  bypasses the public library.
- The 13 files in `helperUsers` iterate over [`streamTypes`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/test/utils.dart#L19)
  to register tests. No file imports `async_where_test.dart`, so editing
  its predicate requires just that test file.
