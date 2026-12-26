# Which tests need `asyncWhere`?

Inverting the predicate in [`asyncWhere`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/where.dart#L41-L58)
with `--check-extensions` selects only `test/async_where_test.dart`. That file catches all six
failures. Removing `await` on the same line still selects every test that
loads the library. All 21 fail to compile.

## Results

We alternated the [old selector](https://github.com/salasebas/affected_tests/tree/139c6c5)
and the new one with `--check-extensions` on the same edited checkout. Each of five rounds also ran
the full 22-file suite. All plans used `selected`. The [samples](results.json)
include the runner time and the elapsed time from starting `select --explain`
through checking the runner output. The table shows elapsed milliseconds
as the median and range. Dependency resolution ran before measurement.

| Edit | Files before | Files after | Failures | Before, ms | After, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Invert predicate | 21 | 1 | 6 | 1049 [1034, 1061] | 894 [870, 950] |
| Reverse shared list | 13 | 13 | 0 | 948 [932, 954] | 948 [936, 1031] |
| Edit one test | 1 | 1 | 0 | 624 [605, 655] | 614 [612, 675] |
| Remove `await` | 21 | 21 | 21 | 883 [816, 963] | 1249 [1046, 1414] |

The predicate edit eliminated all 20 extras. The median test process took
993 ms before and 576 ms after. Analysis took back part of that saving.
For the compile failure the CLI paid for analysis and ran all 21 files.
The two unchanged file sets with passing tests had overlapping ranges.
Other Dart and Flutter jobs shared the 18-core Mac.

## Replay

Use Dart 3.14.0, Git, and jq. Build the two executables in separate
directories to keep their package configurations independent.

```sh
mkdir -p build/before
git archive 139c6c5 bin lib pubspec.yaml | tar -x -C build/before
(cd build/before && dart pub get && dart compile exe bin/affected_tests.dart -o selector)
dart pub get
dart compile exe bin/affected_tests.dart -o build/selector
dart bench/streams/run.dart build/before/selector > build/streams.jsonl
jq -s . build/streams.jsonl > build/streams.json
```

Omit the argument to check just the current selector. The [replay](run.dart)
checks the unmodified suite, exact file sets, and failure identities.
For each previous extra it also verifies the import chain below.

## How the expected sets were determined

The [22 test files](https://github.com/dart-lang/tools/tree/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/test)
fall into different sets for each edit. Files outside each required set are
unrelated to that exact edit.

- Only `async_where_test.dart` calls `asyncWhere`. No other library calls it.
  Inverting the condition changes only the method body.
- For every previous extra, `--explain` showed the test importing
  `lib/stream_transform.dart`. For 18 files, following its
  [export of `src/where.dart`](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/stream_transform.dart#L15)
  brings in a library they never use.
- `where_type_test.dart` and `where_not_null_test.dart` need that export for
  `whereType` and `whereNotNull`. The old selector treated the entire file as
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
