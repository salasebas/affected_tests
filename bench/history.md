# Evaluate selection on consecutive commits

The [registered protocol](history-protocol.md) fixes the sample and outcomes.
[Project research](history-projects.md) records the actual application's setup
and rejected candidates. No comparable production-code commit in these windows
reaches 10% median savings: 0/11, from twelve attempts. An isolated LocalSend
source experiment does help, with medians of 7.7–11.1% across two collections
on the same file. Keep complete CI as the reference; neither result establishes
general speedups or runtime-dependency completeness.

The [results](#results-of-the-corrected-history-study) describe warmed execution,
not installation time or a population estimate for Flutter applications.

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

Use the recorded harness checkout for exact replay, rather than latest `main`.
In a disposable clone of the published study, preserve the archive and restore
the measured checkout before the commands above:

```sh
	cp bench/results.json /tmp/dart-affected-history-snapshot.json
	git checkout c67b96b
	cp /tmp/dart-affected-history-snapshot.json bench/results.json
```

The source revision there is `bd5eeac`; its measured harness inputs match the
recorded `input_contents`. Later benchmark validation fixes change the harness
fingerprint, so exact replay correctly refuses them as interchangeable inputs.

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

The current runner also supports a targeted follow-up inside a fixed window:

```sh
	dart bench/history.dart --sdk-root /path/to/sdks --project localsend --commit 13ba9b7008909531c4023b99f75c73b03ca42f4c --refresh-dependencies
```

The commit must belong to the named project's registered window. This remains
a partial study and cannot replace the complete twenty-attempt record.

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

## Results of the corrected history study

The registered run covers twenty consecutive commits, ten per project, with
selector source `bd5eeac0a6dd668413cffa7e30352249a6115551`. It ran on
2026-11-13 from 00:07:44 to 00:53:27 UTC on the recorded M5 Pro host. All 48
consumer lockfiles are byte-identical to the initial study. The selector uses
Dart 3.14.0 and analyzer 14.7.0; consumer SDK assignments remain unchanged.

Final review subsequently corrected a nested independent-package ownership
edge case and the Windows SDK launcher path. The new ownership regression was
observed failing before the fix; all 37 compiled-CLI cases and three history
checks then passed. Final compiled selection at both pinned endpoints matches
the recorded plans exactly. The timing tables still describe measured source
`bd5eeac`; they are not a new timing measurement of the later review patch.

**No comparable production-code commit reaches the registered 10% median
saving threshold: 0 of 11.** There are twelve production-code attempts; one
AppFlowy full baseline fails before comparison. Five of the eleven improve in
all three pairs, but their median improvements remain below 10%. These are
observations for two fixed convenience windows, not a population estimate or
proof of statistical significance.

| Project / production-code commits | Comparable / attempted | Median saving at least 10% | Positive in every pair | Full plans | Median paired saving |
| --- | ---: | ---: | ---: | ---: | ---: |
| AppFlowy Editor | 8/9 | 0/8 | 5/8 | 3/8 | +2.3% |
| LocalSend | 3/3 | 0/3 | 0/3 | 3/3 | -47.1% |

Across all changes, eighteen of twenty attempts have three comparable pairs,
for 54 pairs. None reaches 10% median savings. Nine LocalSend complete-workflow
comparisons regress by at least 10%, and thirteen comparable changes require
full plans. Their scope includes docs, SDK, native, and Rust changes. A full plan
runs the same test commands as the reference and adds selector cost; small
positive full-plan observations in AppFlowy are run variation, not test pruning.

| Project / all comparable commits | Comparable / attempted | Median selector, observed range | Median selected-file fraction, range | Median paired saving |
| --- | ---: | ---: | ---: | ---: |
| AppFlowy Editor | 9/10 | 310 ms, 290–596 ms | 92.75%, 92.23–100% | +2.0% |
| LocalSend | 9/10 | 1,889 ms, 1,768–1,977 ms | 100%, 100–100% | -47.5% |

The broad public exports in AppFlowy leave few files to remove. LocalSend's
whole commits require full execution: global or native inputs, deletions, and
an unmapped Dart source defeat pruning even though an isolated shared route
change can save time. The endpoint's full SDK-upgrade change takes a median
7.60 s including selection versus 5.71 s complete, with -30.9% median paired
saving. The isolated route experiment uses that same endpoint and SDK but only
changes one source file. Its result answers a different question.

The complete run retains two unsuccessful comparisons:

- AppFlowy `879305d` fails compilation with `file_picker 10.3.10` under its
  recorded dependency resolution, then reaches the baseline deadline. This is
  not evidence about selector speed. No application or dependency patch hides it.
- LocalSend `13ba9b7` returns a correct full plan including both rename paths.
  The benchmark's path guard expected only destinations and rejects that plan
  before any paired test runs. The raw stage remains `selection_failed`, with
  an `outcome_audit` identifying the harness error. It is not a selector failure
  and does not change the production-code denominator. The corrected guard and
  a targeted follow-up are separate from these eighteen observations.

The targeted rename follow-up passes its full baseline and all three pairs
after the guard uses NUL-delimited `git diff --no-renames --name-only` paths.
A regression test first observed the old guard omitting the renamed source,
then passed with both paths, including spaces. All three locks match the original
case. It returns a full plan and has paired savings of -50.6%, -50.1%, and -59.0%.
It adds no positive evidence to the primary result. Its separate
`history_rename_followup` section retains `complete: false` for the twenty-case
study and an operator-verified `followup_scope_complete` for this one case.
The original failed attempt remains unchanged.

Selector compilation takes 3.86 s. Public cloning takes 3.54 s for AppFlowy and
3.42 s for LocalSend. Each row also records dependency preparation and its full
baseline/warm-up separately. Those costs are excluded from the paired totals;
a fresh CI installation must budget them. No persistence cache is used, while
filesystem caches and the compiler may be warm.

The initial study is retained under `history_initial_pilot`: 9 comparable,
1 baseline failure, and 10 LocalSend parser failures. The corrected study is
under `history_pilot`, with the original failed stages preserved and audited.
All changed paths, selected files, individual timings, locks, and input contents
remain in the single published snapshot. Generate the per-commit table with
`history_summary.dart`; the table below rounds only for display.

| Project / commit | Production Dart | Plan / files | Median selector + tests | Median complete | Median paired saving |
| --- | --- | --- | ---: | ---: | ---: |
| Editor `b1e7853` | yes | full 193/193 | 31.84 s | 32.06 s | +1.2% |
| Editor `42c29bf` | yes | selected 178/193 | 30.47 s | 31.47 s | +4.1% |
| Editor `5f5d66a` | yes | selected 178/193 | 30.47 s | 32.67 s | +6.2% |
| Editor `d9a4a73` | no | full 193/193 | 32.06 s | 32.47 s | +0.6% |
| Editor `879305d` | yes | baseline failure | not comparable | not comparable | not comparable |
| Editor `955db55` | yes | full 193/193 | 31.41 s | 31.74 s | -0.1% |
| Editor `301d0fa` | yes | selected 178/193 | 30.47 s | 31.27 s | +2.6% |
| Editor `9bb1ca1` | yes | full 193/193 | 31.68 s | 31.20 s | -1.9% |
| Editor `99e7e1e` | yes | selected 179/193 | 30.92 s | 31.75 s | +2.0% |
| Editor `37521c2` | yes | selected 178/193 | 30.41 s | 33.00 s | +8.1% |
| LocalSend `b6db22f` | no | full 12/12 | 5.68 s | 3.85 s | -47.5% |
| LocalSend `ae27806` | yes | full 12/12 | 5.75 s | 3.79 s | -51.1% |
| LocalSend `0b332bd` | yes | full 13/13 | 5.68 s | 3.88 s | -47.1% |
| LocalSend `d7f73b9` | no | full 13/13 | 5.92 s | 4.05 s | -43.4% |
| LocalSend `13ba9b7` | no | harness path guard | not comparable | not comparable | not comparable |
| LocalSend `e605e78` | no | full 13/13 | 5.76 s | 3.92 s | -46.6% |
| LocalSend `5a7a15a` | no | full 13/13 | 5.78 s | 3.85 s | -50.4% |
| LocalSend `f57cae5` | no | full 13/13 | 5.77 s | 3.89 s | -51.5% |
| LocalSend `e4c9b0c` | no | full 13/13 | 5.80 s | 3.91 s | -48.6% |
| LocalSend `8ee9b1b` | yes | full 13/13 | 7.60 s | 5.71 s | -30.9% |

## Strategy decision

Retain complete execution as the CI gate for these consumers. Static selection
is useful as optional targeted feedback for isolated changes, with a measured
one-file benefit in LocalSend. These histories do not support a general 10%
source-change speedup claim or routine selection before every complete run.
The selector's own cost matters on the fast LocalSend unit suite.

The Crystalball-inspired map narrows two source cases, but it and the actual
static graph both omit a failing child-process example test. Learned negative
coverage cannot justify removing tests. Define runtime dependency ownership
and caller-owned full-run policy before more aggressive pruning. Further
performance work needs profiling and additional application histories; caching,
symbol pruning, and a production learned selector remain outside this change.
