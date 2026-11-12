# Small Dart and Flutter benchmarks

Five repeatable scenarios on two real OSS packages. The runner downloads only
the needed package directories into temporary sparse Git checkouts. It changes
those copies and removes them when finished.

## Run it

From this repository, with Git, Dart, Flutter, and network access available:

```sh
dart pub get
dart run bench/run.dart 3 > bench/results.json
```

Run just one project or change the repetition count:

```sh
dart run bench/run.dart 1 args
dart run bench/run.dart 3 url_launcher
```

Progress goes to stderr. JSON goes to stdout. The output records exact source
commits, SDK and dependency versions, selected paths, selector samples, median
times, and failed test identities. Package resolution uses the currently
available compatible dependencies, so compare the recorded versions too.

## Fixtures and cases

| Fixture | Pinned source | Package | Test files |
| --- | --- | --- | ---: |
| Dart `args` | [`fa0c6b7`](https://github.com/dart-lang/core/tree/fa0c6b77d67b6837eb2891e251c40cdfbeab1f4d/pkgs/args) | `pkgs/args` | 10 |
| Flutter `url_launcher` | [`14f9933`](https://github.com/flutter/packages/tree/14f9933a8cd60456bba2a47b318c4906b9720379/packages/url_launcher/url_launcher) | `packages/url_launcher/url_launcher` | 4 |

Each project gets the same cases:

| Case | Edit | Expected behavior |
| --- | --- | --- |
| `clean` | None | Empty selected plan |
| `leaf` | Append a newline to a source file | Select dependent tests; selected and full suites pass |
| `test` | Append a newline to one test | Select that test |
| `global` | Append a newline to `pubspec.yaml` | Full plan |
| `regression` | Break behavior in the source file | Selected and full suites fail on the same test identities |

The source targets are `args/lib/src/arg_parser.dart` and
`url_launcher/lib/src/link.dart`. The first is broadly shared, which deliberately
shows a case where selection saves little. Regression injection changes
`ArgParser`'s `allowTrailingOptions` default to false and inverts `Link.isDisabled`.
The runner first verifies that each original complete suite passes.

## Method

- Compile the selector once with `dart compile exe`. Exclude compilation, cloning, dependency resolution, and version checks from timings.
- Start a fresh selector process for every sample. Include process startup, Git queries, package metadata, source reads, parsing, and a cold graph build. There is no persistent graph cache. Filesystem caches may be warm.
- Report the median of three repetitions by default. Selected and complete test commands also run three times for `leaf` and `regression`, always selected first.
- Time tests separately with `dart test --reporter json` or `flutter test --no-pub --reporter json`. Their timers include runner startup and compilation.
- Compare failed test identities using each test's suite path and name. Stop on a failed baseline, unexpected plan, missing regression failure, or disagreement between selected and full failures.
- `clean`, `test`, and `global` measure selection only. The full plan is inspected without launching another suite. Null test timings mean no test command was measured for that row.

This measures an ahead-of-time compiled CLI. `dart run` and globally activated
entrypoints can have different startup costs. These tiny suites do not predict
large application performance, and fixed execution order can favor the full
run through warmed caches. No speedup is promised.

## Results

Measured on 2026-11-11, Apple M5 Pro, macOS 26.7.2, Dart 3.14.0, Flutter 3.50.0.
Three repetitions per measured command. [Raw output](results.json) includes
versions and the selected files.

| Fixture / case | Selected files | Selector | Selected tests | Full tests |
| --- | ---: | ---: | ---: | ---: |
| args / clean | 0/10 | 86 ms | not run | not run |
| args / leaf | 9/10 | 87 ms | 1,417 ms | 1,438 ms |
| args / test | 1/10 | 91 ms | not run | not run |
| args / global | full, 10/10 | 88 ms | not run | not run |
| args / regression | 9/10 | 86 ms | 1,529 ms | 1,486 ms |
| url_launcher / clean | 0/4 | 95 ms | not run | not run |
| url_launcher / leaf | 1/4 | 90 ms | 1,494 ms | 1,671 ms |
| url_launcher / test | 1/4 | 95 ms | not run | not run |
| url_launcher / global | full, 4/4 | 92 ms | not run | not run |
| url_launcher / regression | 1/4 | 91 ms | 1,510 ms | 1,715 ms |

Add the selector and selected test columns to compare the whole workflow with
the full test column. The broad Dart edit costs more than running everything.
The narrow Flutter edit saves some time here, but startup dominates both.

Both selected and complete runs detect the one injected Dart failure and the
four injected Flutter failures. The JSON lists their identities. These cases
establish regression detection for these edits, not a universal completeness
claim.

## Implementation sources

The selector uses the public [`analyzer` parser](https://pub.dev/documentation/analyzer/8.1.1/dart_analysis_utilities/parseString.html)
and directive AST APIs, plus [`package_config`](https://pub.dev/documentation/package_config/2.2.0/package_config/PackageConfig-class.html)
for URI resolution. No symbol resolution or regular expressions are needed.
Git history follows [`git merge-base --all`](https://git-scm.com/docs/git-merge-base)
and NUL-delimited status output.

Prior implementations and fixtures reviewed before building v1:

- [Flutter Diff Action's graph](https://github.com/ProjectAJ14/flutter_diff_action/blob/main/packages/dart_diff_cli/lib/src/utils/import_graph.dart) and [graph/Git tests](https://github.com/ProjectAJ14/flutter_diff_action/blob/main/packages/dart_diff_cli/test/src/utils/utils_test.dart) cover exports, parts, conditional branches, local packages, and Git states. Its regex scanner and permissive handling of unknown paths do not meet this issue's parser and error requirements.
- [Lakos's graph builder](https://github.com/OlegAlexander/lakos/blob/master/lib/src/build_model.dart) and [tests](https://github.com/OlegAlexander/lakos/blob/master/test/build_model_test.dart) provide a small package graph example. Its line parser handles imports and exports, without the part handling required here.
- [flutter_testmap's parser](https://github.com/faroukmoamed337-blip/flutter_testmap/blob/main/lib/src/analyzer/dart_file_analyzer.dart) uses `analyzer`'s `parseString` and directive AST. Its [dependency graph tests](https://github.com/faroukmoamed337-blip/flutter_testmap/blob/main/test/analyzer/dependency_graph_test.dart) exercise transitive traversal and cycles. This v1 uses the parser approach with explicit errors, part ownership, and every conditional branch, and omits its symbol and cache layers.
