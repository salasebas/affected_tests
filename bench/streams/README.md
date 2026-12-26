# Which tests need `asyncWhere`?

Inverting the predicate in [`asyncWhere`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/where.dart#L41-L58)
selects 20 extra test files. Removing `await` on the same line breaks all 21
selected files. Dropping the export from the graph would miss those failures.

## Results

All four plans used `selected`. Each reported the same failures as the
22-file suite. The [recorded runs](results.json) used Dart 3.14.0 on macOS
arm64 and selector revision `83d3655`.

| Edit | Required | Selected | Extra | Failures | Selected ms | Full suite ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Invert the predicate | 1 | 21 | 20 | 6 | 2180 | 2006 |
| Reverse the shared list | 13 | 13 | 0 | 0 | 1929 | 2415 |
| Edit one test | 1 | 1 | 0 | 0 | 985 | 1977 |
| Remove `await` | 21 | 21 | 0 | 21 load errors | 2078 | 2026 |

Running only `async_where_test.dart` caught all six predicate failures in
893 ms at the median. All times are medians for the test process alone over five rounds.
Each round reverses the previous order. Other benchmarks ran concurrently,
so these timings do not establish a speedup.

## How to reproduce

Run these commands from the selector repository with Git, Dart, and jq.

```sh
dart pub get
mkdir -p build
dart compile exe bin/affected_tests.dart -o build/selector
dart bench/streams/run.dart > build/streams.jsonl
jq -s . build/streams.jsonl > build/streams.json
```

[The replay](run.dart) fetches the revision in [the benchmark](../run.dart)
and checks the unmodified suite first. It compares each selected plan with
the reviewed files below. A full plan stops the replay. Each output line
lists the extra files, failing tests, and runner times for one edit.

## How the expected sets were determined

The [22 test files](https://github.com/dart-lang/tools/tree/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/test)
fall into different sets for each edit. Files outside each required set are
unrelated to that exact edit.

- Only `async_where_test.dart` calls `asyncWhere`. No other library calls it.
  Inverting the condition changes only the method body.
- For every extra file, `--explain` shows the test importing
  `lib/stream_transform.dart`. For 18 files, following its
  [export of `src/where.dart`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/stream_transform.dart#L15)
  brings in a library they never use.
- `where_type_test.dart` and `where_not_null_test.dart` need that export for
  `whereType` and `whereNotNull`. The selector treats the entire file as
  changed, so a change to a different method selects both.
- Without `await`, the condition has type `FutureOr<bool>`. All 21 importers
  must compile it. Only `from_handlers_test.dart` imports the implementation
  of `from_handlers.dart` directly and bypasses that export.
- Reversing `streamTypes` changes test registration order in the 13 files
  listed in `helperUsers`. Each imports `test/utils.dart` and iterates over
  the list. No other test imports the helper, directly or indirectly.
- Changing `e > 2` to `e >= 3` in `async_where_test.dart` requires that test
  alone. No other file imports it.

To check the call sites and imports, run these commands in
`build/streams76/build/bench/.cache/stream_transform/pkgs/stream_transform`.

```sh
rg 'asyncWhere|whereType|whereNotNull|streamTypes' lib test
rg '^(import|export|part) ' lib test
```
