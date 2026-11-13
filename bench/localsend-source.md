# Controlled LocalSend source change

The measured static selector saved time in all six pairs for the one frozen
production source file. Median paired savings were **10.5843%** for the newline
edit and **11.1261%** for the regression, including selection. Every selected
regression run caught all five failures from the independent complete reference.
This establishes one bounded example where source selection helps before any
graph optimization.

This study asks whether one isolated production source change can save wall time
with the current static selector while retaining every failure seen by the
independent complete suite. It is a controlled experiment with **N = 1 source
file**, not a historical frequency estimate or a safety guarantee.

Before selection, the target was frozen at LocalSend
[`8ee9b1bd13f4864eaf2caeee77a59833a2af6906`](https://github.com/localsend/localsend/tree/8ee9b1bd13f4864eaf2caeee77a59833a2af6906):
[`common/lib/api_route_builder.dart`](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/common/lib/api_route_builder.dart).
The only two registered cases append a newline or replace its sole
`const _basePath = '/api/localsend';` with `/api/localsend-broken`.
The existing
[route tests](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/app/test/unit/util/api_route_builder_test.dart)
assert literal server and client URLs. No consumer tests, manifests, or other
production files change. The original source is restored after every case.
No alternative source target is tried if selection is broad or slower.

The complete boundary follows the
[upstream CI commands](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/.github/workflows/ci.yml):
`app`: `flutter test --no-pub --reporter json` (10 files, 50 tests), then
`common`: `dart test --reporter json` (3 files, 8 tests).
The declared `app/rust_builder` plugin is prepared but has no Dart test files;
no test runner starts there. Rust tests, native integration, device transfers,
and application builds are outside this boundary. This measures `select` plus
mixed package-specific execution, not `dart_affected run`.

Selection uses `select --base HEAD --workspace --root app --package common`.
Thus only the controlled working-tree edit enters `changed_files`, rather than
the whole upstream commit. A fresh compiled selector process runs for every
pair. There is no training phase. Three pairs per case alternate selected-first
and complete-first; the starting order also alternates between cases. Each
selected workflow includes selection and every executed test process, including
startup and compilation. Cloning, dependency setup, selector compilation, the
unchanged complete baseline, and an independent complete regression reference
are recorded separately. Report parsing and artifact writing are outside process
timers, as in the history protocol.

Every report must have one initial start and terminal done, a consistent exit
status, complete suite inventory, unique suite/test IDs, one completion per
started test, and attributed failures. The baseline must pass all 13 files and
58 tests without skips or errors. Every paired complete run covers all 13 files;
selected reports cover exactly their planned files. Failure identities include
package, suite path, and test name and must equal the independent complete
reference. Matching exit status 1 alone does not qualify.

## Measured results

The exclusive measurement window ran on 2026-11-13 from 00:05:27.040638 to
00:06:51.528590 UTC, on Apple M5 Pro, ARM64, macOS 26.7.3, build 25G342.
Selector source was
`bd5eeac0a6dd668413cffa7e30352249a6115551`, inherited in checkout
`b653c63`. It includes the documentation-warning and package-language-version
compatibility fixes. The selector used Dart 3.14.0 and analyzer 14.7.0.
Both consumer workflows used Flutter 3.32.4, framework
`6fba2447e95c451518584c35e25f5433f14d888c`, engine
`8cd19e509d6bece8ccd74aef027c4ca947363095`, and Dart 3.8.1.
All three prepared package configurations report Pub generator version 3.8.1
and Flutter 3.32.4.

Both cases selected the same five of thirteen files, or 38.4615%, and executed
34 of 58 actual tests. These are the app-relative selected paths:

```text
test/unit/provider/favorites_provider_test.dart
test/unit/provider/network_info_provider_test.dart
test/unit/provider/receive_history_provider_test.dart
test/unit/util/api_route_builder_test.dart
test/unit/util/native/content_uri_helper_test.dart
```

Common and the zero-test plugin had empty selected groups and launched no
selected runner. Both complete commands still ran in every complete comparison.
The only `changed_files` entry in every plan was
`common/lib/api_route_builder.dart`; both `base` and `head` were the pinned
LocalSend endpoint. The mode was `selected` with the reason
`Tests transitively depend on the changed Dart sources.`

All times below are milliseconds. S means selected first, and C means complete
first. Selected workflow equals selector time plus selected runner time.

| Case | Pair | First | Selector | Selected runner | Selected workflow | Complete | Paired saving |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| Newline | 1 | S | 2395.646 | 3389.030 | 5784.676 | 5810.732 | 0.4484% |
| Newline | 2 | C | 1868.803 | 3712.307 | 5581.110 | 6386.768 | 12.6145% |
| Newline | 3 | S | 1975.194 | 3297.072 | 5272.266 | 5896.354 | 10.5843% |
| Regression | 1 | C | 1818.852 | 3199.280 | 5018.132 | 5646.350 | 11.1261% |
| Regression | 2 | S | 1977.880 | 3178.578 | 5156.458 | 5753.014 | 10.3695% |
| Regression | 3 | C | 1794.309 | 3197.313 | 4991.622 | 5660.745 | 11.8204% |

| Case | Median selector | Median selected workflow, range | Median complete, range | Median paired saving, range |
| --- | ---: | ---: | ---: | ---: |
| Newline | 1975.194 | 5581.110, 5272.266–5784.676 | 5896.354, 5810.732–6386.768 | 10.5843%, 0.4484–12.6145% |
| Regression | 1818.852 | 5018.132, 4991.622–5156.458 | 5660.745, 5646.350–5753.014 | 11.1261%, 10.3695–11.8204% |

Paired saving is `100 * (1 - selected_workflow_ms / complete_ms)` in each row.
The summary takes the median of those three percentages, not the ratio of the
two time medians. The first newline pair's 0.4484% gain is small enough that
ordinary timing variation matters. Three repeats describe local repeatability;
they do not establish statistical significance. The two cases exercise the same
file, so they do not increase the independent source-file sample beyond N = 1.

The unchanged baseline passed 50 app tests and eight common tests, with exit
codes 0 and 0. Each report had one start, one terminal done, and a successful
result. All 71 started tests, including 13 loading tests, finished exactly once.
No baseline error or skip appeared. Every paired complete report executed all
58 actual tests. Every selected report executed all 34 planned actual tests,
with no skips or incomplete loaders.

The independent complete regression reference took 5833.481 ms, executed all
58 actual tests, and exited 1 for app and 0 for common. It reported five failed
identities in `app:test/unit/util/api_route_builder_test.dart`:

```text
ApiRoute raw client urls register
ApiRoute server urls prepareUpload
ApiRoute server urls register
ApiRoute typed client urls prepareUpload
ApiRoute typed client urls register
```

Every selected and complete regression pair reported exactly these five
identities. Each report's five error events belonged to those same failed tests;
there were no unattributed errors, missing failures, or additional failures.
All newline reports passed. This is evidence for this injection and test
boundary, not a guarantee about other changes or runtime dependencies. Keep the
complete suite as the reference gate. This controlled example does not change
the separate runtime-dependency limitations in the Crystalball pilot, and it
does not estimate how often useful isolated changes occur in LocalSend history.

Setup costs stay separate from the paired comparison:

| Activity | Time |
| --- | ---: |
| Enforced app lock replay | 2205.147 ms |
| Enforced Rust-plugin lock replay | 551.661 ms |
| Enforced common lock replay | 468.259 ms |
| Selector compilation | 3684.844 ms |
| Unchanged complete baseline and warm-up | 11477.154 ms |
| Independent complete regression reference | 5833.481 ms |

The public Git clone completed before the harness preparation timer, so its
duration was not captured. An earlier setup attempt failed before any tests or
selection because `dart run` injected a newer `DART_ROOT`. The old Flutter
process then could not resolve its locked `_macros` SDK package. The direct
shell command passed with the same original source and locks. Raw
`failed-preparation.json`, `failed-pub-app.stdout`, and `failed-pub-app.stderr`
remain in the output directory, and the final result includes the failure note
and stderr. That attempt and the untimed diagnostic replay are not included in
the successful setup times above.

The benchmark clears exactly `DART_ROOT` and `FLUTTER_ROOT` with
`/usr/bin/env -u DART_ROOT -u FLUTTER_ROOT` before every consumer pub and test
command. Baseline, selected, reference, and paired complete tests all use that
same environment policy and absolute SDK executables. Exact wrapper commands
are recorded in the JSON. This script currently requires macOS or another POSIX
environment with `/usr/bin/env`, Git, and `shasum`.

The raw result is under ignored `build/bench/.localsend-source-study/results.json`,
with the `localsend_source` section prepared for the central [snapshot](results.json).
Each pair preserves plan stdout and stderr, raw JSON test stdout, runner stderr,
exit status, and process timing. `raw-sha256.txt` hashes those artifacts.
`package_config_validation` and `post_run_validation` record the independent
post-run checks. The consumer checkout is clean after both cases and all
three lockfiles retain their original bytes.

The operator added `machine`, `consumer_environment`,
`package_config_validation`, `preparation_failures`, `post_run_validation`, and
`raw-sha256.txt` after the harness finished. The script does not generate these
audit additions. `no_concurrent_experiment` is the operator's statement about
the granted measurement window, not an automated concurrency detector. A replay
produces the measured section without those optional audit additions.

The initial result contains complete lockfiles and measured source text as well
as these SHA-256 identities. A later review added consumer SDK phase guards to
the script; the initial measured script is retained in `input_contents`.

| Input | SHA-256 |
| --- | --- |
| Selector lock | `b8cbd29829ed332fab843601f50b17aafd3302ada32db46eb95e246f4605b741` |
| `bench/localsend_source.dart` | `512dce87b5daadde902d3221122a6dbe3d0796385bdf7ed461d48689958c1bcb` |
| Imported `bench/history.dart` | `1fb5c82e69eb02cb7e973a85763c62e04d03813fe7b8d1c39ca459b1792f3388` |
| Imported `bench/src/execution.dart` | `d4ed40e14c5a610fa5f68f92cd40a06d0d0d040404dd7bf1d3369943cef76f5b` |
| LocalSend `app/pubspec.lock` | `22a392f3b7159ee1b3ecd7bbef06729a471728d801b1d7b9f84d52b132734962` |
| LocalSend `common/pubspec.lock` | `f05c408f2158d26c798fba06ad3f0bd25ecdcc2d060fc68a3ed91bd7213d4dcb` |
| LocalSend `app/rust_builder/pubspec.lock` | `774a2105bbeaa12b759edae0fd82377b677922603ae306a079f65a40ca3304b0` |

## Reproduction

The reviewed SDK-guard version was independently repeated after the historical
study. It again passes the 58-test baseline, selects the same 5/13 files and
34/58 tests, and catches every independent-complete regression failure.
Its `localsend_source_replication` section preserves the new inputs and every
paired observation without replacing the original study.

| Case | Initial median paired saving | SDK-guard replication median, range |
| --- | ---: | ---: |
| Newline | 10.6% | 7.7%, 3.4–10.5% |
| Regression | 11.1% | 8.9%, 3.9–14.6% |

All twelve pairs across the two collections improve, but they still concern
one source file. This variation does not support a stable 11% guarantee.
The initial measured source is preserved in its `input_contents`; the
replication's input hashes match the reviewed harness. Preparation with SDK
3.32.4 followed by a measure request with 3.24.5 is rejected before any test
starts, with the prepared checkpoint byte-for-byte unchanged. The correct SDK
then completes the matrix. The operator retained that negative-check stderr
under `build/bench/localsend-wrong-sdk.log`.

Use Dart 3.14.0 for the selector and Flutter 3.32.4 with its Dart 3.8.1 for both
consumer workflows. Upstream endpoint CI specifies Flutter 3.32.8; this
experiment uses the same recorded 3.32.4 installation for both sides.
Use the exact selector lock from the published `localsend_source.selector_lockfile`
and `dart pub get --enforce-lockfile` before invoking the harness. The consumer
locks come from `localsend_source.lockfiles` or the LocalSend endpoint in
`history_initial_pilot` or `history_pilot` of the supplied snapshot. No fresh
resolution or override is used. An unpublished run's ignored `results.json` can
also supply these same inputs; the original machine path is not required.

```sh
dart bench/restore_selector_lock.dart localsend_source
dart pub get --enforce-lockfile
dart bench/localsend_source.dart --phase prepare \
  --output build/bench/.localsend-source-replay \
  --sdk-root /absolute/path/to/flutter-3.32.4 --locks bench/results.json
```

Preparation clones public source, restores and enforces all three consumer
locks, checks clean source and the complete inventory, records SDK/input hashes,
and compiles the selector. It launches no tests or selection. With an exclusive
measurement window, continue in the same checkout:

```sh
dart bench/localsend_source.dart --phase measure \
  --output build/bench/.localsend-source-replay \
  --sdk-root /absolute/path/to/flutter-3.32.4 --locks bench/results.json
```

The output is a standalone `localsend_source` section for central publication.
Raw reports, plans, stderr, per-process metadata, and exact inputs remain in the
hidden ignored output directory. The harness rejects changed selector source,
locks, selector SDK identity, consumer SDK root and identity, executable, or
harness inputs between preparation and measurement.
It does not modify the supplied snapshot or any original consumer checkout.
