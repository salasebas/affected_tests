# Validate v1 on ordinary AppFlowy Editor changes

This pilot checks five complete upstream commits from AppFlowy Editor's public
history. It preserves each commit's source, tests, manifests, and other changes.
It also injects one separate regression. The controlled benchmark in
[README.md](README.md) remains a different experiment.

## Reproduce the pilot

Use Dart 3.14.0 for the published selector measurement. The script supports Dart
3.8 or later, but another SDK or dependency resolution is a new measurement.
Install Flutter 3.22.0, 3.32.4, and 3.38.5 under one directory, with this structure:

```text
/path/to/sdks/
├── 3.22.0/bin/flutter
├── 3.32.4/bin/flutter
└── 3.38.5/bin/flutter
```

These versions match the upstream test workflows for the
[test-only revision](https://github.com/AppFlowy-IO/appflowy-editor/blob/8babced290098910d080b6183dc5a561456476eb/.github/workflows/test.yml),
[2025 source revisions](https://github.com/AppFlowy-IO/appflowy-editor/blob/de34eee2816603af5400a52eed602919c0135944/.github/workflows/test.yml),
and [2026 source revisions](https://github.com/AppFlowy-IO/appflowy-editor/blob/37521c205f8590c4e761582710c7f246ff837920/.github/workflows/test.yml). On
Windows, the executable is `bin/flutter.bat`. The script checks framework and
Dart identities through `flutter --version --machine`. An existing SDK manager's
version directory can be used as `--sdk-root` if it has this structure.

Public SDK archives are listed in the [Flutter SDK archive](https://docs.flutter.dev/install/archive).
The measured macOS ARM64 installations came from these archives:

| Flutter | Archive | SHA-256 |
| --- | --- | --- |
| 3.22.0 | [macOS ARM64](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_3.22.0-stable.zip) | `efa17ae1415387091867f34e268c1d1aaa71ffd8754fea088e8d956a398dbff1` |
| 3.32.4 | [macOS ARM64](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_3.32.4-stable.zip) | `599624a916ce5ff0c583e02bad29dc5f38bf35f2210009a4ef6338cc22cb1f2f` |
| 3.38.5 | [macOS ARM64](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_3.38.5-stable.zip) | `edbbb62fc35223df318d4b41c5962483e020d91fd6ad2f6e0a8f4d0a41577646` |

Extract each archive, rename its top-level `flutter` directory to the version,
and place it below the SDK root. Keep downloads and SDKs outside tracked source,
for example under ignored `build/bench/.sdks/`. A hidden directory also keeps
repository formatters from traversing SDK source. SDK installation is a separate
one-time cost and is not included in the test timings.

From this repository:

```sh
dart bench/restore_selector_lock.dart
dart pub get --enforce-lockfile
mkdir -p build/bench
dart run bench/consumer.dart --sdk-root /absolute/path/to/sdks > build/bench/consumer-results.json
```

The first command restores this checkout's ignored `pubspec.lock` from the
published snapshot. Each consumer checkout also replays its root and example
lockfiles, because dependency setup also resolves the example application.
Pub's [`--enforce-lockfile`](https://dart.dev/tools/pub/cmd/pub-get#enforce-lockfile)
checks the exact resolution and hosted-package hashes. A missing package or Git
commit stops reproduction. It does not silently resolve a replacement.

Progress goes to stderr. After startup and each completed comparison,
`build/bench/consumer-progress.json` preserves an incomplete checkpoint. Only a
successful full run marks it complete. Do not publish an incomplete checkpoint.

The JSON contains the existing controlled measurements
and a new `consumer_pilot` section. After reviewing a complete run, publish that
one combined snapshot as `bench/results.json`. There is no second checked-in
results archive. Record a run's SDK, dependency, and Git revisions when comparing
it with another run. Use `--refresh-dependencies` only when intentionally
publishing a fresh resolution; that changes the consumer's dependency inputs.

The Flutter 3.38.5 root locks select `image 4.5.4`. Fresh resolution selected
`image 4.11.0` with `archive 4.0.9`, which failed compilation because
`ZLibDecoder.decodeLazy` was missing. The package's
[changelog](https://pub.dev/packages/image/changelog#4111) documents a later
archive-constraint correction. The published locks satisfy the original
manifests. No additional override files or application patches are present
during measurement. A fresh
resolution can encounter this upstream problem again; keep the published locks
when reproducing this run.

The two affected root locks were prepared with a temporary `image: 4.5.4`
dependency override, then resolved again after removing that override. Lockfile
enforcement against the original manifests passed before measuring tests.

To investigate a single case:

```sh
dart run bench/consumer.dart --sdk-root /absolute/path/to/sdks --case test-only
```

Partial runs have `consumer_pilot.complete: false` and do not satisfy this pilot.

## The five changes

All selected commits are ancestors of the original benchmark's pinned AppFlowy
Editor revision `01eccc6ee36bd07698bd80915289fe7070478cd2`. Each case checks out
its own exact commit and uses that commit's immediate parent as `--base`.

| Case | Upstream commit | Flutter | Why it is included |
| --- | --- | --- | --- |
| Isolated source | [`de34eee`](https://github.com/AppFlowy-IO/appflowy-editor/commit/de34eee2816603af5400a52eed602919c0135944) | 3.32.4 | Correct font-family combination in one production Dart file. |
| Shared helper | [`387a90c`](https://github.com/AppFlowy-IO/appflowy-editor/commit/387a90ce39b095c80b9158ed59a4b1760b4a6597) | 3.32.4 | Add a context-menu builder, changing a shared test helper and four production files. |
| Tests only | [`8babced`](https://github.com/AppFlowy-IO/appflowy-editor/commit/8babced290098910d080b6183dc5a561456476eb) | 3.22.0 | Refactor HTML tests by extracting sample data into a Dart helper. |
| Global input | [`955db55`](https://github.com/AppFlowy-IO/appflowy-editor/commit/955db55b8ad94339f23257534c60278ee24f1d19) | 3.38.5 | Update file-picker dependencies, source, and example native configuration. |
| Widely shared source | [`37521c2`](https://github.com/AppFlowy-IO/appflowy-editor/commit/37521c205f8590c4e761582710c7f246ff837920) | 3.38.5 | Change public exports, EditorState, UndoManager, and tests to support multi-step redo. |

The test-only case is older because it is the test-only commit found in the
inspected 180-commit history. These cases were selected for their change shapes,
not randomly, and they do not estimate the frequency of useful selection across
all AppFlowy work.

## Method

- Compile the current selector once and record its commit. Refuse uncommitted selector changes.
- Fetch each public commit and its parent into a disposable checkout. Resolve dependencies with that revision's upstream CI SDK. Restore only the two tracked analysis configuration files after dependency setup, then reject a dirty working tree.
- Record checkout and dependency preparation time separately, along with every package version, resolved Git dependency commit, and complete lockfile. The initial measurement resolves public dependencies; subsequent runs replay the published locks.
- Run the unchanged complete suite first as a baseline and compiler warm-up. A failing baseline stops the pilot rather than becoming a successful comparison.
- Cold-build one selection plan against the pinned parent, checking the resolved head and merge base. Run selected tests, then a separate complete run, with the same `flutter test --no-pub --reporter json` options.
- For a full plan, run the complete command without appended paths. The pilot explicitly measures full execution; it does not change the CLI's opt-in rule.
- Compare exit codes and failed test identities. The reported selected-workflow time is selector time plus targeted execution time, measured separately. Preparation and baseline warm-up are excluded from that comparison and remain visible in the JSON.
- On the wide-source revision, change `PathExtensions.next` from incrementing the last path component by one to incrementing by two. Require both selected and complete runs to fail on the same test identities.

The regression reuses the wide-source checkout and its passing baseline. Its
preparation and baseline fields identify that shared setup; they are not a
second preparation measurement.

Each comparison uses one pair of runs after warm-up, with selected first. Cache
and execution-order effects remain possible. Compare times within a case;
different revisions and SDK versions prevent a controlled comparison across
cases. This tests file-level dependency selection, not all possible regressions.
The selector timer includes process startup, Git queries, metadata, discovery,
parsing, and traversal together. It does not profile those stages separately.

## Results and recommendation

Measured on 2026-11-12, Apple M5 Pro, macOS 26.7.3. The selector used Dart 3.14.0,
analyzer 14.7.0, and source commit
[`c5a74ba`](https://github.com/salasebas/dart_affected/commit/c5a74ba072256152aa6d7132f453088b47d321c4).
There is one paired observation per ordinary change. The published
`consumer_pilot` section in [results.json](results.json) records exact versions,
changed paths, plans, locks, and failures.

| Case | Mode / files | Selector | Executed tests | Selector + tests | Complete suite |
| --- | --- | ---: | ---: | ---: | ---: |
| Isolated source | selected, 178/192 | 1,844 ms | 66.0 s | 67.9 s | 60.7 s |
| Shared helper | selected, 177/192 | 371 ms | 51.3 s | 51.7 s | 62.1 s |
| Tests only | selected, 1/187 | 341 ms | 2.5 s | 2.9 s | 34.0 s |
| Global input | full, 193/193 | 417 ms | 36.3 s | 36.7 s | 36.4 s |
| Widely shared source | selected, 178/193 | 302 ms | 33.2 s | 33.5 s | 32.7 s |

![Complete suite versus selector plus executed tests for the five ordinary changes](consumer-times.png)

Regenerate the plot with `uv run bench/plot_consumer.py`. Python and Matplotlib
are optional plotting tools; the pilot itself runs with Dart and Flutter.

The global-input reason is `Global input or path outside supported lib/ and
test/ Dart sources: example/lib/home_page.dart.` The whole upstream change also
includes manifests and native configuration. A full plan runs all tests in both
columns; the selector adds work without reducing the suite. Selected plans
report `Tests transitively depend on the changed Dart sources.`

Checkout and dependency setup, plus the first complete baseline, were measured
separately:

| Case | Checkout + dependencies | Baseline and warm-up |
| --- | ---: | ---: |
| Isolated source | 7.9 s | 96.3 s |
| Shared helper | 5.8 s | 72.2 s |
| Tests only | 8.3 s | 43.5 s |
| Global input | 5.6 s | 47.5 s |
| Widely shared source | 5.2 s | 42.1 s |

Shared selector compilation and SDK identity checks took 5.5 s. Those costs,
SDK installation, per-case preparation, and the validation baseline are excluded
from the selector-plus-tests column. A fresh CI job needs to budget its own
setup; this is a warmed execution comparison.

All five original baselines, targeted executions, and independent complete
executions passed with exit status 0. The injected `PathExtensions.next`
regression produced the same 15 failed test identities across 10 files, with
exit status 1 in both runs. It selected 178/193 files and took 35.7 s including
selection, versus 33.7 s for the complete run. Every failure identity is in the
JSON, including the existing path-getter test.
The selected files equal the upstream wide-source change's selection. This
regression does not isolate graph reach from `path.dart`; the independent
complete run shows that no additional failing test lies outside that selection.

**Recommendation: retain the complete suite as AppFlowy Editor's CI gate.** Use
v1 for optional targeted feedback, especially test-only edits, while keeping
complete execution as the reference. The test-only observation reduced 34.0 s to
2.9 s including selection. Source changes still selected more than 92% of test
files, and their total timings went in both directions. This bounded sample
does not establish a repeatable source-change speedup.

There was no observed missed failure in the injected case. That supports the
tested behavior, while the broad selection and single observations limit an
adoption claim. The pilot adds validation evidence without changing the
selector's default policy.

## What the sample can establish

At the isolated-source revision, 162 of 192 test files directly import
[`appflowy_editor.dart`](https://github.com/AppFlowy-IO/appflowy-editor/blob/de34eee2816603af5400a52eed602919c0135944/lib/appflowy_editor.dart).
That public entry point exports core, editor, and extension modules. A
file-level graph follows every export, so a narrow implementation change can
reach most tests through that entry point or a shared helper. Caching the same
graph would preserve that reach.

The pilot covers the editor package's in-process unit and widget tests.
Application builds, native integration tests, workspaces, local packages, and
runtime file access need separate evidence. Matching the one injected regression
checks a known failure; it cannot establish that every possible regression will
be selected.

## Follow-up decisions

Ordinary selector observations ranged from 302 to 1,844 ms. Executing the
selected source-change tests took 33.2 to 66.0 s. Measure those tests' duration
and concurrency before choosing an execution optimization. These totals do not
identify a parsing bottleneck or demonstrate that sharding will help.
Executing tests accounts for at least 97% of each selected source-change
workflow. Execution is the observed bottleneck; per-file durations are still
needed to decide whether grouping would help.

| Issue | What this pilot supports |
| --- | --- |
| [#2: directive cache](https://github.com/salasebas/dart_affected/issues/2) | Profile the selector's stages before adding a cache. Its total elapsed cost bounds the available saving; caching preserves the same broad graph reach. |
| [#3: workspaces and local packages](https://github.com/salasebas/dart_affected/issues/3) | This single-root package does not measure that boundary. Prioritize it when a real consumer is blocked by local package dependencies. |
| [#4: per-file runtime evidence](https://github.com/salasebas/dart_affected/issues/4) | Keep it optional. Broad static selection motivates an experiment, but this pilot supplies no coverage attribution or safe-pruning evidence. |
| [#5: duration-based groups](https://github.com/salasebas/dart_affected/issues/5) | Measure per-file durations and existing runner concurrency first. Whole-run times cannot show whether extra groups will improve balance after worker preparation costs. |
| [#6: publishing and Action](https://github.com/salasebas/dart_affected/issues/6) | Distribution can make adoption easier. The timing experiment does not establish a performance benefit from packaging. |
