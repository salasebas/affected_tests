# Cross-package selection in dart-lang/build

The [pinned workspace](https://github.com/dart-lang/build/tree/753028b3d7e56ce0e5b721ca17ad82cfdbdf785a)
resolves all packages together. We run `select --workspace --explain` at
the root and evaluate three packages. A full run here means every test in
`built_collection`, `built_value`, and `build_config`. Other packages in the
plan are outside the comparison.

## Replay

Run from the selector repository root with Dart 3.14.0.

```sh
dart pub get
mkdir -p build
dart compile exe bin/affected_tests.dart -o build/selector
dart run bench/workspace/run.dart > build/workspace-results.json
```

The script fetches the pinned commit under `build/workspace75/build`, runs
`dart pub get --enforce-lockfile` with [build.lock](build.lock), and checks
that the three package URIs resolve to that checkout. It runs the full
baseline before applying each edit separately. Each pair uses the same
working tree. The script restores the changed file after each comparison.

## Expected files

The expectations follow the reviewed Dart directives at this revision.
A required file imports the edited library directly or indirectly. The
tests that fail with a particular defect form a separate set.

- In [BuiltList.map](https://github.com/dart-lang/build/blob/753028b3d7e56ce0e5b721ca17ad82cfdbdf785a/built_types/built_collection/lib/src/list/built_list.dart#L145),
  replace `_list.map(f)` with `_list.skip(1).map(f)`. This drops the first
  element. The file is a part of `src/list.dart`, which
  [built_collection.dart exports](https://github.com/dart-lang/build/blob/753028b3d7e56ce0e5b721ca17ad82cfdbdf785a/built_types/built_collection/lib/built_collection.dart).
  In `built_collection`, nine files reach that library through the list,
  list multimap, set, set multimap, or `internal/test_helpers.dart` imports.
  The three copy-on-write tests and `map_builder_test.dart` use independent
  implementations. In `built_value`, 28 files import
  [serializer.dart](https://github.com/dart-lang/build/blob/753028b3d7e56ce0e5b721ca17ad82cfdbdf785a/built_types/built_value/lib/serializer.dart),
  which imports the collection library. [BuiltListSerializer](https://github.com/dart-lang/build/blob/753028b3d7e56ce0e5b721ca17ad82cfdbdf785a/built_types/built_value/lib/src/built_list_serializer.dart#L27)
  calls the changed method. The remaining two tests import only
  `built_value.dart` or `json_object.dart` and the test framework.
- Append a newline to `build_config/lib/src/input_set.dart`. Both
  `build_config` tests import [build_config.dart](https://github.com/dart-lang/build/blob/753028b3d7e56ce0e5b721ca17ad82cfdbdf785a/build_config/lib/build_config.dart),
  which exports `InputSet`. Neither test imports the collection or serializer
  packages, and neither of those packages imports `build_config`. This edit
  checks isolation. It introduces no defect.

## Results

[The run record](results.json) lists selected files, failure identities,
and five samples per side. We alternate which side runs first. Each
sample sums the time spent in sequential `dart test --reporter=json`
processes, including startup and excluding selection. Other benchmarks
shared the machine. These times describe the workload and do not establish
a speedup.

All 45 baseline files passed. The defect produced one failure in
`built_collection` and nine in `built_value`. The selected and full runs
reported the same test names and files in every pair. Both plans used
`selected` mode. Times are medians with the observed range in milliseconds.

| Edit | Required | Selected | Extra | Selected runner | Full runner |
| --- | ---: | ---: | ---: | ---: | ---: |
| Drop the first element | 37 | 37 | 0 | 4592 (3767 to 4786) | 5815 (4784 to 8148) |
| Edit InputSet | 2 | 2 | 0 | 1102 (997 to 1264) | 5865 (5386 to 6003) |
