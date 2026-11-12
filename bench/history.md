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

Restore `history_pilot.selector_lockfile` to this checkout's ignored
`pubspec.lock` and run `dart pub get --enforce-lockfile` first. The runner refuses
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
