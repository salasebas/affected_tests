# Flutter SDK workspace

The selector scanned 5,067 Dart files across 84 packages. The
[Flutter repository](https://github.com/flutter/flutter/tree/ab2912035e160d9cad6306df307576da6128ebdb)
tracked 6,556 Dart files. The three selected plans passed in all 15 runs.

Full suite time is unavailable. The first package in the full run,
`dev/benchmarks/complex_layout`, has a [Flutter Drive script](https://github.com/flutter/flutter/blob/ab2912035e160d9cad6306df307576da6128ebdb/dev/benchmarks/complex_layout/test/measure_scroll_smoothness.dart)
and no `*_test.dart` file in `test/`. Its runner command exited with status 1.
We skipped full runs, so these results cannot establish a speedup.

## Results

The workspace has 2,256 test files. Each row shows the first selection in a
fresh process, then the median and range of five more selections. We kept
the operating system's file cache. Peak RSS is the maximum across all six
selections. The last column includes selection and Flutter with four workers
for five runs. See the [raw samples](results.json).

| Edit | Test files | First, ms | Warm, ms | Peak RSS, MiB | Selection and tests, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Checkbox example | 1 | 932 | 948, 778 to 990 | 78.5 | 4484, 3748 to 5564 |
| Stocks data | 3 | 1365 | 1540, 1323 to 2075 | 77.9 | 4514, 3898 to 12935 |
| Checkbox test | 1 | 1152 | 1079, 1068 to 1766 | 78.5 | 4454, 4080 to 6371 |
| Workspace lockfile | 2256 | 1087 | 1119, 902 to 1319 | 78.3 | Unavailable |

Other benchmarks ran on the same 18-core Apple M5 Pro with macOS 26.7.3.
The one-minute load average rose from 10.91 to 19.06. A separate Checkbox
selection took 1.60 s of wall time, 1.63 s of system CPU time, and 0.69 s of
user CPU time. File access accounted for much of the active work. A separate
one-second `sample` profile showed 154 samples in file opens and 30 in
`stat`. The [directive reader](../../lib/src/directives.dart) checks the size
of each source and reads the whole file.

## Replay on macOS

Use Flutter 3.50.0 with Dart 3.14.0. Run these commands from the selector
repository. The [Flutter lockfile](https://github.com/flutter/flutter/blob/ab2912035e160d9cad6306df307576da6128ebdb/pubspec.lock)
pins the workspace dependencies. The three ignored paths contain test
packages outside this resolution. We ran the Checkbox test once to check
the runner before timing. The Stocks package had no warmup.

```sh
dart pub get
mkdir -p build/large_flutter
dart compile exe bin/affected_tests.dart -o build/selector
gh repo clone flutter/flutter build/large_flutter/sdk -- --branch 3.50.0 --depth 1
(
  cd build/large_flutter/sdk
  git rev-parse HEAD
  git ls-files '*.dart' | wc -l
  flutter pub get --enforce-lockfile
  cd packages/flutter/examples/api
  flutter test --no-pub -j 4 --reporter=json test/material/checkbox/checkbox.0_test.dart
)
dart run bench/scale.dart build/large_flutter/sdk ab2912035e160d9cad6306df307576da6128ebdb \
  packages/flutter/examples/api/lib/material/checkbox/checkbox.0.dart \
  dev/benchmarks/test_apps/stocks/lib/stock_data.dart \
  packages/flutter/examples/api/test/material/checkbox/checkbox.0_test.dart \
  pubspec.lock --workspace --runner=flutter --skip-full \
  '--ignore=engine/**' '--ignore=examples/multiple_windows/**' \
  '--ignore=dev/integration_tests/hook_user_defines/**' \
  > build/large_flutter/results.json
```

To reproduce the full suite failure, run the first package command separately.

```sh
cd build/large_flutter/sdk/dev/benchmarks/complex_layout
flutter test --no-pub -j 4 --reporter=json
```
