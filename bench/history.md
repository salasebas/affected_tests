# Evaluate selection on consecutive commits

The [registered protocol](history-protocol.md) fixes the sample and outcomes.
[Project research](history-projects.md) records the actual application's setup
and rejected candidates. Results in this guide will describe warmed execution,
not installation time or a general estimate for all Flutter applications.

## Prepare the SDKs

Use the exact Dart version and selector lock from `history_pilot` in
[results.json](results.json). The history runner requires one SDK root containing:

```text
/path/to/sdks/
  3.24.5/bin/flutter
  3.32.4/bin/flutter
  3.38.5/bin/flutter
```

Directories may be symlinks to existing SDK installations. Keep them outside
tracked source or under an ignored hidden directory such as
`build/bench/.history-sdks/`. Record Flutter framework, engine, and Dart identities;
a directory name alone does not establish a matching SDK. Source and download
identities are in [project research](history-projects.md#sdks-and-dependency-replay)
and the [earlier pilot](consumer.md#reproduce-the-pilot).

## Run or replay the study

For a new dependency resolution:

```sh
	dart bench/history.dart --sdk-root /path/to/sdks --refresh-dependencies
```

The runner prints its results path to stdout and progress to stderr. It records
compatible published AppFlowy lock seeds and enforces LocalSend's tracked app
locks. Every resolved package lock is retained per revision. A fresh resolution
is a new measurement even if its package versions happen to agree.

For exact consumer-lock replay:

```sh
	dart bench/history.dart --sdk-root /path/to/sdks --replay bench/results.json
```

Restore the selector lock before replay:

```sh
	dart bench/restore_selector_lock.dart history_pilot
	dart pub get --enforce-lockfile
```

The runner refuses
changes in the measurement code, protocol, project definitions, selector lock,
Dart SDK, or selector revision. It compares stored complete input contents,
rather than trusting a Git revision for ignored or uncommitted files. Flutter
framework, engine, and Dart identities must also agree for every used version.
A newer harness or SDK requires a separate new measurement.

To resume an interrupted fresh measurement, retain the same dependency flag:

```sh
	dart bench/history.dart --sdk-root /path/to/sdks --refresh-dependencies --resume build/bench/.history-<timestamp>/results.json
```

A replay resume also requires its original `--replay` input. Missing or changed
mode fails before any outcome is changed. Completed outcomes, including real
preparation and baseline failures, are retained. A running partial commit is
restarted; its partial pairs are discarded. Do not edit checkpoints by hand.
`--project appflowy_editor` or `--project localsend` makes a partial investigation
whose `complete` flag remains false.

Generate the descriptive counts and per-commit medians with:

```sh
	dart bench/history_summary.dart build/bench/.history-<timestamp>/results.json
	dart bench/history_summary.dart bench/results.json history_initial_pilot
```

Only publish a reviewed complete run's `history_pilot` section into the single
`bench/results.json` archive. Preserve the other experiment sections. Raw
reports, clones, failed attempts, and checkpoints remain under ignored
`build/bench/`. Baseline failures and setup failures remain visible in the
published attempt denominator, with speedups conditional on comparable cases.

## Execution boundary

AppFlowy uses its complete root Flutter suite. LocalSend uses its complete app
Flutter and common Dart suites, sequentially, matching its CI test commands.
The Rust plugin is prepared for resolution but has no Dart test suite. This is
`select` plus those two commands, not the CLI's uniform workspace `run` command.
Native and Rust execution are outside the measurement. Their changed inputs
still require conservative full plans. Report all such outcomes.

The history runner times selection before each test pair. It alternates the
test-runner order, then adds selection and selected execution to obtain the
reported workflow cost. In complete-first pairs, the reference run sits between
those two components. This is a sum of measured component times, not one
uninterrupted stopwatch interval. Selection may warm shared filesystem caches
for either test command. The isolated LocalSend experiment instead includes
selection inside its alternating selected side. Both experiments warm the
compiler with a complete baseline; neither measures a fresh CI installation.

Each successful report must include one start, one successful done event,
terminal events for every started test, and exactly the requested test-file
inventory. Errors invalidate a passing report even when emitted late. Changed
paths are checked again after baseline execution so tests cannot silently
introduce additional non-ignored selector inputs. A four-minute test deadline
bounds the managed runner process; it is not a general descendant supervisor.

## Interrupted exploratory run

The first attempt, `build/bench/.history-1794524170734136/`, was deliberately
stopped after review found insufficient resume identity checks and missing
clone/compile costs. It contains one completed commit and a partial second
commit. It remains `complete: false` and is excluded from published timing
statistics. The committed harness restarts the entire fixed sample. Review
changes improve measurement integrity; they do not optimize production selection.

## Initial completed study and parser correction

The first complete study at `build/bench/.history-1794524795606979/` retains
all twenty attempts under `history_initial_pilot` in the published archive.
Nine AppFlowy commits are comparable and one fails its full baseline. All ten
LocalSend baselines pass, then selection exits 65 on a documentation warning
from `dart_mappable 4.3.0`. That prevents measuring the application workflow.

`SourceGraph` rejected any diagnostic returned by `parseString`, including
warnings. The published
[analyzer 14.7.0 source archive](https://pub.dev/api/archives/analyzer-14.7.0.tar.gz)
defines `docDirectiveUnknown` as `DiagnosticType.STATIC_WARNING` in
`lib/src/diagnostic/diagnostic.g.dart`. Its public
`DiagnosticCode.severity` API distinguishes errors from warnings. The fix uses
that API, also present in analyzer 8.1.1, and retains failure on malformed Dart.
The compiled-CLI regression reproduces exit 65 before the fix and selects the
expected dependent test after it.

The real input then exposes old `final` parameter syntax in `vector_math 2.1.4`
and generated LocalSend source. Analyzer accepts it with the declared package
language versions but rejects it with its latest language. Its public
`FeatureSet.latestLanguageVersion` contract explicitly recommends
`FeatureSet.fromEnableFlags2` when the source language version matters. The
correction uses `package_config` ownership and language metadata, canonicalizes
ownership paths, and preserves the prepared language of unrelated scoped files
absent from a consumer's resolution. URI resolution remains per consumer.
`pub_semver`, already an analyzer dependency, becomes a direct dependency for
the factory's `Version` input.

Three regressions fail before their corrections: documentation warnings,
package-language syntax, and separate package configurations missing unrelated
inventory. All 36 compiled-CLI cases and both history-report tests pass. Actual
LocalSend selection now succeeds on the original endpoint, with a full plan
because the upstream SDK upgrade changes `.fvmrc`.

The registered follow-up repeats the entire sample with the corrected selector;
it does not pool those timings with the initial study. A known child-process
failure remains outside both static and learned graphs. Parser compatibility
does not establish whole-suite failure recall.

## An isolated source edit is a different question

The [controlled LocalSend study](localsend-source.md) changes one shared route
source without changing manifests, SDK selection, or native inputs. It selects
five of thirteen files, executes 34 of 58 tests, and catches all five failures
from its independent complete regression reference. All six pairs save time,
with median paired savings of 10.6% for a newline and 11.1% for the regression.
The first newline pair saves only 0.4%. Selection itself takes 1.79–2.40 seconds.

This is one deliberately isolated source file. It demonstrates a case where
modularity permits a smaller execution and net savings, while the complete
history measures how often whole commits benefit. Do not pool its two edits
with historical commit counts or treat three timings as three independent
changes. Medians of paired percentages are not ratios of median times.
