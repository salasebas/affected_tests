# Measure the Dart SDK workspace

Use macOS, GitHub CLI, and jq. The driver uses BSD `time -l` for peak
memory. See the [historical measurements](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/large_dart/README.md).
The full suite fails outside the SDK root, so keep `--skip-full`.

## Replay

Run from the selector repository with Dart 3.14.0 and the compiled
`build/selector`. Use a fresh disposable checkout. The commands narrow the
root workspace to the checked-out packages and replace SDK checkout paths
for third-party dependencies with [locked pub packages](sdk.lock).
Git ignores the fixed root manifest change during measurement. The full-plan
edit changes a member manifest.

```sh
set -e
mkdir -p build/large_dart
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
