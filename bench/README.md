# Public Dart and Flutter benchmarks

Five repeatable scenarios on AppFlowy Editor and a small Dart control. AppFlowy
Editor is the rich-text editor package used by AppFlowy, with 196 test files.
The runner downloads pinned public source into temporary Git checkouts, changes
those copies, and removes them when finished.

For five ordinary commits from the same project's history, see the
[consumer pilot](consumer.md). It reports selection usefulness, total execution
cost, and an adoption decision separately from these controlled scenarios.

For opt-in historical grouping at a fixed total concurrency, see the
[worker overhead experiment](balance.md). It measures the complete selected
workflow, including the startup and report costs of extra runner processes.

The [local-package experiment](local-packages.md) adds `package:file` from
`dart-lang/tools` without replacing these controlled measurements. Its separate
`local_packages` section records repeated paired runs and exact dependency locks.
The [coverage experiment](coverage.md) records its diagnostic corpus under
`coverage_experiment`; its no-go recommendation leaves static selection intact.
The [consecutive-commit evaluation](history.md) uses registered complete history
windows on AppFlowy Editor and the LocalSend application. The separate
[Crystalball-inspired pilot](crystalball-pilot.md) records a real child-process
failure missed by both learned ownership and current static selection.
The [isolated LocalSend source study](localsend-source.md) compares one shared
production file with an independent complete regression reference. Its measured
gain is a controlled example, separate from historical commit frequency.

## Selection strategy and cache cost

The [Dart tool comparison](dart-selector-comparison.md) inspects Melos, Flutter
Diff Action, and TestMap. The [Jest, Vitest, and Nx comparison](selector-strategy-comparison.md)
explains their graph boundaries, runtime inputs, and different cache contracts.
These are source investigations, not execution comparisons between products.

The [selector phase profile](selector-profile.md) separates parsing, reads,
resolution, and traversal in two existing fixtures. Its complete six-pair
diagnostic is published under `selector_phase_profile` in `results.json`.
No parser cache, learned pruning, or test-result reuse is implemented here.
Caching can reduce selection overhead while preserving broad or full plans.

## Run it

From this repository, with Git, Dart, Flutter, and network access available:

```sh
dart pub get
mkdir -p build/bench
dart run bench/run.dart > build/bench/results.json
```

The default is one repetition to keep the larger suite affordable. Run just one
project, or use three repetitions for medians from repeated measurements:

```sh
dart run bench/run.dart 1 appflowy_editor
dart run bench/run.dart 3 args
```

Progress goes to stderr. JSON goes to stdout. The output records source commits,
SDK and dependency versions, selected paths, selector samples, test times, and
failed test identities. Dependency resolution uses currently available
compatible versions, including an upstream Git dependency. Use the recorded SDK
and compare dependency versions when reproducing a published result.
The Git lint dependency follows `main`; the output records its package version,
not its resolved commit.

## Keep one published result in Git

[`results.json`](results.json) is the checked-in snapshot behind the table below.
Routine reruns go under ignored `build/bench/`. When publishing a new measurement,
copy the reviewed output to `bench/results.json` and update this README together.
Publish a complete two-fixture run when replacing the controlled measurements.
Do not commit a growing collection of per-run files. The source projects and
build outputs stay outside this repository.

The same snapshot also holds the pilot under `consumer_pilot`, including exact
lockfiles for replay. The top-level `results` below retain their original
controlled measurements and dependency-resolution method.
Each runner updates its own experiment and preserves the other experiment's
published section.

## Fixtures and cases

