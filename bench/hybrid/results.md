# Early batches and independent verification

This is a local experiment for [#123](https://github.com/salasebas/affected_tests/issues/123).
[Reproduction steps](README.md) and [per-round measurements](observations.tsv)
cover the same edits and policies.

**Keep the current selector and the independent merge check.** A six-file
HTML batch finished 12.77× faster at the paired median and 14.32× faster
in a [separate repeat](#repeat-without-overlapping-local-checks). First
failure improved 2.72× and 3.05× respectively. No measured prediction
reached 10× to the first failure or through verification. Only one of
three held-out commits benefited from the hybrid, with an inconsistent
gain under load. This evidence does not justify shipping even an opt-in
predictor.

## Missed diagnostics

Full discovery found 132 failed tests and 24 load errors across 18 red
edits. Four other edits passed. Count each edit once, preserving repeated
identities within an edit. The [evidence](diagnostics.jsonl) groups runs
with identical failures and records the input signals. Inherited omissions
also occurred in the static run. New ones were present in static and
absent from the prediction.

| Policy | False greens / 18 | Missed tests | Missed loads | Inherited | New |
| --- | ---: | ---: | ---: | ---: | ---: |
| Static or name-first | 1 | 2 | 0 | 2 | 0 |
| File | 2 | 2 | 19 | 2 | 19 |
| Line or block | 2 | 2 | 21 | 2 | 21 |
| Names | 1 | 62 | 0 | 2 | 60 |
| Witness | 3 | 103 | 21 | 2 | 122 |
| Guard | 1 | 2 | 20 | 2 | 20 |
| Hybrid or combined | 0 | 0 | 20 | 0 | 20 |
| Retry-load or validate | 0 | 0 | 0 | 0 | 0 |

Across 102 valid rounds, 82 had a failing full suite. Static gave five
false greens and line gave ten. Hybrid gave none, yet lost 20 diagnostics
on each missing-await replay. Only the two staged hybrids recovered every
failure in this sample. The throwing getter and toolbar ran once each as
controls. Hybrid caught all 47 getter failures and the sole toolbar failure.
The toolbar plan already contained one file. Witness alone also missed
the conditional import failure.

## What the predictor knows

[GitLab's predictive RSpec jobs](https://docs.gitlab.com/development/pipelines/#rspec-predictive-jobs)
combine Crystalball mappings with static rules for gaps. We kept that split
and tested general rules against two [documented misses](../prediction/results.md#what-failed).
A hand-maintained list of project paths would have encoded the answers.
[pytest-testmon](https://www.testmon.org/ci/testmondata/) keeps cache entries
separate by environment and restores across related branches. We require the
exact base as well. A branch match cannot establish old line coordinates.

Each prediction uses the compiled static plan, a trusted map of the clean
base, the tracked Git diff and the current test files. Every policy keeps
changed tests. On an empty result, unknown input, or invalid map it retains
the static plan. A full decision keeps normal runner discovery. All rules
and thresholds were fixed before replaying the independent changes.

| Policy | First batch |
| --- | --- |
| Line | All static tests with a recorded hit on an old line in a changed hunk |
| File | All static tests with a hit anywhere in the changed source |
| Block | Line plus the nearest recorded executable line on either side of each hunk |
| Names | Tests matching a filename stem or an underscore-delimited prefix |
| Witness | First static owner of each covered changed line |
| Guard | Line only if every source hunk has a hit |
| Hybrid | Line, keeping the static plan on changed export directives and adding direct process launchers from the entire test inventory |
| Combined | Hybrid with block and name evidence in place of line evidence |

Block is a neighborhood approximation. It can cross method boundaries.
Insertions have no old lines. The export rule checks added and removed lines
that start with `export`. It misses changes confined to continuation lines.
The launcher rule scans for direct `Process.run`, `runSync`, or `start`
calls. Helpers can hide a launch, and comments can add unrelated tests.
The experiment handles tracked patches in these checkouts only.

The [map checks](check.dart) retained all 21 static files for a missing
manifest, missing payload, bad checksum, changed base, lock, SDK or format,
and incomplete inventory. A valid payload kept one. Rejection also skips
the launcher scan, so the original child-process blind spot returns.
The manifest is trusted. The inventory check cannot detect incorrect
attribution within a row.

Retry-load completes the hybrid's remaining static files after a load error.
Validate also completes them on green. Both use the original clock. Neither
repairs silent omissions on an ordinary red. Snapshot runs the same hybrid
through the installed Dart test snapshot, including a second launch when
needed. It relies on a private SDK path and an already trained runner.

## Sample and clocks

The [pinned cases](../prediction/cases.dart) include the combined export and
passing predicate, the missing `await`, both HTTP omissions, the conditional
import, both getter defects, HTML, and the toolbar control. The independent
set spans the two surrounding Flutter Bloc fixes outside #107's three-change
sample and an older HTTP API addition.

- [Mounted listener](https://github.com/felangel/bloc/commit/7efd54b722684d263fc0f6af989ac6ddc534d6e7) adds one source line.
- [Provided bloc](https://github.com/felangel/bloc/commit/4663f19e9d8a4960545c307c11c3bfb244ad77f6) changes four widgets and their tests.
- [CaseInsensitiveMap.fromEntries](https://github.com/dart-lang/http/commit/0fd17728db7ef30e7b633f35667592aef8271203) updates code, tests, changelog and a dependency constraint. The lock satisfies both versions.

History replays each complete commit on its direct parent. Tests-only applies
just the new tests to the parent. Revert-lib trains on the clean fixed commit
and rolls back only its library. Those last two are constructed regressions
from the same upstream fix. They are not independent historical failures.

We compiled [the selector](https://github.com/salasebas/affected_tests/tree/6e634e469023b77b1b9a0fe24feeca254df4c0f8)
and used four workers on an 18-core arm64 Mac. Full uses independent
discovery. Static and name-first use the actual CLI `run` commands.
Predictions time `select`, manifest and payload validation, diff, all
signals, runner startup, JSON reporting and exit. The Dart benchmark driver
is already running. Setup and training are separate. Variants reverse order
each round. Each distinct ordered prediction runs once per round. A policy
that selects the unchanged static list uses the static time plus the measured
planning overhead. We never select an arm using that round's outcomes.

The first reporter error counts only on a validated run. We require matching
per-file test identities, locations, statuses, multiplicities and load
diagnostics against full discovery. A false pass has no useful feedback time.
A serial local check followed by the independent full run costs the sum of
their paired wall times. This models one merge check per edit. A confirmed
green requires that full check. RSS is the maximum resident set reported by
macOS `time -l` for the command, taking the larger peak across stages.
It excludes the driver and does not sum simultaneous workers.

The shared lock serialized benchmarks. It did not exclude unrelated
builds or our own formatting, analysis and plan checks. Those checks
overlapped the provided change in round 1 and HTML in rounds 1 and 2.
We retained the slow HTML pair in round 2. Host load was high around that
time, but we cannot assign the delay to a particular process. CPU recording
and the shared planning helpers landed between HTML rounds 2 and 3.
The first attempt at round 3 disagreed
on AppFlowy's [selection performance test](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/performance/selection_update_performance_test.dart#L11-L85).
The driver rejected the entire round before writing any timings. We
repeated it in the same order. The comparison cannot establish the cause
of the mismatch.

### Repeat without overlapping local checks

We repeated all five pairs for each affected edit under the same lock
without other work from this study. The host remained shared. These
[ten additional rounds](recheck.tsv) are separate from the original
102 and the CPU sample. The failure identities and file sets agreed.
Times below give median / p95 in milliseconds.

| Edit and plan | First error | Finish | With full |
| --- | ---: | ---: | ---: |
| HTML static | 7,610 / 8,731 | 55,150 / 57,290 | 109,648 / 116,109 |
| HTML name-first | 2,810 / 2,915 | 55,327 / 63,546 | 104,578 / 122,479 |
| HTML hybrid | 2,625 / 2,684 | 3,718 / 4,105 | 57,839 / 66,586 |
| HTML full alone | 51,092 / 58,911 | 54,498 / 62,868 | 54,498 / 62,868 |
| Provided static | — | 4,204 / 4,616 | 8,458 / 9,399 |
| Provided name-first | — | 4,338 / 4,800 | 8,550 / 10,023 |
| Provided hybrid | — | 3,326 / 3,613 | 7,761 / 8,549 |
| Provided full alone | — | 4,254 / 5,223 | 4,254 / 5,223 |

HTML finished 13.96–16.51× faster in these five pairs. The paired median
fell to 1.90× including full verification. Name-first came close to the
hybrid's first error with all 181 files. On provided the hybrid saved a
median 850 ms across pairs and finished earlier in all five. That buys
1.26× locally and 1.12× with verification. No new independent changes
entered this repeat.

## Map fidelity and storage

The [training records](training.jsonl) include clean runs, collection,
packaging, local transfer and validation costs for each base. We reused
the isolated AppFlowy map after a clean 78.106 s suite and five row
checks taking 15.783 s. Spot checks alone cannot certify all 195 rows.

The [four captures](collection.jsonl) each passed 948 tests in 196 files.
All differed from the 195 active rows of the isolated reference. No hit was
missing. The cold rotated run added four hits to one file. Alphabetical
order with the inherited cache added the same four to a different file.
The cold alphabetical and warm rotated runs added 147 and 146 hits across
six and five files respectively. Neither changing the order nor clearing
the cache guaranteed equivalence. The discrepancies included the timer
callback on [lines 728 to 731](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor_state.dart#L726-L732).
None touched the getter, HTML decoder, or toolbar source. Timing alone
cannot explain which test should own the callback.

The four runner times ranged from 109.19 to 150.93 s. The machine was
shared and another Flutter suite ran during collection. These single
observations per cell do not isolate a cache or order speedup. The cold
rotated run used 376 s of user CPU and 73 s of system CPU in 109 s of
wall time across the process tree. Keep the [paired #121 costs](../coverage/samples.md)
separate from this fidelity check.

The [storage probe](storage.jsonl) ran five times. Each process alternated
six queries per source and checked every line. Median and p95 in microseconds
for 30 lookups per source follow. The query includes extraction of all owners
for that source.

| Read mode | Getter median | p95 | HTML median | p95 |
| --- | ---: | ---: | ---: | ---: |
| Validate and decode gzip | 9,457 | 11,126 | 9,083 | 9,259 |
| Resident map | 27 | 91 | 9 | 13 |
| Read and validate a compressed block | 211 | 451 | 124 | 179 |

A fresh process spent a median 5.04 ms reading the trusted manifest and
17.49 ms loading the map. A resident service could avoid the latter on
subsequent edits to the same base. Packing 301 source blocks added 36.82 ms
and grew the payload from 117,911 to 273,113 bytes. Loading the index took
0.77 ms. Local copies with flush took 0.97 and 0.42 ms. The small absolute
difference and fixed copy order do not establish a transfer advantage.
At 10 Mbit/s plus 50 ms latency the modeled one-way costs are 144 and
268 ms, excluding the manifest. No remote transfers ran.

## What the rules buy

The predicate kept seven tests in one file and reproduced six failures.
Over five rounds the static plan reached the first failure in 558 ms
and finished in 1,211 ms at the median. Line and hybrid reached it in
466 ms and finished in 496 ms. The earliest hybrid reporter start alone
already exceeded the 55.8 ms budget for a tenfold first-error gain.
The direct snapshot finished in 476 ms. On the passing predicate its
median paired saving was 7 ms on the first batch. Through validation it
cost an extra 27 ms, with differences ranging from 143 ms slower to
344 ms faster. A private SDK entry point adds little here.

- One witness per line left a red result with incomplete diagnostics.
  It caught two failures out of 14 on the discarded aggregate and two out
  of 32 on the first aggregate. Keeping all four owners caught all of them.
- The mixed export edit passed the one-file line batch in all five rounds.
  The export rule restored 21 files and caught the only load error.
  Waiting for a red result before expanding would never have helped.
- Removing `await` produced 21 load errors. Line and hybrid saw one.
  File saw three. Retrying the remaining 20 static files recovered all
  diagnostics. The first error arrived in 425 ms against static's 492 ms,
  but the two launches took 1,029 ms against 661 ms. A direct snapshot
  reduced the two launches to 944 ms.
- Static missed the HTTP example on both edits. It still caught the
  formatter on the weekday change. Changing stdout alone produced a
  false pass for static, name-first, and line in all five rounds.
  Adding the process launcher caught the only failure in 833 ms.
  Combining nearby lines and names with the launcher cut the weekday
  batch from six files to two and its median time from 1,062 to 836 ms.
  Even that took longer than the incomplete 679 ms static run.
- The passing predicate took 510 ms for the early batch and 1,670 ms
  through static validation. Including independent full verification,
  the respective median costs were 1,655 and 2,815 ms. The static and
  full pair cost 2,499 ms. Full alone confirmed green in 1,145 ms.

## How often did a batch beat static by 10×?

Here and in the [summary](summary.tsv), time pairs give median / p95 in
milliseconds. The last timing column includes the independent full check.
Full alone counts once. All six HTML plans reproduced the one real failure.

| HTML policy | Files | First error | Finish | With full | Median peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| Full | 196 | 53,648 / 56,468 | 56,526 / 59,597 | 56,526 / 59,597 | 798 |
| Static | 181 | 7,077 / 11,274 | 53,194 / 69,806 | 109,720 / 129,403 | 788 |
| Name-first | 181 | 3,386 / 5,282 | 56,614 / 114,336 | 110,925 / 173,933 | 792 |
| Hybrid | 6 | 2,686 / 7,042 | 4,180 / 8,556 | 62,495 / 68,153 | 767 |
| Names | 2 | 2,274 / 2,476 | 2,374 / 2,508 | 58,756 / 62,105 | 744 |
| Witness | 1 | 2,278 / 3,207 | 2,309 / 3,241 | 58,545 / 62,329 | 713 |

Divide the static time by the candidate time **within each round**.
The hybrid matched line, file, block, guard and combined on HTML. Its
median completion speedup was 12.77× (8.16–14.87×), with three of five
pairs above 10×. First error improved by 2.72× (0.99–3.10×). With full
verification the gain was 1.82× (1.76–1.90×). Even before loading tests,
the hybrid reporter took 705 to 4,018 ms to start. Name-first brought
the same failure forward while keeping the 181 files.

Names and witness beat 10× for completion in all five HTML pairs, with
median ratios of 22.29× and 24.15×. Neither reached 10× to the first
error. Choosing one of these after seeing which files fail would give
an unrealistic estimate of how well the predictor generalizes.

### Changing the next-path getter

| Getter policy | Files | Failures seen | First error | Finish | With full |
| --- | ---: | ---: | ---: | ---: | ---: |
| Full | 196 | 15 | 3,392 / 5,587 | 45,544 / 51,383 | 45,544 / 51,383 |
| Static | 181 | 15 | 2,173 / 2,197 | 43,180 / 45,018 | 88,905 / 96,172 |
| Name-first | 181 | 15 | 2,163 / 2,334 | 43,401 / 45,391 | 89,123 / 95,628 |
| File | 136 | 15 | 2,112 / 2,773 | 35,555 / 42,366 | 81,280 / 87,910 |
| Hybrid | 21 | 15 | 1,975 / 2,069 | 7,746 / 8,920 | 53,492 / 59,118 |
| Names | 1 | 1 | 1,893 / 1,933 | 1,921 / 1,962 | 47,506 / 53,304 |
| Witness | 1 | 2 | 1,914 / 1,973 | 1,946 / 2,007 | 47,551 / 53,326 |

Line coverage drove the gain. Static selection took a median 61.5 ms
inside the hybrid and all prediction work another 41.2 ms. The paired
gain was 1.09× to first error (1.04–1.14×) and 5.57× to finish
(5.05–5.79×). Names and witness finished over 22× faster in each round
while losing most of the failures. A green-only retry would never run.
Median peak RSS changed from 789 MiB static to 764 MiB hybrid. CPU seconds
including the full check fell from 283.01 / 297.15 to 167.66 / 179.26.

### Paying for the map

For HTML the hybrid saved a median paired 4.391 s to first error and
47.893 s to completion. Use the [isolated #107 rebuild](../prediction/results.md#how-often-must-one-map-pay-off)
because the cheaper captures changed attribution. Add 28.8 ms packaging
and one 144 ms upload to 601.829 s collection. Divide by the paired saving
less one 144 ms download and round up. That requires 142 applicable
edits for earlier failure feedback or 13 for completion. A dedicated
650.30 s trainer needs 154 or 14. The same completion threshold applies
when adding an identical full check on both sides. A resident local map
avoids both transfers. These are optimistic thresholds for repeated
HTML-like edits against a single base. A base change requires a refresh.

The getter saved 35.413 s to finish, or 18 uses under the same cold model.
Its 183 ms saving to first error barely covers a 144 ms transfer. Even
without transfers it takes about 3,290 uses to repay isolated collection
for that metric. A 92 ms saving in the weakest pair would disappear on
a cold download.

For Dart the [five alternating refresh pairs](refresh.txt) gave 1,144 ms
plain and 1,579 ms with coverage and extraction at the median. The
paired increment ranged from 364 to 499 ms with a 427 ms median. A
previous attempt failed to load a suite and the complete series was
rerun. The last map matched the original positive line sets. With
10.7 ms packaging and local reuse, the predicate's paired 77 ms saving
to first error takes six uses to repay incremental collection. Its
694 ms completion saving needs one. These figures assume a clean suite
already runs on every base. A dedicated job pays the entire training cost.

## Independent commits

These are medians in milliseconds over five rounds per commit. All three
whole commits passed. The last two columns add the separate full check
to each round before taking the median. Static includes the compiled CLI.

| Commit | Static | Name-first | Full | Line | Block | Names | Hybrid | Combined | Static + full | Hybrid + full |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Mounted | 3,095 | 3,275 | 2,984 | 3,113 | 2,831 | 1,657 | 3,113 | 2,831 | 6,121 | 6,139 |
| Provided | 3,639 | 3,760 | 3,676 | 2,698 | 2,698 | 2,391 | 2,698 | 2,698 | 7,328 | 6,437 |
| Entries | 868 | 871 | 793 | 868 | 868 | 868 | 868 | 868 | 1,661 | 1,661 |

The listener insertion had no old lines. Its nearest neighbors reached seven
of nine files, exactly the file policy. The four-widget change kept five
files by line and seven by file. Four tests changed, so names and even
the witness rule retained at least those four. Validating the hybrid green
in a second launch cost 4,759 ms before the merge check. The HTTP change
triggered full discovery for every policy.

The clean isolated Bloc maps cost 16.755 s for mounted and 20.516 s for
provided after separate clean suites of 5.724 and 7.606 s. These are
one-off measurements. For provided, a local hybrid saved 965 ms per
provisional green at the paired median. It takes 22 such reuses to pay for
collection with a clean reference already available, or 30 with a
dedicated reference. The 289 ms paired saving for combined on mounted
needs 58 or 78 reuses respectively. Neither parent has that many independent edits
in this sample. Repeated timings do not count as observed reuse.

The two constructed HTTP regressions each produced one load error.
Adding the launcher increased median completion on the test-only edit
from 394 ms static to 776 ms hybrid. Reverting the library took 612 ms
static and 829 ms hybrid. Both reached the error at 405 ms on the latter.
The full static retry cost 1,385 ms including the extra launcher.
The Bloc regressions each produced four failures. With only library code
reverted, first error took 2,427 ms static, 2,129 ms name-first, and
2,327 ms hybrid. The hybrid range of 2,021 to 3,282 ms overlaps both
controls. Its median completion was 3,231 ms against 4,335 ms static.
These four cases check the rule behavior on known upstream changes.
They do not estimate the prevalence of failures in developer edits.

## Compute and variability

The [separate CPU sample](cpu.tsv) uses the same plans and worker count.
Each cell gives median / p95 CPU seconds over five rounds, adding the paired
full check before summarizing. Full alone needs one run. The other columns
include both the early work and full verification. CPU includes user and
system time for the timed process tree. The CLI wrappers count for static
and name-first. The prediction driver, its separate selection and Git
subprocesses, and map preparation are outside the runner CPU measurement.
The wall clocks include selection and planning.

| Edit | Full alone | Static + full | Name-first + full | Hybrid + full | Validate + full |
| --- | ---: | ---: | ---: | ---: | ---: |
| Predicate | 3.61 / 5.01 | 7.52 / 10.14 | 7.58 / 8.76 | 4.20 / 5.53 | 4.20 / 5.53 |
| Passing predicate | 3.42 / 4.28 | 6.79 / 8.01 | 6.75 / 7.40 | 3.90 / 4.76 | 7.01 / 7.75 |
| Provided | 11.98 / 15.28 | 22.80 / 31.46 | 23.47 / 31.03 | 20.34 / 25.66 | 26.09 / 32.94 |

The provided change illustrates the risk of projecting the first series'
payback. The hybrid finished sooner in three of five new pairs. Its median
rose to 6,693 ms against 4,978 ms static, with ranges of 2,741 to 7,628 ms
and 3,794 to 17,909 ms. Median per-command peak RSS was about 625 MiB
for both. On the failing predicate, RSS fell from 302 to 179 MiB.
Reducing runner CPU does not guarantee a shorter wait on a shared host.

One extra HTML pair used 152.82 CPU seconds static and 6.84 hybrid.
Including verification reduced that 22.3× ratio to 1.80× (327.72 versus
181.74 CPU seconds). Peak RSS was 789 and 762 MiB respectively. First
error took 6.15 s static, 2.41 s name-first and 2.28 s hybrid. Cutting
the batch by 175 files removed much more work after the first failure
than before it.
