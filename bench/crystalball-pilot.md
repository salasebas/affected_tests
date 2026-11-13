# Crystalball-inspired selection on a real Dart package

Research and measurements on 2026-11-12. Keep the conservative static graph as
Dart selection's default foundation. This pilot supports studying learned
ownership as optional feedback, but does not support production test removal.
It also exposes an existing static limitation: both strategies miss a failing
upstream test that runs Dart in a child process. Keep the complete suite as the
CI gate for this consumer.

This is a **Dart adaptation inspired by Crystalball**, not an execution of Ruby
Crystalball against Dart. It covers the seven test files of `http_parser` only.
It does not cover the rest of the `dart-lang/http` repository, Flutter, or an
application. This pilot adds no learned pruning to production. It measures the
parser-corrected static selector described in the [history study](history.md).

## What the inspected Crystalball source does

The source reference is [pluff/crystalball at
`1a8448e5e1fdc2c70b5defd0f722885cc8e5c952`](https://github.com/pluff/crystalball/tree/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952),
a 2020-10-30 revision identifying itself as version 0.7.0. These findings apply
to that source, not every fork or later version. Source was cloned and inspected;
no Ruby gem suite or Ruby performance comparison ran.

[MapGenerator](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/map_generator.rb)
registers RSpec suite hooks and wraps each example. Strategies append used files
to an [ExampleGroupMap](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/example_group_map.rb),
whose owner is `example.id` and whose metadata includes `example.file_path`.
[ExecutionMap](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/execution_map.rb)
stores each example ID against its unique used paths. Ownership starts at the
example level. The default [compactor](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/map_compactor/example_groups_data_compactor.rb)
moves shared dependencies into enclosing RSpec contexts. That can broaden a
prediction to a context instead of one example.

[CoverageStrategy](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/map_generator/coverage_strategy.rb)
compares `Coverage.peek_result` before and after each example. Its
[ExecutionDetector](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/map_generator/coverage_strategy/execution_detector.rb)
keeps files whose coverage arrays changed, then filters paths to the repository.
It therefore uses executed behavior rather than an import graph. The
[generator documentation](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/docs/map_generators.md)
recommends combining strategies. Inspected implementations also collect
[allocated object definitions](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/map_generator/allocated_objects_strategy.rb),
[described classes](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/map_generator/described_class_strategy.rb),
and [parsed constant interactions](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/map_generator/parser_strategy.rb).
Rails-specific strategies record
[compiled views](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/rails/map_generator/action_view_strategy.rb)
and [translation files](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/rails/map_generator/i18n_strategy.rb).
These broaden observations for particular frameworks. They are not evidence
that ordinary coverage sees every runtime dependency.

The generator records commit, commit timestamp, optional version, and map type.
[YAMLStorage](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/map_storage/yaml_storage.rb)
rejects inconsistent metadata when merging map files. The default generation
path compacts at suite completion; disabling compaction allows periodic dumps.
The inspected generator does not require all examples to pass before recording
their paths, or publish a successful complete-inventory marker. Those metadata
checks do not establish complete successful training.

The [standard prediction builder](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/rspec/standard_prediction_builder.rb)
combines modified execution paths with modified specs. The
[path detector](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/predictor/helpers/affected_example_groups_detector.rb)
selects an owner when a changed path occurs in its map. Modified specs also
select new or changed spec files without needing coverage. The
[predictor](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/predictor.rb)
uses a merge base for the configured diff and filters out absent spec paths.
The configured diff base is not automatically replaced by the map commit.
The inspected [SourceDiff](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/source_diff.rb)
filters formatting-only edits and explicitly leaves untracked changes unsupported.
Dart's existing NUL-delimited Git and conservative unknown-input rules must not
inherit those differences.

[PredictionBuilder](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/rspec/prediction_builder.rb)
checks map age. The default expiration period is one day. The
[runner](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/rspec/runner.rb)
warns on expiration and continues with the prediction. The inspected path does
not bind a map to the current SDK, dependency lock, environment, or complete
test inventory. An optional
[examples limit](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/rspec/prediction_pruning.rb)
can prune the prediction, with warnings. Neither behavior is an appropriate
safety fallback for `dart_affected`.

[PredictorEvaluator](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/predictor_evaluator.rb)
accepts actual failures, partitions predicted and unpredicted failures, and
reports prediction rate and selection scale. It needs an external actual-failure
reference. It does not discover omitted failures by running a prediction alone.
Its containment matching handles RSpec context IDs. This pilot uses exact
Dart suite-path and test-name identities instead. Independent complete runs are
the part of this design that exposes misses.

## A parent-trained map and an unchanged upstream commit

Training uses [`dart-lang/http` at
`c71cb6d164de518f1f6f3724539c24b0e3783440`](https://github.com/dart-lang/http/tree/c71cb6d164de518f1f6f3724539c24b0e3783440/pkgs/http_parser).
The package is `http_parser 4.1.3-wip`. This revision is the immediate parent of
[`55c39c9432b79705d865aa8157311bcb0a0d1438`](https://github.com/dart-lang/http/commit/55c39c9432b79705d865aa8157311bcb0a0d1438),
which fixes RFC 850 two-digit year parsing. Choosing that parent allows a genuine
held-out upstream change, rather than training on the changed code. The newer
`2bac218` checkout from [selection research](selection-research.md) was inspected
first but is not the training revision here.

The baseline discovers all seven original files with no appended selection.
It passes with exit 0, successful `done`, and 147 visible non-skipped test
completions. The target commit's complete run also passes, with 148 completions.
The target's source, test addition, and changelog are all preserved. There are
no consumer manifest changes, overrides, added tests, or dependency patches.
After the upstream comparison, the checkout returns to the training revision
for each isolated injected regression.

The collector follows the official
[coverage 1.16.0 VM-service workflow](https://github.com/dart-lang/tools/blob/coverage-v1.16.0/pkgs/coverage/README.md)
and its public `collect` API. Each owner gets a separate VM invocation with
exactly one test file, concurrency one, its own service port, and its own raw
coverage file. The collector scopes observations to `package:http_parser`.
Positive line hits become `lib/` file paths. Ownership is the explicit test-file
argument, not aggregate LCOV or a guessed isolate name. Runner and collector
process exits are awaited. A 60-second deadline kills and reaps those managed
processes; this is not a general descendant-process supervisor.

Report validation follows the
[test 1.33.0 JSON protocol](https://github.com/dart-lang/test/blob/test-v1.33.0/pkgs/test/doc/json_reporter.md).
It requires one start, one done, the exact expected suite paths and suite count,
terminal events for started tests, and execution or skipping for every file.
Errors count even after a test's completion. Training additionally requires
exit 0, success, no skipped files, valid coverage, collector exit 0, and no
collector loss diagnostic. All seven training rows satisfy those transport
checks in both completed runs. These checks cannot establish child-process
completeness. The resulting map is always `map_eligible: false`.

The frozen map predicts files whose positive sources overlap the changed paths,
and always includes changed test files. There is no retraining after a mutation.
Raw learned predictions deliberately remain diagnostic for unknown inputs.
The upstream change sets `unknown_input_requires_fallback: true` because it
includes `CHANGELOG.md`. Respecting the existing safety contract requires a full
run there, regardless of the raw learned prediction's passing result.

## Failure comparison

Every expected failure comes from an existing upstream assertion. The unchanged
complete baseline passes those assertions before mutation. The mutations are
recorded as exact patches and restored after execution. The requirement is to
find the complete run's failed identities, not merely produce exit 1.

| Change | Raw learned files | Actual static plan | Complete failed identities | Learned misses | Static misses |
| --- | ---: | --- | ---: | ---: | ---: |
| Upstream RFC 850 commit, including changelog and test | 1/7 | full, 7/7 | 0 | 0 | 0 |
| Remove `MediaType` type lowercasing | 1/7 | selected, 5/7 | 1 | 0 | 0 |
| Remove case-insensitive key canonicalization | 3/7 | selected, 5/7 | 6 | 0 | 0 |
| Change Tuesday's formatted abbreviation to `Txx` | 1/7 | selected, 5/7 | 2 | **1** | **1** |

The media mutation fails
`test/media_type_test.dart::parse lower-cases type and subtype`. The
canonicalizer mutation fails two authentication parameter-normalization cases,
three case-insensitive-map cases, and the media-type parameter-key case. Both
candidates match every failed identity for those two regressions. There are no
extra candidate failures in any case.

The date mutation produces these complete-run failures:

```text
	test/example_test.dart::validate example
	test/http_date_test.dart::format many values with 9
```

Both selected runs produce only the second identity. All three processes exit
1 and finish their reports. Comparing exit codes alone would hide the miss.
The real upstream
[`example_test.dart`](https://github.com/dart-lang/http/blob/c71cb6d164de518f1f6f3724539c24b0e3783440/pkgs/http_parser/test/example_test.dart)
uses `Process.runSync` to execute
[`example/example.dart`](https://github.com/dart-lang/http/blob/c71cb6d164de518f1f6f3724539c24b0e3783440/pkgs/http_parser/example/example.dart),
then checks its output. That child calls `formatHttpDate`. Its parent test
imports `dart:io` and `package:test`, with no static directive leading to the
example or date source. The compiled selector's actual 5-file plan excludes it.
The learned map also lacks its date dependency because collection attaches to
the parent VM. This is a genuine existing static runtime-child-process boundary
as well as a coverage boundary. No production fix is included.

The exact-lock replay independently reproduces the missing identity with a
fresh clone, compiled selector, complete baseline, and newly collected map.
The raw selected and complete logs are retained under the replay directory:

```text
	build/bench/.crystalball-1794528076211372/
	  results.json
	  24-date-weekday-format-learned/test.stdout
	  25-date-weekday-format-static/test.stdout
	  26-date-weekday-format-reference/test.stdout
```

Each directory also has `run.json` and `test.stderr`. `results.json` preserves
the static plan, parent-trained ownership map, complete lockfiles, exact patch,
commands, exit codes, failed identities, and content hashes. Each training
command retains its own `coverage.json` and collector streams. The first
complete run is under `build/bench/.crystalball-1794528025218755/`.
Both final runs end with `complete: true` and `consumer_restored: true`. Their
recorded input hashes match the checked-in launcher and experiment templates. That means
the experiment completed, including the expected observed misses. It does not
mean selection is safe.

Training also yields a useful caution about precision. All seven owners have
hits in the chunked-coding implementation, including `example_test.dart`, which
has no date hits. These are real invocation-level observations, not evidence
that each test body calls chunked coding. The runner's dependencies resolve
`http_parser` to this checkout. For example,
[Shelf 1.4.3's source archive](https://pub.dev/api/archives/shelf-1.4.3.tar.gz)
imports the package in `shelf_io.dart` and uses its encoder and decoder.
Runner activity is a plausible source of these shared hits; the pilot does not
separate its call stacks. A learned map need not be narrow for every module,
and a nonempty successful row can still omit a required child dependency.

The earlier [synthetic coverage experiment](coverage.md) already demonstrated
child-process, runtime-input, and unexecuted-branch gaps. Those controls were not
repeated as new proof. This pilot adds a public consumer, a real held-out commit,
and direct evidence that the same existing test escapes both actual strategies.

## Costs and their limits

Measurements use Dart 3.14.0 on Apple M5 Pro, macOS 26.7.3 ARM64. The selector
source is parser-corrected `bd5eeac0a6dd668413cffa7e30352249a6115551`, compiled with
analyzer 14.7.0. The consumer resolves test 1.33.0, test_core 0.6.21,
test_api 0.7.15, and coverage 1.16.0. The collector package pins coverage 1.16.0.
The full hosted resolution and archive hashes are in the three checked-in
[lock snapshots](crystalball/locks/).

| Lock | SHA-256 |
| --- | --- |
| Consumer | `aaf39e97a89b8d8333876936bb0097e410475a23fa5fed7ac8db9e50a85acd8a` |
| Collector package | `ff9da2469f76010eb1493ce8ba519f6f02881084eb7c8139e9a9842f6a852ebf` |
| Selector | `b8cbd29829ed332fab843601f50b17aafd3302ada32db46eb95e246f4605b741` |

These are single sequential observations from the replay, not stable timing
estimates. There were no competing test or coverage runs during the granted
measurement window. Other agent preparation and source checks shared the
machine. CPU isolation was not enforced, so contention remains possible.
Caches are warm and order is fixed. Mutation commands run learned, static, then complete. The
upstream target runs complete first. The two complete experiment runs are a
reproduction check, not enough samples for a performance claim.

| Case | Cold static selector process | Raw learned execution | Static execution | Independent complete execution |
| --- | ---: | ---: | ---: | ---: |
| Upstream RFC 850 | 349 ms | 547 ms | 1,523 ms | 1,861 ms |
| Media normalization | 150 ms | 915 ms | 1,091 ms | 1,521 ms |
| Case-insensitive keys | 148 ms | 1,126 ms | 1,013 ms | 1,463 ms |
| Date formatting, both candidates miss a failure | 153 ms | 918 ms | 1,033 ms | 1,466 ms |

Static workflow cost includes selector plus execution. Learned execution excludes
training and is not a complete reusable-selection workflow measurement. Its
in-memory overlap lookup takes 0.01–0.07 ms; change discovery is shared with the
static-plan command. Map loading, validation, transfer, refresh scheduling,
process-tree instrumentation, and a standalone learned selector are unmeasured.
Do not compare lookup time with a full static process as if they did equal work.

Preparation, including clone, resolution, collector compilation, selector
compilation, and analysis, takes 8.39 s. The independent initial complete
baseline takes 3.69 s. Ordinary per-file runs total 4.11 s; per-file coverage
training totals 5.13 s, an added 1.02 s in these pairs. Training also pays for
seven separate runner startups. Its 5.13 s is separate from the complete
baseline and every targeted execution. Collection and teardown after the report
add 148–165 ms per training invocation. Collector lifetime overlaps execution
and is not additional CPU time. No CI training amortization or stable break-even
point was measured. The date row's shorter times are not a valid benefit because
both candidates miss a required failure.

## Reproduction and retained failures

This pilot requires macOS because it records hardware with `sysctl`. From this
repository, with Git, network access, and the recorded Dart SDK:

```sh
	dart bench/crystalball_pilot.dart
	dart bench/crystalball_pilot.dart --replay=build/bench/.crystalball-1794528025218755/results.json
```

The first command uses the checked-in locks. Replay uses complete locks from a
prior result. Every resolution uses `--enforce-lockfile`. A missing dependency
or source revision stops setup instead of replacing it. The launcher writes a
fresh ignored `build/bench/.crystalball-<timestamp>/` directory and reports its
path. Routine artifacts remain there; `bench/results.json` is untouched. Tests
and manifests remain upstream originals except for the three recorded temporary
source mutations. The launcher prepares this worktree's ignored selector lock
and package configuration before compilation.

The actual commands inside each consumer include:

```sh
	dart run test --reporter=json --concurrency=1
	dart run test --reporter=json --concurrency=1 test/media_type_test.dart
	dart run --pause-isolates-on-exit --disable-service-auth-codes --enable-vm-service=0 test --reporter=json --concurrency=1 test/media_type_test.dart
	/path/to/output/selector select --base c71cb6d164de518f1f6f3724539c24b0e3783440 --root /path/to/output/http/pkgs/http_parser
```

The collector command uses its compiled executable, the discovered service URI,
and separate coverage and timing output paths. Every argument list is preserved
in `run.json`; setup commands and compiler output are in `setup.log`.

The first attempted experiment,
`build/bench/.crystalball-1794523661175563/`, rejects a passing baseline because
its report parser resolves relative suite paths against the collector package's
working directory. No training follows that rejection. The parser now resolves
those paths against the consumer directory and requires the exact inventory.
The rejected logs and `complete: false` record remain as evidence. Earlier
exploratory runs at `1794523684259758` and `1794523763324990` used different
launcher or template bytes and are excluded from the table. Review then added
a clean-selector guard, changed cloning from authenticated `gh` to public Git,
and recorded the selector source revision separately from the benchmark branch.
The earlier pair at `1794524661676440` and `1794524721886513` used the
original selector. After the history study exposed parser compatibility bugs,
the two final runs named above repeat the pilot with the corrected selector
and its updated direct-dependency lock. Their final input bytes agree and both
pass validation. The observed child-process miss remains unchanged. An
intermediate Git-clone argument error at `1794524654869884` failed during setup,
before any tests; its incomplete artifact is retained. A formatter initially warned that the
collector package lacked the parent's lints dependency; formatting still
completed. The final launcher analysis reports `No issues found!`, and the
launcher's format check passes. The replay's collector-package analysis also
reports `No issues found!`.

## Decision before production optimization

Keep the static graph and its conservative full or error outcomes. The learned
map gives narrower feedback for two tested source shapes, but its negative
observations cannot justify removing tests. The real child-process miss means
this consumer also needs complete execution when judging the current static
selector. A supported runtime-dependency contract or caller-owned full-run
policy needs separate design before selection can protect this suite completely.

A next empirical study can run learned selection in shadow mode against complete
CI, with explicit process ownership and unknown-input fallback. It needs more
ordinary revisions and repeated end-to-end measurements before an adoption
claim. For now, optimize neither production strategy on the assumption that
this small passing sample proves safety or that fewer files guarantee a gain.
