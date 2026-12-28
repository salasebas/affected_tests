# A green prediction still needs validation

Keep the compiled selector as the default and keep the full suite as the
reference. The experiment for [#107](https://github.com/salasebas/affected_tests/issues/107)
measures feedback at the first reported error on a failing change and
at process completion on a passing change. An incorrect green has no useful
time. A red run can still miss individual failures.

The only repeated 10× feedback result was one injected HTML regression
against full discovery. Reversing a fix left the regression test in the
training base, a favorable case. Its six predicted files reached the error 20.83×
sooner than full and 3.06× sooner than static. Reusing a map instead of
running all 181 static files cut completion time 14.63× for that edit.
The getter's 181-to-21 reduction saved 5.68× on completion with no clear
first-error improvement. A general 10× claim against static fails.

## What developers waited for

We used [selector e2b18be](https://github.com/salasebas/affected_tests/tree/e2b18be4b9445c13816a2b2bf9346f24ff406fa7),
Dart 3.14.4 and Flutter 3.50.4 on a shared arm64 Mac with 18 logical
CPUs. Each timed block held the common team lock. Runs used four workers.
Repeated edits reversed variant order each round. The first getter run
preceded the other four by about an hour. Excluding it gives 5.64× on
completion. Setup and CLI compilation are outside the timer.
Selection, map use, runner startup, execution and JSON
processing are inside. Full uses the runner's default file discovery.
The first manual Flutter pair included an SDK rewrite of
`analysis_options.yaml` that forced a full plan. We discarded that pair,
restored the file, and required the exact pinned plan.

Times are medians in milliseconds with minimum and maximum in brackets.
Each row has five observations. RSS is median peak MiB from macOS
`/usr/bin/time -l` for the runner, taking the larger peak across batches.
It does not sum concurrent processes. Factors divide the two medians.

| Edit | Strategy | Files | First error | Completion | RSS |
| --- | --- | ---: | ---: | ---: | ---: |
| Getter | Full | 196 | 3,907 [3,747, 3,921] | 48,846 [45,899, 49,686] | 798 |
| | Static | 181 | 2,313 [2,160, 2,460] | 47,243 [43,223, 51,673] | 789 |
| | File | 136 | 2,212 [2,067, 2,395] | 39,437 [35,751, 40,012] | 784 |
| | Line | 21 | 2,097 [1,960, 2,507] | 8,320 [7,706, 10,083] | 767 |
| HTML | Full | 196 | 52,003 [47,193, 56,133] | 55,314 [49,927, 60,253] | 796 |
| | Static | 181 | 7,653 [6,252, 8,012] | 50,566 [47,859, 53,122] | 791 |
| | Line or file | 6 | 2,497 [2,211, 3,077] | 3,457 [3,245, 4,418] | 762 |
| Predicate | Full | 22 | 444 [440, 445] | 1,055 [1,037, 1,061] | 310 |
| | Static | 21 | 503 [498, 524] | 1,048 [1,047, 1,063] | 299 |
| | Line | 1 | 426 [424, 446] | 457 [455, 480] | 178 |
| | Line first, all static files | 21 | 492 [488, 591] | 1,061 [1,051, 1,159] | 302 |
| Missing await | Full | 22 | 427 [374, 484] | 663 [569, 707] | 189 |
| | Static | 21 | 467 [407, 586] | 675 [535, 751] | 170 |
| | Line | 1 | 415 [368, 542] | 437 [388, 572] | 154 |
| | Line then remainder | 21 | 415 [368, 542] | 1,167 [878, 1,282] | 169 |
| Passing predicate | Full | 22 | — | 1,109 [1,030, 1,129] | 308 |
| | Static | 21 | — | 1,131 [1,041, 1,148] | 299 |
| | Line | 1 | — | 476 [451, 480] | 177 |
| | Line then remainder | 21 | — | 1,547 [1,426, 1,560] | 288 |
| | Line first, all static files | 21 | — | 1,136 [1,051, 1,223] | 300 |

The passing control gave a tentative result 2.38× sooner. Completing
the static inventory in a second batch took 416 ms longer than static.
The same overhead affected load failures. Recovering the other 20
diagnostics after a missing `await` cost 492 ms over static.

The fastest observed reporter start with the line policy was 185 ms for
the predicate and 666 ms for the getter. We recorded that event in the
last four rounds. Even zero work after that point would cap the speedup
against median static first error at 2.72× and 3.47× on those startup
paths. These are conditional ceilings for this runner and machine.
The first failure often arrives before most selected files run.
For HTML, full discovery reached the error near the end. The CLI already
changed file order and reached it much earlier. The six-file run still
needs to start Flutter. The fastest observed reporter start was 660 ms,
giving an 11.60× ceiling. A 10× first error would leave just 105 ms
after startup. The fastest observed error arrived at 2,211 ms.

Local lookup plus diff took a median 14.85 ms on the predicate,
28.82 ms on the getter and 30.31 ms on HTML. Raw ordering retained all
static files on the reduced Dart cases. The predicate's first-error
ranges overlapped and total time did not improve. This agrees with the
[earlier ordering experiment](../ordering/samples.md) on the cost of
keeping every test. The 21 getter files ran 174 of the 905 static tests
and caught all 15 failures. On the throwing getter the same 21 files caught
all 47 failures in one run. On the toolbar static already picked one
file and caught its only failure.

## What failed

Of 18 injected changes, 17 failed. The reference emitted 142 individual
test failures and 22 load failures. Each change counts once. Repeated
identities within a change count with multiplicity. False passes are
whole runs out of the 17 failing changes. The other columns count
identities missing from the full report. The last column counts only
omissions introduced beyond static selection.

| Strategy | False passes | Missed tests | Missed loads | New misses |
| --- | ---: | ---: | ---: | ---: |
| Static | 1 | 2 | 0 | 0 |
| Lines | 2 | 2 | 21 | 21 |
| Files | 2 | 2 | 19 | 19 |
| Require a hit per source hunk | 1 | 2 | 20 | 20 |
| Lines, retry on load error | 2 | 2 | 1 | 1 |
| Require hits and retry on load error | 1 | 2 | 0 | 0 |
| Lines, validate on green or load error | 1 | 2 | 0 | 0 |

Across all 25 changes, line prediction narrowed 15 plans. It kept the
same files twice and fell back eight times. Five of those fallbacks were
full plans or zero hits and three lacked a map. File coverage narrowed
16 plans. The combined hunk and load rule narrowed ten final plans.
The validation rule ran a second batch seven times and narrowed eight
final plans. Neither rule can recover a failure outside the static plan.
An ordinary red first batch also offers no guarantee that every other
test would pass. These are policies over measured batches, with
[identical plans shared](README.md#read-the-evidence).

The main counterexample combines two edits in stream_transform. It adds
parentheses around a covered predicate and removes the
[async_expand export](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/stream_transform.dart#L5).
The one predicted file passed all seven tests. The only failing file,
`async_expand_test.dart`, could no longer load. No error in the first
batch triggered a retry. The full plan caught it. Requiring a hit for each
source hunk also kept the static plan.

Removing `await` in the [same predicate](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform/lib/src/where.dart#L48)
caused one compiler defect to break 21 suites. Line coverage retained one
load error, file coverage three. Running the disjoint remainder after the
first error recovered all 21 diagnostics. The outcome checks compare error
messages and identities against the full reference.

Two omissions predate prediction. In the [HTTP pilot](https://github.com/salasebas/affected_tests/blob/9fca72a2f3d4400978e468dd69613b8626220c68/bench/crystalball-pilot.md),
changing `Tue` to `Txx` breaks the formatter test and
[`validate example`](https://github.com/dart-lang/http/blob/c71cb6d164de518f1f6f3724539c24b0e3783440/pkgs/http_parser/test/example_test.dart#L9-L25).
The latter checks another process's stdout. The five-file static plan missed
that test. Line coverage had no hit on the constant and fell back. File
coverage kept only the formatter test. Adding one print inside the formatter
instead changed only the child's output. The full suite failed, the static
plan passed and even completing the static remainder stayed green.

The [#85](https://github.com/salasebas/affected_tests/pull/85) fixture uses
a [conditional import](https://dart.dev/tools/pub/create-packages#conditionally-importing-and-exporting-library-files)
with an int stub and a String implementation on the VM. Both tests executed
the default extension on the base. After the getter edit, both strategies
kept both tests and caught the single indirect failure.

## Which inputs count

[Replay instructions](README.md) and [case definitions](cases.dart) fix the
sample. Each real change uses its unmodified direct parent for training,
then checks out the whole child commit, including new tests and metadata.
No failure history or coverage from the changed program enters selection.
The historical sample includes the first mobile scroll commit after the
editor pin, the cancellation fix in streams, two consecutive source changes
in http_parser starting with RFC 850, and three consecutive flutter_bloc
library changes from selector rebuild through listener fallback.

All seven changes passed in both orders. Times in seconds show the
forward round followed by the reverse round. Forward starts with full
discovery, then static, then any distinct predictions. Validation runs
the remaining static files immediately after the prediction in either
order. These are two observations per plan in separate sessions.

| Commit | Static files | Line files | Full | Static | Line | Validated |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Editor scroll](https://github.com/AppFlowy-IO/appflowy-editor/commit/51d7c469d8558a5705c898138ba1f18d46e47e73) | 183 | 76 | 57.00 / 46.73 | 53.36 / 44.65 | 30.50 / 27.43 | 52.97 / 48.28 |
| [Streams](https://github.com/dart-lang/tools/commit/2c278fd254bf3dab5c3191223cfc4fe003682d39) | 22 | 22 | 1.01 / 1.13 | 1.05 / 1.85 | 1.05 / 1.85 | 1.05 / 1.85 |
| [RFC 850](https://github.com/dart-lang/http/commit/55c39c9432b79705d865aa8157311bcb0a0d1438) | 7 | 7 | 1.10 / 0.87 | 0.80 / 1.36 | 0.80 / 1.36 | 0.80 / 1.36 |
| [Chunked coding](https://github.com/dart-lang/http/commit/ab986adc5825c2118a1241d145a231f4db640426) | 7 | 7 | 1.09 / 0.86 | 0.80 / 1.22 | 0.80 / 1.22 | 0.80 / 1.22 |
| [Bloc selector](https://github.com/felangel/bloc/commit/1f04aa86d339f8af55e4f3946eae84be717c278a) | 9 | 1 | 2.83 / 2.96 | 2.99 / 3.26 | 1.41 / 1.80 | 4.16 / 4.60 |
| [Bloc docs](https://github.com/felangel/bloc/commit/8f911ce3fc79043dcf846068d0b89b7bf4683e40) | 9 | 9 | 2.85 / 2.98 | 2.94 / 3.32 | 2.96 / 3.34 | 2.96 / 3.34 |
| [Bloc listener](https://github.com/felangel/bloc/commit/8404a447c4d1bdec7e780e22f8b749583e0a6360) | 9 | 7 | 2.81 / 2.87 | 2.95 / 3.04 | 2.61 / 3.22 | 4.17 / 4.96 |
| Sum | 246 | 129 | 68.69 / 58.41 | 64.89 / 58.70 | 40.12 / 40.22 | 66.91 / 65.61 |

Line prediction reduced three plans. The three Dart commits changed
changelogs and triggered full plans. The Bloc docs edit had no line hits.
File coverage used 61.69 and 55.83 s. Requiring a hit on every source
hunk fell back on all seven commits and took 64.96 and 58.78 s. For the
selector insertion, the line rule selected just the edited test. A new
line has no prior hits.

The unvalidated totals were 1.62× and 1.46× faster than static. Across
both rounds the factor was 1.54×. Scroll accounted for 40.08 of the
43.24 seconds saved. Validation cost 2.02 and 6.91 seconds more than
static, a combined 7.2% penalty. The RFC 850 static run took 795 then
1,360 ms for the same seven files. These runs cannot separate ordering
effects from cache state and changes in machine load.

Totals exclude refresh and transfer, share identical plans and weight
each commit by its wall time. The sample has **zero failing historical
changes**, so it cannot estimate the chance of missing a regression.
Injected cases cannot estimate prevalence either.

The separate interventions include the [11 pinned defects](../baseline.md#defect-checks),
the two HTTP edits, the conditional import, the mixed export edit, a passing
predicate control and source reversals of the [cancellation fix](https://github.com/dart-lang/tools/commit/2c278fd254bf3dab5c3191223cfc4fe003682d39)
and [HTML comment fix](https://github.com/AppFlowy-IO/appflowy-editor/commit/bb995825dd6a996f11a90748730c77b8ae939975).
Reversals keep regression tests in place and count as injected. The build
reference covers the same three workspace members as the published baseline.
Build and Thunder exercise the missing-map path. Their results describe
fallback only.

## Map evidence

The two legacy #94 JSON files contain no provenance fields. Fresh training
on the streams pin reproduced every positive hit in all 22 rows. For the
editor, the [original training driver](../ordering/train.dart) derives its
inventory from visible outcomes. The clean pin passed 948 tests in 196 files.
The map has every active file and excludes exactly the
[empty suite](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/service/toolbar_service_test.dart).
We checked the supplied digest, revision, lock and SDK against the documented
inputs and independently reproduced the complete hit sets for five files
in 13.264 s. These cover two getter owners, a nonowner, HTML and toolbar.
After the replays we restored the clean parent and independently rebuilt
all 195 rows. The Dart and Flutter JSON files matched their supplied
counterparts byte for byte.
This reproduces the contents under the pinned environment. The original
files alone cannot attest who produced them.

Of 60 lines with recorded hits in `path.dart`, only six have 21 owners.
Owners range from 1 to 123, with a median of 16. The two getter edits share
the same owners. Across the file, 136 test files have at least one hit.
This counts observed lines once each and excludes unobserved lines.
It cannot estimate how often developers edit each line.

## Reuse and expiry

[GitLab](https://docs.gitlab.com/development/pipelines/#rspec-predictive-jobs)
combines static and dynamic mappings and
[publishes compressed maps](https://gitlab.com/gitlab-org/gitlab/-/blob/master/.gitlab/ci/pages.gitlab-ci.yml#L30-44).
[pytest-testmon](https://www.testmon.org/ci/testmondata/) restores cached
dependency data by environment and branch. We keep a separate trusted
manifest and a compressed payload, and use only the exact parent because
line coordinates can change between commits. A branch match alone does
not establish compatibility. No upload or CI job ran.

An editor envelope of 2,247,993 bytes compressed to 117,911 in 25.1 ms
including serialization, hashing and writing. Five local copies with flush
took 0.223 ms at the median, range 0.203 to 0.315 ms. A local read,
digest check, decompression and inventory check took 10.3 ms once.
The corresponding Dart sizes were 4,603 and 1,247 bytes, with a 0.165 ms
median copy. Missing, bad digest, wrong revision, SDK, lock or format, and
a valid gzip missing one row all failed closed. Checks took 0.014 to
10.96 ms on the editor and 0.004 to 0.125 ms on streams. These are
single probes. Plan timings include local lookup and Git diff when used.
A cold transfer at 10 Mbit/s with 50 ms latency would add 144 ms or 51 ms,
respectively, per direction. Network time is modeled.

For each parent, let R be incremental collection plus packaging and upload,
p the fraction of usable predictions before expiry, S the static time, P
the prediction time including lookup, D the amortized download cost, E
the expected extra cost of retries and M the cost of an invalid lookup.
The net saving per attempt is
`p × (S − P − D − E) − (1 − p) × M`.
Divide R by that saving and round up. There is no payback if it is zero
or negative. Use either useful time or total time consistently. An unchanged
full merge check still consumes its full budget. Earlier local feedback
does not save CI time when both commands run.

### How often must one map pay off?

The local editor rebuild took 601.829 s for 195 isolated files after
a 47.582 s clean reference. The whole command took 650.30 s including
setup and peaked at 1,128 MiB. The [published rebuild](../ordering/samples.md#cost-of-coverage)
took 676.4 s after a 50.9 s clean reference. Each is a single observation.
Replacing a clean run assumes an independent trusted inventory is already
available. Keeping the reference and reusing its results adds the entire
isolated collection cost. A separate trainer needs both stages.

The table assumes one upload per base, one cold download per use, the
network above, 25.1 ms packaging, 100% applicability and no retry.
It divides the cost by measured savings at the median for HTML and by
the mean saving of 20.04 s across both scroll runs. All three columns
compare with static.
The last three costs are [#106](https://github.com/salasebas/affected_tests/issues/106)
scenarios only. They assume identical file attribution.

| Extra collection per base | HTML first error | HTML completion | Scroll tentative green |
| --- | ---: | ---: | ---: |
| Replace clean run, 554.247 s | 111 | 12 | 28 |
| Keep clean run, 601.829 s | 121 | 13 | 31 |
| Separate trainer, 650.30 s | 130 | 14 | 33 |
| Published collection, 676.4 s | 135 | 15 | 35 |
| 60 s | 13 | 2 | 4 |
| 10 s | 3 | 1 | 1 |
| 1 s | 1 | 1 | 1 |

At 25% applicability and 11 ms per rejected lookup, HTML first feedback
needs 484 attempts per parent with the local collector if metadata
rejects an incompatible map before transfer. Downloading before rejection
raises the threshold to 530 attempts. At 10 s with an early rejection
it needs nine. Validating scroll saved 388 ms in the forward round and
lost 3,628 ms in reverse. Each historical parent saw just
one change in this sample. The study cannot say how many local retries
a developer makes before advancing the base.

For streams, five alternating pairs took 1,456 ms clean at the median
and 2,213 ms with coverage. Paired differences ranged from 551 to 855 ms
with a 736 ms median. The last map matched the provided file byte for byte.
Including 3.3 ms packaging and assuming local reuse, a predicate-like
failure saves 77 ms to first error or 591 ms to completion. Break-even
is ten uses or two, respectively. The cold model raises the first-error
threshold to 31. Repeating the validated green path cannot repay collection.

## Decision

Defer an optional local prediction mode. The raw filter can hide the only
failure. Retrying on load errors misses that green. Validating green results
requires a second startup on reduced plans and still inherits the child
process blind spot. Requiring a hit on every hunk plus a load retry matched
the static failures here, but kept every historical plan. Single-invocation
ordering preserved the Dart inventory without a repeatable feedback gain.

Retain the simpler static CLI and existing merge checks. A feature would
have to maintain a trusted per-parent inventory, invalidate it on SDK
and dependency changes, distribute the data, align old line numbers and
merge diagnostics from retries. A cheaper collector could reduce the
payback threshold. It would leave the observed prediction errors in place.
Revisit this decision with failing upstream changes and measured reuse
per parent, including how often developers see a tentative green.

## Reproduce the comparison

The initial Dart predicate run took 1.34 s in full. Selection took 0.04 s
and the static run took 1.10 s. Both exposed the same six failures before
implementation. The tables use the [paired reruns](observations.tsv)
with a common clock. Group by project, edit and round to compare strategies
on the same change. The [replay instructions](README.md) describe how to
generate the raw reports, check the maps and expand the measured plans.
