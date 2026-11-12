# Historical timing and worker overhead

This experiment holds total suite concurrency at four. It compares ordinary
execution with historical ordering in Flutter and with worker groups in Dart. It uses the same AppFlowy Editor fixture as [the selector
benchmark](README.md), at `01eccc6ee36bd07698bd80915289fe7070478cd2`.
A whitespace edit to `lib/src/core/document/path.dart` selects 181 of 196 files.
The Dart control uses the pinned `args` fixture from the same benchmark, selecting
9 of 10 files after a whitespace edit to `lib/src/arg_parser.dart`.

## Reproduce

Use a disposable checkout. The benchmark runs dependency preparation, restores
the upstream lint configuration rewritten by Flutter, and temporarily edits the
source file. It restores that source file on completion.

```sh
git clone https://github.com/AppFlowy-IO/appflowy-editor.git /tmp/affected-balance-fixture
git -C /tmp/affected-balance-fixture checkout 01eccc6ee36bd07698bd80915289fe7070478cd2
mkdir -p build/bench
dart run bench/balance.dart /tmp/affected-balance-fixture build/bench/balance-results.json
```

For the Dart control, prepare the `pkgs/args` fixture at
`fa0c6b77d67b6837eb2891e251c40cdfbeab1f4d` as described in [the benchmark guide](README.md),
then run `dart run bench/balance.dart <args-package> build/bench/balance-args-results.json args`.

The script compiles the current CLI, trains history with one runner and four
suite slots, then varies configuration order over three rounds. Flutter compares ordinary
execution with one timed runner. Dart also measures two and four runner groups.
Each measurement includes selection, process startup, test execution, and
scheduling. Timed runs also include runner version detection, report parsing,
and cache reads and writes. The normal baseline uses four suite slots in one
runner without timing collection. In the raw data, `shards: 0` identifies that
baseline; it does not mean zero running processes.

Each timed run starts with the same frozen history. The script checks for a
selected plan containing 181 files and successful test execution. It records
passed test counts, selected paths, worker groups, and exit codes. Dependency
versions are in the lockfile inside the history's environment identity. The
history records test and hook intervals, excluding virtual file-loading events.
The training run is separate from the repeated comparisons.

Preparation is reported separately. It includes `flutter pub get` on an already
cloned and resolved checkout, plus restoring the lint configuration. It excludes
cloning, the first dependency download, SDK installation, and compilation of the
selector. Add the same measured preparation cost to each configuration when
estimating a prepared local workflow. Fresh CI jobs need their own preparation
measurement. This experiment does not model remote workers or CI provisioning.

## Results

Measured on November 12, 2026, Apple M5 Pro, macOS 26.7.3, Flutter 3.50.0 and
Dart 3.14.0. Each row has three observations. All Flutter runs passed 905 tests;
all Dart runs passed 284 tests. Each run returned zero. Raw snapshots include
the [Flutter measurements](balance-results.json) and [Dart measurements](balance-args-results.json).

These snapshots measure implementation `225bf59`. The review fixes preserve its
grouping and concurrency, use stable Flutter machine version metadata, and let
successful files update history when another file is skipped. The final Flutter
flow was also checked on the same 181-file selection; these earlier timings do
not claim an exact performance result for the revised metadata query.

| Fixture and execution | Workflow median | Workflow range | Median plus warm preparation |
| --- | ---: | ---: | ---: |
| AppFlowy, ordinary runner | 50,971 ms | 48,230–51,689 ms | 52,055 ms |
| AppFlowy, historical order, one runner | 49,446 ms | 46,137–56,661 ms | 50,530 ms |
| args, ordinary runner | 1,869 ms | 1,859–2,072 ms | 2,354 ms |
| args, historical order, one runner | 1,821 ms | 1,818–2,019 ms | 2,306 ms |
| args, two groups | 1,811 ms | 1,766–1,874 ms | 2,296 ms |
| args, four groups | 1,864 ms | 1,808–1,920 ms | 2,349 ms |

Warm preparation cost 1,084 ms for AppFlowy and 485 ms for args. Training cost
49,279 ms and 5,034 ms respectively, and is excluded from the comparison rows.
The 181-file Flutter history and nine-file Dart history were complete. The
largest observed file duration was kept whole in its group, as were all others.

The Flutter median with history was 1,525 ms lower, but its range overlaps the
ordinary runner and includes the slowest observation. Two Dart groups reduced
the median by 58 ms, while four added processes brought almost no gain. These
small local samples do not establish a repeatable end-to-end improvement or a
reason to change defaults. Training and fresh CI preparation can outweigh the
observed differences. Measure your own suite under its actual resource limits.

## Decision

Keep the existing default runner behavior. Historical balance and extra processes
are opt in. The native runner already schedules concurrent files; extra processes
also repeat loading and preparation, so predicted group loads alone do not prove
a faster result. Native positional sharding cannot express the duration-based
assignment, so the executor sends explicit file groups to the runner instead.
See [the primary-source research](timing-research.md).

## Flutter shared-build failure

An initial exploratory run used two and four Flutter processes in one checkout.
The first passes completed, but a repeated two-process run failed while copying
`build/native_assets/macos/native_assets.json` to
`build/unit_test_assets/NativeAssetsManifest.json` with `PathNotFoundException`.
One worker exited 1; the other finished with exit 0. That partial experiment is
not evidence of a safe speedup. The final executor rejects `flutter --shards>1`
before launching workers and uses one Flutter runner's native concurrency.
The [source analysis](timing-research.md#observed-flutter-constraint) explains why
`--no-pub`, `--no-test-assets`, and a build-directory setting do not establish
isolation. Flutter groups across separate CI checkouts remain future work.
