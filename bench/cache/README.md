# Reusing the dependency graph across local edits

Keep rebuilding the graph. In [#79](https://github.com/salasebas/affected_tests/issues/79),
hits saved graph work, but neither project showed a repeatable reduction
in selection time. A cache also risks stale edges.

## Time to get 14 plans

Each [round](runs.csv) sums 14 separate CLI processes per side. Times are
median milliseconds with minimum and maximum across seven rounds. The last
column gives the two-sided exact rank-sum test result for round totals.

| Project | Fresh | Reuse | p |
| --- | ---: | ---: | ---: |
| stream_transform | 1310 (1191 to 1609) | 1358 (1215 to 1722) | 0.90 |
| AppFlowy Editor | 1953 (1745 to 2561) | 2102 (1874 to 2689) | 0.32 |

Git runs during graph construction. After an unchanged hit,
[`await pending`](../../lib/src/plan.dart) still took 69 to 82 ms on
stream_transform and 76 to 89 ms on AppFlowy in three separate profiles.
On unchanged AppFlowy runs, median graph time fell from 70.13 to 29.55 ms.
The complete command took 145.00 ms fresh and 144.92 ms with reuse.

## When the graph alone breaks even

Divide the mean extra graph time on a miss by the sum of that cost and
the mean time saved on a hit. We paired each command with its fresh run.
The CLI timings vary too much to establish a break-even hit rate for the
whole command.

| Project | Saved per hit | Cost per miss | Break-even | Observed hits |
| --- | ---: | ---: | ---: | ---: |
| stream_transform | 4.87 ms | 2.40 ms | 33% | 42/98 |
| AppFlowy Editor | 37.07 ms | 20.63 ms | 36% | 35/98 |

Median costs in milliseconds include reading and verifying the cache,
checking inputs and restoring reverse edges on an unchanged checkout.
The write column measures replacement after a test edit.

| Project | Read | Validate | Restore | Write | Largest cache in bytes |
| --- | ---: | ---: | ---: | ---: | ---: |
| stream_transform | 0.36 | 1.08 | 0.04 | 1.10 | 25,858 |
| AppFlowy Editor | 4.92 | 23.46 | 0.86 | 10.65 | 461,320 |

Through graph construction, median peak RSS on AppFlowy was 25.36 MiB fresh,
20.36 MiB on an unchanged hit and 47.11 MiB after an import change with reuse.
The corresponding figures on stream_transform were 17.02, 15.45 and
17.75 MiB. Replacement temporarily keeps both files on disk.

## What the replay checked

All 392 AOT `select` commands succeeded. Each of 196 pairs produced identical
stdout, including mode, reason and sorted test paths. The [replay](replay.dart)
reverses command order each round and compares these states in sequence.

1. Start without a cache, repeat unchanged, edit a function body, then
   restore it and edit a single test.
2. Add an unreferenced library. Import it in the edited test. The plan
   changes from full to one test.
3. Map the local package to `lib/src/` to break resolution and force
   a full plan. Restore the original mapping.
4. Rename the test, then delete it. Restore the checkout, switch to a
   branch at the previous commit, then switch back.
5. Flip one bit in the cache, rebuild, then confirm the next read hits.

The [prototype](cache.inc) stores resolved paths, reverse edges and
directives. It verifies a checksum and hashes both pub configuration
files. Like [Cargo](https://doc.rust-lang.org/cargo/reference/build-scripts.html#rerun-if-changed),
it checks modification times. It also checks sizes and change times with
[Dart FileStat](https://api.dart.dev/dart-io/FileStat-class.html).
It parses edited files again and rebuilds if directives, paths or resolution
change. Unresolved imports prevent writes.

[Git](https://git-scm.com/docs/racy-git) reads file contents when timestamps
are ambiguous. This prototype skips that read. Same-size edits within one
timestamp tick can leave stale edges. So can changes to external dependency
files or nested manifests. The replay assumes one writer, one package and
the standard test directory.

## Reproduce on macOS

Run at the repository root in a regular shell with Git, Dart and Flutter.
The shell profiler inherits Git settings, so leave `GIT_DIR` and
`GIT_WORK_TREE` unset. The scripts use
BSD sed on disposable copies under `build/cache79`. Preparation uses the
[benchmark revisions](../run.dart) and [lockfiles](../locks).

```sh
dart pub get
dart bench/cache/prepare.dart
bash bench/cache/compile.sh
dart bench/cache/replay.dart
bash bench/cache/profile.sh
```

The replay writes `build/cache79/runs.csv`. The `us` column covers launch
through exit. The `graph_us` column includes source discovery. The replay
excludes edits, dependency setup, checkout and test execution.

Selector `83d3655` ran with Dart 3.14.0 and Flutter 3.50.0 on a shared
18-core Mac. The one-minute load average was 18.81 at the start and 18.80
at the end. Other benchmarks ran concurrently.
