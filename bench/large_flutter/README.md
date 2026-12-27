# Measure the Flutter SDK workspace

Use GitHub CLI and BSD `time -l` on macOS. See the
[historical measurements](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/large_flutter/README.md).
Keep `--skip-full`. The first package has a Flutter Drive script and
no default test files. A full run fails there.

Use Flutter 3.50.0 with Dart 3.14.0. Run these commands from the selector
repository. The [Flutter lockfile](https://github.com/flutter/flutter/blob/ab2912035e160d9cad6306df307576da6128ebdb/pubspec.lock)
pins the workspace dependencies. The three ignored paths contain test
packages outside this resolution. Warm up the Checkbox test before measuring.

```sh
set -e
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
