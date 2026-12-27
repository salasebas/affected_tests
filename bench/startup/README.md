# Cost of one selection

Reuse a compiled CLI for repeated selections. At `556a412`, the
native executable beat `dart run` in all 240 warm pairs. The median saving
per pair was 138 to 211 ms on stream_transform and 185 to 204 ms on AppFlowy
Editor. Compiling took 4.78 seconds and paid off after an estimated 8 to
21 calls. For one call without a binary, `dart run` was faster than
compiling first.

The [100 ms target](https://github.com/salasebas/affected_tests/issues/80)
held for 232 of 240 warm native calls, up from 186 at `f62fa2b`. The slowest
took 155 ms. No warm `dart run` call met the target. The machine ran other
work during this window, so compare the two revisions rather than the
absolute times.

## Warm selections

Arrows show [f62fa2b](https://github.com/salasebas/affected_tests/tree/f62fa2b5c738ce3552f3dd42d05134832f159381)
→ `556a412` in milliseconds. Dart uses `dart run affected_tests` with a
locked Git dependency. AOT uses the same CLI compiled ahead of time.
Each cell covers 40 warm processes per revision. Each process builds its
own graph. Only the phase timings below use instrumentation.

| Change | Files | Dart median | Dart p95 | AOT median | AOT p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Streams, clean | 0/22 | 213.4 → 197.9 | 260.1 → 241.7 | 74.1 → 56.7 | 93.3 → 73.5 |
| Streams, test | 1/22 | 321.6 → 291.5 | 449.0 → 431.6 | 105.5 → 80.9 | 173.5 → 116.7 |
| Streams, source | 21/22 | 214.4 → 194.0 | 232.5 → 210.8 | 72.2 → 56.0 | 80.6 → 63.7 |
| Editor, clean | 0/196 | 276.5 → 263.4 | 301.8 → 294.4 | 81.3 → 76.4 | 95.1 → 84.0 |
| Editor, test | 1/196 | 285.7 → 278.6 | 339.0 → 343.0 | 86.7 → 79.8 | 116.5 → 97.4 |
| Editor, source | 181/196 | 305.0 → 291.7 | 340.4 → 341.7 | 91.1 → 84.1 | 108.2 → 99.6 |

All six cases compare the working tree with **base equal to HEAD**.
The [Git code](../../lib/src/git_changes.dart) skips `git merge-base` here.
With `--base HEAD~1` and committed edits, 20 more AOT pairs gave median
differences of +0.6 ms on Streams and −6.1 ms on Editor. The test edit appends a newline. The source edit inverts the
`asyncWhere` predicate in stream_transform or increments
`PathExtensions.next` by two in AppFlowy Editor. No case uses
`--check-extensions`.

Within each case, all invocations returned the same plan text, including
the reason, changed paths and sorted test list. The [driver](run.dart)
checks the expected sets against the
[stream imports](../streams/README.md#why-these-files) and
[unrelated editor tests](../path_unrelated.txt).

The driver reverses the launch order every round. Over 40 rounds, the
median paired AOT saving at `556a412` was 15.4 to 25.5 ms on Streams and
6.7 to 9.0 ms on Editor. It won 226 of 240 AOT pairs and 202 of 240 Dart
pairs. Its largest losses, 21.9 ms with AOT and 202.7 ms with Dart, came in
the same round of the Editor test edit.

## First launch and build cost

Cold means the first process in a fresh consumer after Pub resolved
dependencies. Each Dart consumer builds its own kernel snapshot on that
call. AOT starts with an existing executable. The OS keeps its file cache.
The first two timing columns show one launch per revision in milliseconds.

| Change | Dart first | AOT first | Calls to break even |
| --- | ---: | ---: | ---: |
| Streams, clean | 2160.5 → 2194.5 | 63.7 → 53.4 | 20 → 20 |
| Streams, test | 3837.3 → 3542.2 | 117.0 → 84.5 | 6 → 8 |
| Streams, source | 2185.8 → 2135.3 | 72.6 → 57.5 | 20 → 21 |
| Editor, clean | 2266.9 → 2190.1 | 83.3 → 78.5 | 14 → 16 |
| Editor, test | 2400.6 → 2330.0 | 99.5 → 82.6 | 14 → 14 |
| Editor, source | 2252.1 → 2239.4 | 78.0 → 72.4 | 13 → 14 |

Compilation took 4.70 → 4.78 seconds. The native executable grew from
9,443,616 to 9,706,272 bytes. For each revision we charged one build
plus the first native launch, then compared that cost with the first
Dart launch. We used each launcher's warm median for later calls,
assuming the same case repeats.

## Where the time goes

At `556a412`, startup or graph construction took the most time with
`dart run`, not counting overlapped Git work. With AOT, Git checks and the remaining wait took the most on
Streams (29 to 41 ms), and building the graph took the most on Editor
(35 to 46 ms). Git total fell by 17 to 25 ms on Streams and 9 to 12 ms on
Editor with AOT. Package loading took about 1 ms longer.

The [timers](profile.dart) run in separate disposable copies. The table
shows medians of 20 warm processes in milliseconds. Startup runs from launch
to the first statement of `main` in `bin/affected_tests.dart`. Parent and
child use the system clock for that interval. A stopwatch measures later
phases.

**Git total** spans ref checks and the file comparison. It overlaps package
loading and graph construction. **Refs + wait** counts the initial checks
and the wait at `await pending` after graph construction. **Graph** covers
discovery, parsing and traversal. We sum each group within a sample before
taking the median. Adding Git total to the other columns would count
overlapping time twice. The [samples](samples.csv) split these groups further.

| Change | CLI | Startup | Git total | Refs + wait | Packages | Graph |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Streams, clean | Dart | 107.2 → 106.4 | 123.7 → 99.4 | 68.5 → 44.9 | 32.5 → 38.1 | 22.4 → 20.0 |
| Streams, clean | AOT | 17.2 → 16.9 | 75.2 → 50.4 | 66.8 → 40.5 | 2.9 → 4.3 | 5.3 → 5.1 |
| Streams, test | Dart | 88.2 → 88.6 | 86.4 → 69.1 | 48.6 → 31.8 | 23.7 → 27.4 | 14.2 → 12.9 |
| Streams, test | AOT | 12.6 → 12.3 | 55.4 → 37.9 | 48.8 → 30.2 | 2.3 → 3.4 | 4.0 → 4.2 |
| Streams, source | Dart | 88.8 → 87.1 | 83.1 → 66.8 | 47.7 → 29.4 | 22.6 → 25.2 | 13.2 → 12.0 |
| Streams, source | AOT | 12.2 → 12.2 | 52.9 → 36.1 | 46.9 → 28.8 | 2.1 → 3.3 | 3.9 → 3.9 |
| Editor, clean | Dart | 95.8 → 95.2 | 119.8 → 120.2 | 38.4 → 39.0 | 44.9 → 47.7 | 120.4 → 107.8 |
| Editor, clean | AOT | 14.8 → 14.7 | 84.4 → 73.9 | 30.4 → 22.3 | 3.7 → 5.3 | 50.8 → 46.1 |
| Editor, test | Dart | 87.1 → 84.0 | 90.3 → 80.5 | 30.0 → 29.0 | 31.9 → 32.0 | 90.7 → 77.0 |
| Editor, test | AOT | 12.1 → 12.3 | 65.1 → 56.1 | 21.7 → 16.9 | 3.0 → 4.0 | 40.0 → 35.2 |
| Editor, source | Dart | 90.1 → 89.8 | 102.8 → 92.2 | 33.2 → 34.1 | 36.9 → 36.7 | 104.2 → 86.2 |
| Editor, source | AOT | 14.3 → 13.1 | 75.3 → 62.9 | 28.4 → 19.2 | 3.3 → 4.6 | 42.9 → 39.6 |

## Effect on a test run

The [historical runner samples](https://github.com/salasebas/affected_tests/blob/f62fa2b5c738ce3552f3dd42d05134832f159381/bench/results.json)
used the same edits and expected test sets. Dart used the median of five
pairs. Flutter used one pair per edit with four workers. We added the warm
median at `556a412` to the selected runner time. Times are in milliseconds.
Savings compare the two estimates.

| Change | Selected | Full | Est. with Dart | Est. with AOT | Savings |
| --- | ---: | ---: | ---: | ---: | ---: |
| Streams, test | 648 | 1301 | 939 | 729 | 22.42% |
| Streams, source | 1214 | 1286 | 1408 | 1270 | 9.80% |
| Editor, test | 2652 | 61542 | 2931 | 2732 | 6.78% |
| Editor, source | 54176 | 62920 | 54468 | 54260 | 0.38% |

Switching to AOT saved an estimated 22% on the Streams test edit and
0.38% on the Editor source edit, where running 181 files took over
54 seconds.

## Reproduce

Use a full clone containing `f62fa2b`, Git 2.50.1, Dart 3.14.0 and
Flutter 3.50.0. Set `FLUTTER_ROOT` to the SDK. Run from the repository
root. The driver restores disposable checkouts under
`build/startup80/build/bench/.cache` and can overwrite local edits there.

[Fetch the PR history](../README.md#replay-the-measured-revision) to
recover both revisions. To test your current `HEAD`, stay in your original
checkout and replace the last command with `dart bench/startup/run.dart f62fa2b HEAD`.

```sh
export PATH="$FLUTTER_ROOT/bin/cache/dart-sdk/bin:$FLUTTER_ROOT/bin:$PATH"
export PUB_CACHE="$PWD/build/startup80/pub-cache"
dart pub get
dart bench/startup/run.dart \
  f62fa2b5c738ce3552f3dd42d05134832f159381 \
  556a412578afca4c08bb59d4dd1dc025587ec7a5
```

The [project definitions](../run.dart) and [lockfiles](../locks) pin
the two checkouts. The driver pins each Git revision in the
[consumer lockfile](selector.lock). Both revisions share every hosted
package version and checksum.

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
dependency graphs as the corresponding Git consumers. The driver stops if
the graphs differ or a phase marker is missing or out of order. The timed
launches used fresh consumers with separate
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
the Git inputs, compile times and summaries.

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
