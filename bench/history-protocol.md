# Consecutive-commit evaluation protocol

Registered before selecting or timing any commit in these windows on 2026-11-12.
The selector is merged revision `2cb9c897d41a7ebfd6eb8f8b22ac5a5ce43f9aff`.
Production selection and execution stay unchanged during the study.

## Sample

Use the last ten first-parent commits ending at AppFlowy Editor
`37521c205f8590c4e761582710c7f246ff837920`. This endpoint reuses the upstream
Flutter 3.38.5 environment from the earlier pilot. Include every commit, in
chronological order, and compare each whole change with its first parent.

The application is LocalSend at
`8ee9b1bd13f4864eaf2caeee77a59833a2af6906`, with its last ten first-parent
commits. Source and dependency preparation passed before freezing this endpoint;
no selection or suite execution had begun. The SDK amendment below specifies
the versions for this window; report the endpoint's upstream CI patch mismatch.
Measure the complete `app` Flutter suite and `common` Dart suite. Prepare the
declared Rust plugin's metadata, but do not invoke a runner there: it has no
in-process Dart tests. Rust, native builds, and integration tests are outside
this benchmark's execution boundary. All their changed paths remain selector
inputs. This measures `select` plus these commands, not the `run` subcommand.
Report rejected projects and setup limitations in `history-projects.md`.

Do not drop documentation, generated files, dependency changes, merge commits,
failed setups, failed baselines, or selector errors. Record these outcomes in
the denominator of attempted commits. Report speedups only for valid comparable
baselines, and state that smaller denominator separately. A production-code
commit changes a Dart file under a package's `lib/`, including local packages.
Commits may also change tests and metadata. Classify those combinations rather
than removing the non-code paths from the change.

## Measurement

Compile the selector once. Record its source, SDK, and exact lockfile. Keep the
consumer's original source and manifests. Record exact dependency lockfiles,
SDK identities, preparation time, restored analysis-only migration files, and
any setup failure. Initial dependency resolution may start from a previously
published compatible lockfile; record that seed. Replays enforce the recorded
lockfiles. Never add an override to make the application pass.

Run an independent complete baseline first. Require exit zero, a successful
terminal JSON event, completed tests, and the expected test-file inventory.
A failing or incomplete baseline is an outcome, not an optimization success.
Keep raw stdout and stderr under ignored `build/bench/`.

For each passing baseline, run three pairs of selected and complete execution.
Alternate order by pair and commit so neither workflow always receives the
warmer cache. Launch a new selector process in every pair. Include its process
startup, Git inspection, metadata, AST parsing, and graph traversal in selected
workflow time. Include runner startup and compilation in both test timers.
Exclude cloning, dependency setup, selector compilation, and baseline warm-up
from the paired comparison, and report those costs separately.

A full plan executes the complete command. A selected plan executes exactly its
test paths. An empty selected plan starts no test runner. Validate every report
against its expected test files and compare exit codes and failed identities.
Never time two experiments concurrently on this machine.

## Outcomes fixed before measurement

For each commit publish all three paired observations, selector time, selected
fraction, median workflow time, median complete time, and paired percentage
savings. Positive savings mean less wall time including selection.

The primary descriptive outcome is the number of comparable production-code
commits whose median paired savings reach 10%. Also report how many improve in
all three pairs, how many satisfy both conditions, how many regress by at least
10%, and how many require full plans. Give the same counts for all comparable
commits, plus per-project results and observed ranges. Three pairs measure local
repeatability; they do not establish statistical significance.

Do not turn this fixed convenience sample into a population estimate or claim
that adjacent commits are independent. Report preparation and baseline failures
with their exact commits. Repeated timing does not increase the number of
independent changes in the sample.

## Correctness and interpretation

Passing ordinary commits can compare cost and expose execution disagreement.
They cannot establish failure recall. Keep explicit regression injections and
the isolated Crystalball-inspired pilot separate from the history denominator.
Require an independent complete reference for each injected failure and report
every missed failure. Training, invalidation, and unsupported inputs count when
judging a runtime strategy.

Interpret broad selection through measured graph reach and test imports. Prefer
extra tests to an unjustified pruning claim. Decide whether the current approach
helps these projects before proposing production optimizations.

## Amendment before LocalSend measurement

On 2026-11-12, after the window freeze in `df64245` and before any LocalSend
selection or suite timing, source inspection found an SDK transition. Use
Flutter 3.24.5 for the first nine commits and cached 3.32.4 for the endpoint.
Flutter 3.32.4 pins `intl 0.20.2`, which cannot resolve the older manifests'
`intl ^0.19.0`. The endpoint's upstream CI uses 3.32.8. Installing 3.24.5
preserves the frozen commits without manifest changes. Both workflows use the
same SDK within each pair; cross-commit SDK differences are not selection gains.

## Correctness follow-up after the initial study

The complete initial study ended at 2026-11-12 23:49:55 UTC. All twenty
attempts are retained under `history_initial_pilot`, including ten LocalSend
selector errors. Its full baselines pass, but `dart_mappable 4.3.0` contains
`{@nodoc}`. Analyzer 14.7.0 reports that documentation directive as a static
warning; the selector incorrectly rejects every parser diagnostic.

Revision `1521578` filters parser diagnostics by error severity. Repeating the
real input then exposes legacy `final` parameters in `vector_math` and generated
application code. Analyzer's latest language rejects that syntax, while the
packages' declared versions accept it. Revisions `7fbdb53` and `bd5eeac` pass
the source owner's language version to the public `FeatureSet.fromEnableFlags2`
API, including canonical paths and scoped inventory absent from a consumer's
resolution. The corrected selector source revision is `bd5eeac`.

CLI regressions fail before each correction and pass after it. Malformed Dart
and features unavailable in a package's declared language still exit without a
plan. The primary-constructor fixture now declares the current language version
instead of incorrectly claiming Dart 3.8. No graph pruning, symbol analysis,
caching, or scheduling optimization is added.

Before timing the corrected selector, register a second complete twenty-commit
study with the same endpoints, SDK assignments, order, three pairs, and benefit
thresholds. Do not reuse initial timings or omit failed cases. Use the same
dependency preparation method and compare each recorded consumer lock against
the initial study. Any resolution difference must be reported as a changed
input rather than attributed to the selector fix. Publish this follow-up under
`history_pilot`; keep the initial study separate. Runtime child-process limits
from the Crystalball pilot still apply.