| Fixture | Pinned source | Package | Test files |
| --- | --- | --- | ---: |
| AppFlowy Editor | [`01eccc6`](https://github.com/AppFlowy-IO/appflowy-editor/tree/01eccc6ee36bd07698bd80915289fe7070478cd2) | repository root | 196 |
| Dart `args` | [`fa0c6b7`](https://github.com/dart-lang/core/tree/fa0c6b77d67b6837eb2891e251c40cdfbeab1f4d/pkgs/args) | `pkgs/args` | 10 |

[Project selection](project-selection.md) explains the source checks, setup, and
why the complete AppFlowy app and several other large apps exceed v1's boundary.

Each project gets the same cases:

| Case | Edit | Expected behavior |
| --- | --- | --- |
| `clean` | None | Empty selected plan |
| `leaf` | Append a newline to a source file | Dependent tests selected; selected and complete suites pass |
| `test` | Append a newline to one test | One test file selected; selected and complete suites pass |
| `global` | Append a newline to `pubspec.yaml` | Full plan |
| `regression` | Break behavior in the source file | Selected and complete suites fail on the same test identities |

AppFlowy Editor's source target is `lib/src/core/document/path.dart`. The
regression changes `PathExtensions.next` to advance by two instead of one.
The matching existing test is `test/core/document/path_test.dart`.

The Dart control changes `lib/src/arg_parser.dart`, flipping `ArgParser`'s
`allowTrailingOptions` default to false for the regression. Each original
complete suite must pass before timing edited cases.

## Method

- Compile the selector once with `dart compile exe`. Exclude compilation, cloning, dependency resolution, and version checks from timings.
- Restore AppFlowy Editor's root and example `analysis_options.yaml` to the pinned revision after Flutter 3.50's automatic `pub get` migration. Record both paths in the output. Leave application and test source intact for the clean baseline.
- Start a fresh selector process for every sample. Include process startup, Git queries, metadata, source reads, parsing, and a cold graph build. There is no persistent graph cache; filesystem caches may be warm.
- With one repetition, report a single sample. With more repetitions, report medians. Selected and complete test commands run for `leaf`, `test`, and `regression`, always selected first.
- Time tests separately with `dart test --reporter json` or `flutter test --no-pub --reporter json`. Their timers include runner startup and compilation.
- Compare failed test identities using suite path and test name. Stop on a failing baseline, unexpected plan, missing regression failure, or disagreement between selected and complete failures.
- `clean` and `global` measure selection only. Inspect the full plan without launching another suite. Null test timings mean no test command was measured for that row.

This measures an ahead-of-time compiled CLI. `dart run` and global activation
can have different startup costs. Fixed execution order can favor the complete
run through warm caches. Broad exports may cause a file-level graph to select
most of the editor suite. Keep that result visible; a larger project does not
guarantee a useful speedup.

## Results

Measured on 2026-11-12, Apple M5 Pro, macOS 26.7.2, Dart 3.14.0 and Flutter 3.50.0.
Selector compiled with analyzer 14.7.0. One repetition per command. These are
single observations, not stable performance estimates. [Raw output](results.json)
includes versions, selector samples, selected files, and failure identities.

| Fixture / case | Selected files | Selector | Selected tests | Complete tests |
| --- | ---: | ---: | ---: | ---: |
| args / clean | 0/10 | 104 ms | not run | not run |
| args / leaf | 9/10 | 100 ms | 1,788 ms | 1,534 ms |
| args / test | 1/10 | 101 ms | 863 ms | 1,507 ms |
| args / global | full, 10/10 | 100 ms | not run | not run |
| args / regression | 9/10 | 105 ms | 1,828 ms | 1,478 ms |
| AppFlowy Editor / clean | 0/196 | 205 ms | not run | not run |
| AppFlowy Editor / leaf | 181/196 | 199 ms | 28,661 ms | 29,241 ms |
| AppFlowy Editor / test | 1/196 | 208 ms | 2,248 ms | 32,590 ms |
| AppFlowy Editor / global | full, 196/196 | 202 ms | not run | not run |
| AppFlowy Editor / regression | 181/196 | 203 ms | 30,898 ms | 32,218 ms |

Add selector and selected execution time to compare with a complete run. The
broad source edit still selects 181 of 196 editor test files; the test-only edit
selects one. The regression comparison detected the same failed test identities
in selected and complete runs. See JSON for every identity and the baseline time.

## Implementation sources

The selector uses the public [`analyzer` parser](https://pub.dev/documentation/analyzer/latest/dart_analysis_utilities/parseString.html)
and directive AST APIs, plus [`package_config`](https://pub.dev/documentation/package_config/2.2.0/package_config/PackageConfig-class.html)
for URI resolution. Git history follows [`git merge-base --all`](https://git-scm.com/docs/git-merge-base)
and NUL-delimited status output. Implicit Flutter configuration edges follow
Flutter's [`findTestConfigFile`](https://github.com/flutter/flutter/blob/ab2912035e/packages/flutter_tools/lib/src/test/test_config.dart)
search, using the nearest configuration and stopping at a `pubspec.yaml` boundary.

Prior implementations and fixtures reviewed before building v1:

- [Flutter Diff Action's graph](https://github.com/ProjectAJ14/flutter_diff_action/blob/main/packages/dart_diff_cli/lib/src/utils/import_graph.dart) and [tests](https://github.com/ProjectAJ14/flutter_diff_action/blob/main/packages/dart_diff_cli/test/src/utils/utils_test.dart) cover exports, parts, conditional branches, local packages, and Git states. Its regex scanner and permissive unknown-input handling differ from this CLI's parser and error requirements.
- [Lakos's graph builder](https://github.com/OlegAlexander/lakos/blob/master/lib/src/build_model.dart) and [tests](https://github.com/OlegAlexander/lakos/blob/master/test/build_model_test.dart) provide a small package graph example. Its line parser handles imports and exports without part ownership.
- [flutter_testmap's parser](https://github.com/faroukmoamed337-blip/flutter_testmap/blob/main/lib/src/analyzer/dart_file_analyzer.dart) uses `analyzer`'s directive AST. Its [graph tests](https://github.com/faroukmoamed337-blip/flutter_testmap/blob/main/test/analyzer/dependency_graph_test.dart) exercise traversal and cycles. This v1 uses that parser approach with explicit errors, parts, and every conditional branch, without symbol or cache layers.
