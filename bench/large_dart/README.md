# Dart SDK workspace

[SDK 3.14.0](https://github.com/dart-lang/sdk/tree/fa8c1270c374c1346931583a17c3b7f278d3822d)
tracks 25,762 Dart files. The sparse checkout contains 5,788 of them.
The workspace includes the analyzer, analysis server, VM service, and related packages.
The [driver](../scale.dart) counted 5,555 distinct Dart files in the selector's
source sets across 19 packages, including 2,565 test files.

## Results

The three selected plans passed five times each. The full suite failed,
so these results cannot establish a speedup. Other benchmarks ran on the same
18-core Apple M5 Pro with macOS 26.7.3. The one-minute load average was 14.50
at the start.

The first selection starts a new process after each edit with the OS cache
intact. Warm selection and selection plus tests show the median and range
of five runs in milliseconds. Peak RSS is the largest of six selector
measurements in MiB. See the [individual runs](results.json).

| Edit | Tests | First, ms | Warm, ms | Peak RSS, MiB | Selection + tests, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| HTML parser | 1 | 518 | 730 (503 to 771) | 65.2 | 2,698 (2,207 to 6,025) |
| Shared test helper | 5 | 566 | 639 (544 to 765) | 65.7 | 6,614 (6,291 to 7,310) |
| Server test | 1 | 808 | 776 (633 to 920) | 64.0 | 2,693 (2,415 to 2,839) |
| Client manifest | 2,565 | 778 | 830 (580 to 941) | 66.3 | Unavailable |

A shared library can reach many more tests than the helper. In a separate
selection check, `dependency_walker.dart` reached 2,123 files. That check
did not run the tests.

## Replay

Run from the selector repository with Dart 3.14.0 and the compiled
`build/selector`. Use a fresh disposable checkout. The commands narrow the
root workspace to the checked-out packages and replace SDK checkout paths
for third-party dependencies with [locked pub packages](sdk.lock).
Git ignores the fixed root manifest change during measurement. The full-plan
edit changes a member manifest.

```sh
base=fa8c1270c374c1346931583a17c3b7f278d3822d
sdk=build/large_dart/sdk
gh repo clone dart-lang/sdk "$sdk" -- --depth=1 --branch=3.14.0 --filter=blob:none --sparse
test "$(git -C "$sdk" rev-parse HEAD)" = "$base" || exit 1
git -C "$sdk" sparse-checkout set \
  pkg/_fe_analyzer_shared pkg/analysis_server pkg/analysis_server_client \
  pkg/analysis_server_plugin pkg/analyzer pkg/analyzer_plugin \
  pkg/analyzer_testing pkg/analyzer_utilities pkg/heap_snapshot pkg/linter \
  pkg/meta pkg/perf_witness pkg/telemetry pkg/vm_service pkg/vm_service_protos \
  third_party/pkg/dap third_party/pkg/language_server_protocol
git -C "$sdk" ls-files '*.dart' | wc -l
git -C "$sdk" ls-files -t '*.dart' | rg -c '^H'
cp bench/large_dart/sdk.lock "$sdk/pubspec.lock"
(
  cd "$sdk" || exit 1
  printf 'workspace:\n  - pkg/*\n  - third_party/pkg/*\ndependency_overrides: {}\n' > pubspec_overrides.yaml
  git show HEAD:pubspec.yaml | sed '/^workspace:/,$d' > pubspec.yaml
  cat pubspec_overrides.yaml >> pubspec.yaml
  git update-index --assume-unchanged pubspec.yaml
  dart pub get --enforce-lockfile
) || exit 1
dart run bench/scale.dart "$sdk" "$base" \
  pkg/analyzer_utilities/lib/html_parser.dart \
  pkg/_fe_analyzer_shared/test/mini_types.dart \
  pkg/analysis_server_client/test/server_test.dart \
  pkg/analysis_server_client/pubspec.yaml \
  --workspace --skip-full > build/large_dart/results.json
```

Check the shared library in the same disposable checkout.

```sh
(
  cd "$sdk" || exit 1
  source_file=pkg/_fe_analyzer_shared/lib/src/util/dependency_walker.dart
  cp "$source_file" ../original.dart
  trap 'cp ../original.dart "$source_file"' EXIT
  printf '\n' >> "$source_file"
  ../../selector select --workspace --base "$base" | jq '[.packages[].tests | length] | add'
)
```

## Full suite

The full suite has no valid elapsed time. In the first package with tests,
`dart test` exited 1. The [annotated code test](https://github.com/dart-lang/sdk/blob/fa8c1270c374c1346931583a17c3b7f278d3822d/pkg/_fe_analyzer_shared/test/annotated_code_helper_test.dart#L11-L13)
looks for `pkg/_fe_analyzer_shared/test/constants/data/marker.options`
from the SDK root. The runner starts in the package directory.
Reproduce the failure with the same four workers.

```sh
(cd build/large_dart/sdk/pkg/_fe_analyzer_shared && dart test -j 4 --reporter=json)
```
