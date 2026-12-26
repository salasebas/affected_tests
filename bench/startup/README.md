# Cost of one selection

Reuse a compiled CLI for repeated selections. On `89079f9`,
the native executable beat `dart run` from the same revision in all 240
warm pairs in each of two runs. In the second run, our reference, the median
saving per pair was 116–119 ms on stream_transform and 160–169 ms on
AppFlowy Editor. Compiling took 9.66 seconds and paid off after an estimated
46–70 calls. For one call without a binary, `dart run` was faster than
compiling first.

The [100 ms target](https://github.com/salasebas/affected_tests/issues/80)
held for all 240 warm native calls in the reference run and 223 of 240
in the [first run](#sensitivity-to-machine-load). The slowest warm native
call in the reference run took 99.464 ms. No warm `dart run` call
finished in 100 ms in either run.

## Warm selections

Arrows show [f62fa2b](https://github.com/salasebas/affected_tests/tree/f62fa2b5c738ce3552f3dd42d05134832f159381)
→ 89079f9 in milliseconds. Dart uses `dart run affected_tests` with a
locked Git dependency. AOT uses the same CLI compiled ahead of time.
Each cell covers 40 warm processes per revision in the reference run.
Each process builds its own graph. Only the phase timings below use
instrumentation.

| Change | Files | Dart median | Dart p95 | AOT median | AOT p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Streams, clean | 0/22 | 178.4 → 161.3 | 203.0 → 185.9 | 58.7 → 45.4 | 69.8 → 51.3 |
| Streams, test | 1/22 | 175.3 → 160.2 | 192.0 → 185.1 | 57.3 → 44.9 | 63.8 → 51.9 |
| Streams, source | 21/22 | 181.6 → 167.0 | 214.2 → 188.4 | 58.7 → 46.8 | 76.3 → 58.9 |
| Editor, clean | 0/196 | 240.4 → 233.6 | 336.9 → 321.4 | 73.1 → 68.1 | 142.1 → 93.1 |
| Editor, test | 1/196 | 231.2 → 225.6 | 255.9 → 240.8 | 72.0 → 63.7 | 75.9 → 73.8 |
| Editor, source | 181/196 | 243.6 → 237.6 | 287.0 → 263.6 | 73.6 → 66.5 | 80.4 → 78.1 |

All six cases compare the working tree with **base equal to HEAD**.
The test edit appends a newline. The source edit inverts the `asyncWhere`
predicate in stream_transform or increments `PathExtensions.next` by two in
AppFlowy Editor. Both launchers use the default import graph. Enabling
`--check-extensions` changes which tests run for these source edits.

Within each case, all invocations returned the same plan text, including
the reason, changed paths and sorted test list. Both runs matched the six
original reference plans. The [driver](run.dart) checks the expected sets
against the [stream imports](../streams/README.md#why-these-files) and
[unrelated editor tests](../path_unrelated.txt).

### Comparing revisions in both launch orders

Holding the launcher fixed, 89079f9 beat f62fa2b in 222 of 240 AOT pairs
and 201 of 240 Dart pairs. The table gives the median of the paired
differences in milliseconds, 89079f9 minus f62fa2b. Each order covers
20 rounds per case. Negative values mean 89079f9 finished sooner.

| Change | Dart, f62fa2b first | Dart, 89079f9 first | AOT, f62fa2b first | AOT, 89079f9 first |
| --- | ---: | ---: | ---: | ---: |
| Streams, clean | −15.9 | −13.8 | −13.3 | −12.8 |
| Streams, test | −16.6 | −13.4 | −11.2 | −12.3 |
| Streams, source | −17.9 | −10.7 | −10.3 | −12.5 |
| Editor, clean | −11.0 | −6.2 | −5.6 | −7.6 |
| Editor, test | −9.4 | −6.1 | −6.6 | −8.8 |
| Editor, source | −7.0 | −5.8 | −4.7 | −8.3 |

Both orders favored 89079f9 in every case. Over 40 rounds per case,
the median AOT saving was 11.6–12.9 ms on Streams and 5.2–8.3 ms on
Editor. The corresponding Dart savings were 14.6–14.9 ms and 6.4–8.9 ms.
All 18 slower AOT calls occurred on Editor. The largest AOT slowdown
was 24.050 ms on the Editor source edit in round 17. The largest Dart slowdown
was 40.121 ms on the Streams test edit in round 6.

### Sensitivity to machine load

Both runs used the same revisions, inputs and order on an 18-core Apple M5
Pro running macOS 26.7.3. During the first run we saw another compilation
and recorded one-minute load averages of 9.68 and 12.20. We scheduled the
repeat for lower starting load. Just before it started we saw 4.47 and
no other compiler. The benchmark script recorded 9.09 and 5.42 at the
start and end of the first run, 4.06 and 9.60 for the repeat. We cannot
attribute individual slow calls to a particular process.

Here are the first run's native medians and p95s for 89079f9 in milliseconds.
Only three of six p95s fell below 100 ms. AOT on 89079f9 beat AOT on
f62fa2b in 214 of 240 warm pairs. We kept the runs separate.

| Project | Clean median / p95 | Test median / p95 | Source median / p95 |
| --- | ---: | ---: | ---: |
| Streams | 51.5 / 114.8 | 52.9 / 97.1 | 51.4 / 105.3 |
| Editor | 77.6 / 139.0 | 64.9 / 72.4 | 65.0 / 70.9 |

## First launch and build cost

Cold means the first process in a fresh consumer after Pub resolved
dependencies. Each Dart consumer builds its own kernel snapshot on that
call. AOT starts with an existing executable. The OS keeps its file cache.
The first two timing columns show one launch per revision in milliseconds.

| Change | Dart first | AOT first | Calls to break even |
| --- | ---: | ---: | ---: |
| Streams, clean | 1809.6 → 1836.1 | 56.1 → 45.8 | 20 → 69 |
| Streams, test | 1829.2 → 1859.5 | 57.0 → 51.8 | 20 → 70 |
| Streams, source | 2156.6 → 2009.3 | 62.2 → 66.2 | 17 → 66 |
| Editor, clean | 2068.2 → 2043.6 | 71.7 → 63.2 | 14 → 48 |
| Editor, test | 1916.3 → 2015.2 | 72.6 → 65.3 | 15 → 49 |
| Editor, source | 2136.8 → 2067.1 | 82.7 → 77.0 | 13 → 46 |

Compilation took 4.015 → 9.662 seconds. The native executable grew from
9,443,616 to 19,637,952 bytes. For each revision we charged one build
plus the first native launch, then compared that cost with the first
Dart launch. We used each launcher's warm median for later calls,
assuming the same case repeats.

## Where the time goes

With `dart run`, startup took the most time in all six cases on 89079f9
(77–82 ms). With AOT, Git checks and the remaining wait took the
most time on Streams (24–25 ms). The [Git code](../../lib/src/git_changes.dart)
skips `merge-base` when the base resolves to `HEAD`. Comparing different
commits can require more work. On Editor, building the graph cost the
most with AOT (31–33 ms). With no edits, Git spanned 52.5 ms but took
only 16.0 ms outside other work. AOT startup and package loading each
took longer on the new revision in all six cases.

The [timers](profile.dart) run in separate disposable copies. These tables
show medians of 20 warm processes in milliseconds. Startup runs from launch
to the first statement of `main` in `bin/affected_tests.dart`. Parent and
child use the system clock for that interval. A stopwatch measures later
phases.

**Git total** spans ref checks and the file comparison. It overlaps package
loading and graph construction. **Refs + wait** counts the initial checks
and the wait at `await pending` after graph construction. **Graph** covers
discovery, parsing and traversal. We sum each group within a sample before
taking the median. Adding Git total to the other columns would count
overlapping time twice.

| Change | CLI | Startup | Git total | Refs + wait | Packages | Graph |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Streams, clean | Dart | 78.7 → 78.8 | 74.9 → 57.7 | 42.6 → 25.5 | 19.7 → 21.7 | 12.1 → 10.9 |
| Streams, clean | AOT | 10.6 → 12.4 | 45.2 → 31.4 | 39.5 → 24.8 | 2.0 → 3.1 | 3.7 → 3.5 |
| Streams, test | Dart | 78.2 → 77.4 | 74.4 → 58.4 | 42.5 → 25.8 | 19.5 → 21.7 | 11.8 → 10.9 |
| Streams, test | AOT | 10.4 → 12.3 | 44.8 → 30.9 | 39.1 → 24.3 | 2.1 → 3.0 | 3.8 → 3.5 |
| Streams, source | Dart | 80.2 → 80.9 | 74.4 → 61.7 | 42.8 → 26.7 | 19.9 → 23.1 | 11.8 → 11.6 |
| Streams, source | AOT | 10.6 → 12.8 | 46.0 → 31.9 | 40.1 → 25.1 | 2.0 → 3.2 | 3.7 → 3.6 |
| Editor, clean | Dart | 82.6 → 82.1 | 80.0 → 76.9 | 25.8 → 27.2 | 29.8 → 30.1 | 76.0 → 68.3 |
| Editor, clean | AOT | 11.6 → 13.4 | 59.3 → 52.5 | 21.3 → 16.0 | 2.9 → 4.1 | 36.0 → 32.0 |
| Editor, test | Dart | 81.2 → 82.2 | 79.7 → 78.4 | 26.4 → 27.8 | 29.8 → 30.9 | 78.2 → 70.7 |
| Editor, test | AOT | 10.9 → 13.5 | 60.0 → 53.3 | 21.0 → 16.3 | 2.9 → 4.1 | 35.1 → 32.6 |
| Editor, source | Dart | 84.6 → 80.8 | 82.9 → 75.8 | 26.5 → 26.9 | 30.0 → 30.2 | 76.7 → 68.3 |
| Editor, source | AOT | 11.4 → 13.4 | 59.8 → 51.1 | 21.2 → 16.3 | 2.9 → 3.9 | 35.4 → 30.9 |

Discovery lists sources. Parse measures wall time for the initial file
reads and directive parsing across all workers. Walk builds the reverse
graph, resolves imports and reads additional directives as needed. Select
checks changes and follows reverse edges. JSON includes encoding, writing
and flushing stdout. The CSV also records setup and plan construction.

| Change | CLI | Discovery | Parse | Walk | Select | JSON |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Streams, clean | Dart | 1.33 → 1.33 | 6.04 → 5.83 | 4.60 → 3.76 | 0.82 → 0.85 | 1.55 → 1.51 |
| Streams, clean | AOT | 0.25 → 0.27 | 2.64 → 2.59 | 0.84 → 0.67 | 0.03 → 0.03 | 0.04 → 0.04 |
| Streams, test | Dart | 1.34 → 1.33 | 5.93 → 5.80 | 4.54 → 3.72 | 1.75 → 1.86 | 1.50 → 1.91 |
| Streams, test | AOT | 0.26 → 0.26 | 2.64 → 2.59 | 0.85 → 0.65 | 0.14 → 0.15 | 0.04 → 0.04 |
| Streams, source | Dart | 1.33 → 1.40 | 5.94 → 6.05 | 4.57 → 4.06 | 1.98 → 2.37 | 1.99 → 1.82 |
| Streams, source | AOT | 0.25 → 0.27 | 2.59 → 2.60 | 0.84 → 0.69 | 0.18 → 0.19 | 0.05 → 0.05 |
| Editor, clean | Dart | 12.55 → 11.92 | 33.08 → 33.27 | 30.77 → 24.83 | 0.89 → 1.45 | 1.98 → 2.11 |
| Editor, clean | AOT | 10.11 → 10.15 | 14.26 → 14.01 | 11.50 → 7.60 | 0.03 → 0.03 | 0.04 → 0.05 |
| Editor, test | Dart | 10.91 → 10.32 | 34.65 → 34.32 | 32.08 → 25.00 | 2.13 → 3.28 | 2.06 → 1.93 |
| Editor, test | AOT | 9.88 → 9.94 | 14.71 → 14.95 | 11.67 → 7.87 | 0.13 → 0.22 | 0.04 → 0.05 |
| Editor, source | Dart | 12.61 → 11.59 | 34.51 → 33.65 | 30.34 → 24.66 | 2.63 → 3.71 | 2.16 → 2.27 |
| Editor, source | AOT | 9.98 → 9.97 | 14.32 → 13.92 | 11.59 → 7.53 | 0.22 → 0.30 | 0.09 → 0.09 |

## Effect on a test run

The [historical runner samples](https://github.com/salasebas/affected_tests/blob/f62fa2b5c738ce3552f3dd42d05134832f159381/bench/results.json)
used selector `83d3655` with the same edits and expected test sets.
Dart used the median of five pairs. Flutter used one pair per edit with
four workers. Selected and full are runner times in milliseconds.

We estimated the combined time by adding the warm median on 89079f9 to
the earlier selected runner time for the same case. Savings compare these
estimates using unrounded selector times. We did not time selection and
execution together in this run.

| Change | Selected | Full | Est. with Dart | Est. with AOT | Savings |
| --- | ---: | ---: | ---: | ---: | ---: |
| Streams, test | 648 | 1301 | 808 | 693 | 14.27% |
| Streams, source | 1214 | 1286 | 1381 | 1261 | 8.70% |
| Editor, test | 2652 | 61542 | 2878 | 2716 | 5.63% |
| Editor, source | 54176 | 62920 | 54414 | 54243 | 0.31% |

Switching to AOT saved an estimated 14% on the Streams test edit and
0.31% on the Editor source edit, where running 181 files took over
54 seconds. On the Streams source edit, the estimate for AOT and 21 files
was only 25 ms below the full median. The five full runs ranged from
1206 to 1845 ms.

## Reproduce

Use a full clone containing `f62fa2b`, Git 2.50.1, Dart 3.14.0 and
Flutter 3.50.0. Set `FLUTTER_ROOT` to the SDK. Run from the repository
root. The driver restores disposable checkouts under
`build/startup80/build/bench/.cache` and can overwrite local edits there.

If the local commit `89079f9` is unavailable after a squash, you can run
`dart bench/startup/run.dart f62fa2b HEAD` after setup. First check
`git ls-tree HEAD bin lib pubspec.yaml`. `HEAD` reproduces the measured CLI
only if all three object IDs match `selectors.v1.inputs` from the original
`results.json`. You can substitute another ref for `HEAD` in both commands.

```text
040000 tree 070a6f6e590cd2793a40022ad264a881ce9fdece    bin
040000 tree ec55c8444334dd2c8e824094f3b96fc9baaab647    lib
100644 blob eadb97849d8d05ea68b49014fdf5855f5d29e152    pubspec.yaml
```

```sh
export PATH="$FLUTTER_ROOT/bin/cache/dart-sdk/bin:$FLUTTER_ROOT/bin:$PATH"
export PUB_CACHE="$PWD/build/startup80/pub-cache"
dart pub get
dart bench/startup/run.dart \
  f62fa2b5c738ce3552f3dd42d05134832f159381 \
  89079f912f272a0f3c4b09834f52b35407bf828d
```

The [project definitions](../run.dart) and [lockfiles](../locks) pin
the two checkouts. The driver pins each Git revision in the
[consumer lockfile](selector.lock). Both revisions share 19 hosted package
versions and checksums. The second makes `yaml` 3.1.4 a direct dependency
and [adds two packages](cli_util.lock), `cli_util` 0.6.2 and `ffi` 2.2.0.
The comparison includes those dependency changes and cannot isolate the
cost of a single code change.

The driver runs [`dart pub get --enforce-lockfile`](https://dart.dev/tools/pub/cmd/pub-get#--enforce-lockfile)
and [compiles](https://dart.dev/tools/dart-compile) with the resulting
package configuration. Both launchers run from the same
[consumer package](https://dart.dev/tools/dart-run#in-a-depended-on-package)
against the same absolute project path.

```sh
dart run affected_tests select --base "$commit" --root "$package"
"$selector" select --base "$commit" --root "$package"
```

Profiles use path dependencies on instrumented copies with the same
dependency graphs as the corresponding Git consumers. Before each run
we checked both locks, verified the entry timestamp and 11 phase markers,
and compiled both profiles to kernel files. The timed launches used
fresh consumers with separate
[kernel snapshots](https://github.com/dart-lang/sdk/blob/3.14.0/pkg/dartdev/lib/src/executable_compiler.dart#L228-L264).
Like [Hyperfine](https://github.com/sharkdp/hyperfine#intermediate-shell),
the driver skips the shell. Like [pyperf](https://pyperf.readthedocs.io/en/latest/run_benchmark.html#pyperf-architecture),
it runs processes sequentially. It reverses the order of the four
commands each round and checks the complete stdout text against the
first plan. The p95 is the value at rank `ceil(0.95 * n)` after sorting
the warm samples.

The driver prints a new output directory. Its [samples.csv](samples.csv)
records all 1,488 launches in execution order, in microseconds. `v0`
and `v1` follow argument order. Round zero is the first launch. Use `plain`
rows for elapsed time and `profile` for phases. `results.json` records
the Git inputs, compile times and summaries. The SHA-256 of `plans.json`
for both runs was
`6b20e0fa8de32508b1158f3cc4877ea4178dcdde281fd4abda79afd44cb1d759`.

To repeat the historical runner comparison, use the
[driver at 139c6c5](https://github.com/salasebas/affected_tests/blob/139c6c5c0a13161d54d279302ef682278e7bd686/bench/run.dart).
It has the same selector code as `83d3655` and runs the full Flutter
suite several times.

```sh
git clone --no-hardlinks --no-checkout . build/startup80/runner
cd build/startup80/runner
git switch --detach 139c6c5
dart pub get
dart bench/run.dart --suites
```
