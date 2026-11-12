# Coverage attribution experiment

**No-go for runtime evidence that removes tests from the static selection.**
Per-file process isolation attributed the exercised Dart calls, including
same-VM isolates, but omitted production calls in a child process. Coverage-only
selection missed three injected failures. This experiment leaves the default
selector, its graph, and its conservative fallbacks unchanged.

## Reproduction and evidence

From the repository root, with Git and Dart 3.14.0 on macOS or Linux:

```sh
	dart bench/coverage.dart
	dart bench/coverage.dart --replay=bench/results.json
```

The launcher prints its output directory. Each run creates a fresh disposable
package under ignored `build/bench/.coverage-<run>/`. Dart fixtures and helpers
are `.dart.txt` templates, so repository analysis and formatting do not process
them. Preparation resolves dependencies with `dart pub get`, compiles the
collector, and analyzes the disposable package. Network access is needed on a
cache miss. The root manifest and package resolution stay unchanged.

The fixture pins coverage 1.16.0 and test 1.31.1. `results.json` retains the entire
lockfile, SDK identity, repository revision, input SHA-256 values, commands,
exit statuses, selected paths, failure identities, and timings. Replay restores
that lockfile and uses `--enforce-lockfile`, following
[Pub's lockfile verification](https://dart.dev/tools/pub/cmd/pub-get#enforce-lockfile).
It reruns the experiment, without loading an old map. Compare input hashes and
SDK identities before comparing runs. Each command directory retains test logs,
collector logs, raw coverage JSON, and its parsed result.

Measured on 2026-11-12, Apple M5 Pro, macOS 26.7.3, Dart 3.14.0. The complete
run is preserved under `coverage_experiment` in [results.json](results.json), at
repository revision `4d272d2ea727b8ce39bcad990b29a5cdc972518f`.
Routine artifacts remain ignored. The fixture has five test files and eight
test cases. These deliberately small controls establish the
attribution boundary, not usefulness on a consumer application or Flutter.
The exact-lockfile replay also completed. It retained identical input hashes,
SDK, lockfile, attribution maps, and independent failure identities.

## Attribution method and supported observations

The runner follows the official
[package:coverage VM workflow](https://github.com/dart-lang/tools/blob/coverage-v1.16.0/pkgs/coverage/README.md).
For each test file, it starts a fresh `dart run` VM with
`--pause-isolates-on-exit --disable-service-auth-codes --enable-vm-service=0`.
A separate compiled collector attaches immediately and calls the public
[`collect` API](https://github.com/dart-lang/tools/blob/coverage-v1.16.0/pkgs/coverage/lib/src/collect.dart)
with resume and wait-paused enabled. It collects every isolate in that VM,
scoped to the fixture package. Positive line hits become package-relative
`lib/` paths. File ownership comes from the single test-file argument to that
VM, not from merged LCOV or guessed isolate names.

The fixture's marker functions define the expected calls before collection.
Both ordinary tests import one public barrel. Alpha must execute only alpha
and shared markers; beta must execute only beta and shared markers. The isolate
test must execute the spawn marker and the separate URI worker's marker. Exact
path-set checks reject missing calls and contamination from another file.
These are end-to-end experiments using real test processes; there are no tests
of the runner's internal implementation.

| Test file | Expected executed production files | Observed serial and concurrent |
| --- | --- | --- |
| `alpha_test.dart` | `alpha.dart`, `shared.dart` | Exact match |
| `beta_test.dart` | `beta.dart`, `shared.dart` | Exact match |
| `isolate_test.dart` | `spawn_leaf.dart`, `uri_leaf.dart`, `worker.dart` | Exact match |
| `process_test.dart` | `child.dart`, `process_leaf.dart` | Both missing |
| `asset_test.dart` | No Dart production call; reads `config/value.txt` | Empty Dart map |

Serial collection and collection with two concurrent per-file VMs produced the
same path sets. Each test VM has runner concurrency one, a distinct service port,
and separate output files. The complete reference suite uses concurrency two
and test-directory discovery, without appending the selected paths. Discovery
must also equal the declared fixture inventory. The original complete baseline
must pass before any attribution or mutation is accepted.

The isolate control exercises `Isolate.run` and a naturally exiting
`Isolate.spawnUri` worker, including an exit notification. The latter creates a
[separate isolate group](https://api.dart.dev/dart-isolate/Isolate/spawnUri.html).
The collector follows groups through pause-on-exit, as implemented by its
[isolate lifecycle listener](https://github.com/dart-lang/tools/blob/coverage-v1.16.0/pkgs/coverage/lib/src/isolate_paused_listener.dart).
The explicit `Isolate.kill` probe also retained its marker in this SDK. These
observations do not establish coverage for every isolate lifecycle or embedder.

An ordinary child launched with `Process.run` has another VM and no inherited
service connection. Its assertions passed, but neither child production file
appeared in parent coverage. This is a demonstrated attribution failure, even
though the parent collector and JSON reporter both completed successfully.
The experiment cannot automatically discover and instrument arbitrary process
trees. Such tests remain outside its supported attribution boundary.

Flutter is unmeasured here. Flutter's
[coverage collector](https://github.com/flutter/flutter/blob/master/packages/flutter_tools/lib/src/test/coverage_collector.dart)
merges process hit maps into `_globalHitmap`. Its aggregate LCOV does not assign
production files to test files. A Flutter implementation needs its own per-file
ownership and process-lifecycle demonstration.

## Failed and incomplete runs

The runner reads both process streams and awaits test and collector exits.
Collection starts while tests run, so an exiting URI isolate can pause, be
collected, resume, and deliver its exit notification without deadlocking its
parent. The normal deadline is 30 seconds. The hang probe uses three seconds.
On a deadline, the runner kills and reaps its test and collector processes.
After a premature test exit, it gives the collector at most two seconds before
reaping it. Interrupts stop further work and kill managed processes. This is a
bounded fixture runner, not a supervisor for detached descendants.

| Probe | Observed result | Evidence policy |
| --- | --- | --- |
| Assertion failure after a production call | Exit 1; marker retained | Diagnostics only; no successful training row |
| All tests skipped | Exit 0; no marker | Reject training row |
| Abrupt VM `exit(7)` | Exit 7; unfinished reporter; no map | Reject |
| Hung test | Deadline; exit -9; unfinished reporter | Reject |
| Syntax error while loading | Exit 1; reporter finishes unsuccessfully | Reject |
| `Isolate.kill` after a marker message | Exit 0; marker retained | Narrow lifecycle observation only |

Reporter completion requires one start, one done, the expected suite count,
terminal events for started tests, and an executed or skipped result for every
requested file. Errors also count after a test's completion, following the
[JSON reporter protocol](https://github.com/dart-lang/test/blob/master/pkgs/test/doc/json_reporter.md).
Successful training additionally requires a zero test exit, successful report,
non-skipped execution, valid coverage, a zero collector exit, and no collector
loss diagnostic. Those transport checks cannot detect the missing child calls;
the independent fixture oracle detects that gap.

`complete: true` means the experiment finished all checks, including expected
failures. It does not mean the evidence is safe for selection. Every output has
`map_eligible: false`. Failed preparations, interruptions, and failed checks leave
`complete: false`. Results are checkpointed atomically after each stage. Partial
results and failing-test hits remain diagnostic artifacts, never negative
dependency evidence.

## Injected regressions and the independent reference

Each mutation changes a marker's required value or the required runtime config.
The unchanged fixture first passes. The mutated fixture must then fail on the
explicit expected test identities in a separate complete run. Every mutation is
restored afterward. Selection reads the baseline diagnostic map, without
collecting new coverage on the broken code.

| Mutation | Coverage-only files out of five | Matches complete failures |
| --- | ---: | --- |
| Alpha returns 12 instead of 11 | 1 | Yes, alpha assertion |
| Shared returns 34 instead of 33 | 2 | Yes, both shared assertions |
| Spawn marker returns 45 instead of 44 | 1 | Yes, isolate assertion |
| URI marker returns 56 instead of 55 | 1 | Yes, URI assertion |
| Child marker returns 67 instead of 66 | 0 | **Missed child-process failure** |
| Config changes from enabled to disabled | 0 | **Missed runtime-input failure** |
| Dormant marker changes and `USE_DORMANT=1` | 0 | **Missed failure under changed environment** |

The environment case deliberately invalidates baseline identity. It is not a
miss with unchanged inputs. It demonstrates why an unexecuted branch cannot
supply exclusion evidence when the environment changes. The child-process and
asset misses occur without changing the environment.

All seven independent complete runs detected their required failures. A second
full fallback run matched each reference exit status and every failed test
identity. Fallback is unconditional in this experiment because the corpus has
known incomplete process attribution. This does not demonstrate automatic
detection of unknown gaps in arbitrary projects. The coverage-only empty
selection is a diagnostic no-run result, not a valid selector plan.

## Collection cost is separate from targeted execution

Preparation, baseline warm-up, and coverage training are excluded from every
targeted-versus-complete comparison. All mutation comparisons run without
coverage. One ordinary per-file command is paired with the same command under
coverage after baseline warm-up. The difference measures added VM-service and
collection workflow cost, including the collector process and JSON write.

| Test file | Ordinary test command | With collection | Added workflow cost |
| --- | ---: | ---: | ---: |
| Alpha | 494 ms | 734 ms | 241 ms |
| Asset | 436 ms | 556 ms | 120 ms |
| Beta | 450 ms | 579 ms | 129 ms |
| Isolates | 539 ms | 652 ms | 113 ms |
| Child process | 776 ms | 792 ms | 16 ms |

Preparation took 2.55 s, and the initial complete baseline took 2.57 s. The
five ordinary per-file commands totaled 2.70 s; collection raised that to
3.31 s, adding 619 ms. The post-report collection and teardown tail was
106–208 ms per file. Targeted regression execution took 459–564 ms for the
four correctly attributed changes, versus 740–774 ms for independent complete
runs. Those execution figures exclude training. The three empty candidate
results have no timing benefit because they miss required failures.

`collector_lifetime_ms` includes waiting for tests and paused isolates, so it is
not collection CPU time and must not be added to test wall time. `after_report_ms`
measures the tail after reporter completion, including final collection and
process teardown. Neither metric isolates all RPC time because isolate
collection overlaps test execution. The paired workflow difference is the
separate overhead estimate. These are single observations with ordinary tests
first, warm caches, and possible concurrent machine activity. They establish no
stable speedup. Serial per-file VMs also add startup costs compared with one
complete suite.

## Identity and invalidation before reusable maps

Schema 1 is a diagnostic experiment record. It stores positive hits, exact
template and launcher hashes, the source revision, the complete lockfile, SDK,
platform, arguments, explicit fixture environment, and test inventory. Nothing
in `bin/` or `lib/` reads it. A reusable map would need a separate validated
schema and all of these rules before any selector integration:

- Bind evidence to a verified training revision and content hashes, including
  dirty sources, tests, helpers, generated inputs, and the complete test inventory.
  A commit alone cannot identify an edited working tree.
- Bind toolchain, collector version and scope, lockfile, package resolution,
  platform, runner arguments, concurrency policy, defines, and declared runtime
  inputs. Unknown environment or input identity requires static or full fallback.
- Keep per-file ownership and process or isolate completeness explicit. Publish
  atomically only after every expected file has complete successful evidence.
  Missing rows, skipped files, collector loss, failed tests, and partial runs
  cannot become empty dependency sets.
- Reject incompatible schemas, unknown paths, stale revisions, mismatched
  identities, additions, deletions, renames, or changed test inventories. Global
  configuration and untracked runtime inputs invalidate evidence. Changed code
  or branch conditions need static analysis or complete execution, not cached
  absence of hits.

Continue to select from the static graph and preserve its existing full or error
outcomes. Positive runtime hits can be studied as supplementary observations.
Intersecting the static selection with a hit map discards protection against
unexecuted branches and missing observations. Neither this experiment nor line
coverage proves runtime selection safety for GetIt, reflection, dynamic lookup,
assets, configuration changes, native code, browsers, or Flutter. Enabling test
removal is a no-go until process completeness and missed-test protection are
demonstrated for a precisely supported contract.
