# Changes outside the target package

The default ran the full suite on all 26 commits. In the `cli_util` history,
`--isolated-packages` alone skipped 16 of 20 suites. Narrow `--ignore` rules
reduced four of the six individual plans. All 104 plans kept the modes,
reasons, and files from the [earlier replay](https://github.com/salasebas/affected_tests/issues/77#issuecomment-8088716393).

These timings compare existing options on one compiled selector. Each
command targeted one package. The [workspace replay](workspace.md)
tests the change to `--workspace` with `--isolated-packages`.

Use isolation only when tests, subprocesses, and generators cannot read
unrelated packages at runtime. A stable lock and package tree alone cannot
prove that a sibling is safe to skip.

## Twenty commits outside cli_util

We replayed the [20 consecutive commits](history.json) before
[the cli_util fix](https://github.com/dart-lang/tools/commit/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d).
Every full run passed 165 tests in the same four files. Two `--ignore`
rules covered the newest commit's `pkgs/html/lib/dom.dart` and
`pkgs/html/test/dom_mutation_test.dart`. For the combined run, we replaced
the two HTML ignores with six paths and turned on isolation. We chose
those paths after reviewing the four commits where isolation alone still
requested a full run. Skipping all 20 suites does not predict how often
the rules will help on future commits.

The table shows totals for the 20 commits. Times throughout this report
are medians of five rounds in milliseconds with the minimum and maximum
in brackets. Each `run` includes planning.

| Options | Full runs | `select`, ms | `run`, ms |
| --- | ---: | ---: | ---: |
| Default | 20/20 | 1296 [1260, 1306] | 36377 [36309, 38414] |
| Two HTML paths | 19/20 | 1287 [1250, 1300] | 34513 [34304, 34585] |
| Isolation | 4/20 | 1316 [1285, 1323] | 8455 [8228, 8489] |
| Isolation and six reviewed paths | 0/20 | 1318 [1295, 1336] | 1407 [1311, 1485] |

For each option, sum the 20 `runMs` values at each sample index in
[history.json](history.json). The default totals are 38414, 36377, 36507,
36352, and 36309 ms. The middle value after sorting is 36377 ms.
Use the same calculation for `planMs`. Planning times overlap across
the four options. Skipping test processes accounts for the large
differences in `run`.

### Why we ignored these six paths

All dependencies of [cli_util](https://github.com/dart-lang/tools/blob/0869afe6a420f4a19d4c3c057863f3066c2dc824/pkgs/cli_util/pubspec.yaml)
resolved outside this checkout. Its [tests](https://github.com/dart-lang/tools/tree/0869afe6a420f4a19d4c3c057863f3066c2dc824/pkgs/cli_util/test)
check SDK paths, temporary directories, system directories, and terminal
behavior. We found no reads of the changed packages. The package tree and
lock digest stayed fixed.

The combined run used the same `combinedIgnore` list on every commit.
Each full plan reports the first path that still requires the suite.

- [`.github/workflows/sigstore.yaml`](https://github.com/dart-lang/tools/blob/a7900cbeb86be60d7ede1abec942a6cf78a9664f/.github/workflows/sigstore.yaml)
  runs conformance tests for `sigstore`. The [cli_util workflow](https://github.com/dart-lang/tools/blob/0869afe6a420f4a19d4c3c057863f3066c2dc824/.github/workflows/cli_util.yaml)
  has its own triggers and runs in `pkgs/cli_util`.
- The [boring workflows](https://github.com/dart-lang/tools/commit/038f37c8c12082817b9e7234aff97bb8733541c2)
  build and check native binaries for `boring`. The reason names
  `.github/workflows/boring.yaml` first, then `boring_binaries.yaml` after
  the first ignore. Ignoring both still leaves a full plan for the
  [`pkgs/boring/tool/regenerate_hashes.dart`](https://github.com/dart-lang/tools/blob/038f37c8c12082817b9e7234aff97bb8733541c2/pkgs/boring/tool/regenerate_hashes.dart)
  generator.
- [`pkgs/source_span/analysis_options.yaml`](https://github.com/dart-lang/tools/commit/27a2c1dc64e49f71c985a2560b9c2f07b00b47fd)
  applies to the checkout's copy. Pub resolved `source_span` 1.10.2 from
  its hosted cache. [cli_util's analyzer settings](https://github.com/dart-lang/tools/blob/0869afe6a420f4a19d4c3c057863f3066c2dc824/pkgs/cli_util/analysis_options.yaml)
  include `dart_flutter_team_lints`.
- [`pkgs/sigstore/LICENSE`](https://github.com/dart-lang/tools/commit/8feaad7f608158d5fe08a2bd273d4f0fccbba505)
  belongs to a package absent from the target's resolution. The tests
  do not read that file.

## Six specific changes

We compared each [commit in #77](https://github.com/salasebas/affected_tests/issues/77)
with its first parent. The [raw results](results.json) list each reason,
ignore pattern, changed path, test file, and timing. The default ran all
six suites in full. Isolation alone ran five in full. Scoped ignores and
the combined options each ran two in full and selected the same files
in all six cases.

We timed `dart test -r json` directly and alternated the full suite and
each nonempty subset. The first full suite took the longest in every
case. We kept those samples.

| Commit | Target | Files with ignores | Files with isolation | Full suite, ms | After ignores, ms |
| --- | --- | ---: | ---: | ---: | ---: |
| [Sibling app](https://github.com/felangel/bloc/commit/57a02264a155b6146deffbce7c0f19a4d8b2bbb5) | bloc_test | 0/5 | 0/5 | 2991 [2950, 5167] | Skipped |
| [Docs rename](https://github.com/felangel/bloc/commit/99700429111dadd642c11853031aa0f606a379be) | bloc_test | 0/4 | 4/4 | 2931 [2924, 5077] | Skipped |
| [Shared workspace](https://github.com/felangel/bloc/commit/078e69bb6d8aa215c5f77734732b3e46fcf15182) | bloc_test | 5/5 | 5/5 | 2945 [2940, 5085] | Full |
| [Local matcher](https://github.com/dart-lang/test/commit/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e) | checks | 2/16 | 16/16 | 2059 [2037, 4489] | 1835 [1830, 1857] |
| [Runtime example](https://github.com/dart-lang/test/commit/cd776c8b24fb2856782490dac69bbb0381095687) | checks | 16/16 | 16/16 | 2147 [2040, 4725] | Full |
| [Source and changelog](https://github.com/dart-lang/tools/commit/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d) | cli_util | 2/5 | 5/5 | 1730 [1714, 3881] | 827 [819, 836] |

We also timed the compiled `run` command end to end. Each cell summarizes
the five `runMs` samples in milliseconds. Even a command that skips the
suite starts the CLI and computes a plan.

| Commit | Default | Ignore | Isolation | Both |
| --- | ---: | ---: | ---: | ---: |
| Sibling app | 3027 [3008, 3041] | 79 [66, 82] | 70 [67, 75] | 66 [63, 67] |
| Docs rename | 3003 [2997, 3043] | 81 [81, 82] | 3000 [2990, 3058] | 80 [66, 83] |
| Shared workspace | 3014 [2995, 3016] | 3008 [3005, 3018] | 3007 [2998, 3031] | 3009 [3006, 3012] |
| Local matcher | 2203 [2130, 2213] | 1993 [1974, 2064] | 2256 [2190, 2287] | 2006 [1974, 2061] |
| Runtime example | 2124 [1906, 2205] | 2032 [1897, 2250] | 1924 [1895, 2196] | 1957 [1895, 2163] |
| Source and changelog | 1809 [1786, 1837] | 910 [898, 958] | 1803 [1800, 1812] | 908 [889, 933] |

### Why the file counts differ

The [tests in bloc_test](https://github.com/felangel/bloc/tree/57a02264a155b6146deffbce7c0f19a4d8b2bbb5/packages/bloc_test/test)
neither import nor read the sibling example entry point or the docs site.
The [sibling app](https://github.com/felangel/bloc/blob/57a02264a155b6146deffbce7c0f19a4d8b2bbb5/packages/hydrated_bloc/example/pubspec.yaml)
has its own manifest outside the target's resolution. A matching
`--full-on` forced all five files even with both isolation and an exact
ignore for the same entry point.

The docs change moves four files and updates the site's Astro configuration.
In both directions, the plan listed the eight old and new paths and
`docs/astro.config.mjs`. Ignoring all nine paths skipped the suite. Omitting
either glob restored a full plan that named that directory's
`configuration.mdx`. A matching `--full-on` for either end took priority
over both ignores and isolation.

Ignoring the Flutter counter README still left a full plan for
`examples/flutter_counter/analysis_options.yaml`. The same commit changed
the shared root manifest. With `--full-on pubspec.yaml`, the reason named
that manifest. Keep shared configuration, unknown inputs, and assets in scope.

Ignoring only the matcher changelog kept the [local dependency](https://github.com/dart-lang/test/blob/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e/pubspec.yaml)
in scope. The two selected files passed 85 of the full suite's 495 tests.
Both start child processes. [example_test.dart](https://github.com/dart-lang/test/blob/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e/pkgs/checks/test/example_test.dart)
runs the examples and [fix_data_test.dart](https://github.com/dart-lang/test/blob/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e/pkgs/checks/test/fix_data_test.dart)
runs `dart fix`. Selecting two of 16 files reduced the median `run` time
by 210 ms.

The next `checks` commit changed the runtime example
`pkgs/checks/example/string/string/starts_with.dart`. Ignoring the
changelog still ran all 16 files. The four timing ranges overlap.
Use `--full-on 'pkgs/checks/example/**'` to protect those runtime inputs.

### Five failures in cli_util

With the fix in place, all 172 tests passed. Ignoring the changelog
selected `test/keys_test.dart` and `test/select_dialog_test.dart`, with or
without isolation. All 149 tests in those files passed.

We then restored the parent's `keys.dart` and kept the
[upstream regression tests](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/cli_util/test/keys_test.dart).
Only the changelog and new test file differed from the parent. The
default and isolation alone still selected all five files. Ignoring the
changelog selected only `test/keys_test.dart`.

The full suite passed 167 tests and the single file passed two. Both
reported the same five named failures for split escape sequences. We
checked the names and exit codes with direct `dart test` calls and with
`run` in the default and combined configurations. The old stream can
leave reads pending, so this check used a two-second timeout per test.
The `regression` entry in [results.json](results.json) records the five
names and direct test times. The tables exclude these deliberate failures.

## Reproduce the measurements

We compiled the selector at `89079f912f272a0f3c4b09834f52b35407bf828d`
and used the benchmark scripts at `897c28ae36b0c880ec8d5d0b901930b14fe32a00`.
If a squash removed those local commits, use the scripts in this directory.
Check the selector sources with `git ls-tree HEAD bin lib pubspec.yaml`
in a clean checkout. The output should match these three objects.

```text
040000 tree 070a6f6e590cd2793a40022ad264a881ce9fdece	bin
040000 tree ec55c8444334dd2c8e824094f3b96fc9baaab647	lib
100644 blob eadb97849d8d05ea68b49014fdf5855f5d29e152	pubspec.yaml
```

Run the following commands at the repository root with Git, Flutter
3.50.0, and Dart 3.14.0. Start with a fresh `build/mono77` directory.
The scripts fetch the pinned commits and modify the disposable checkouts.

```sh
dart pub get
mkdir -p build/mono77
dart compile exe bin/affected_tests.dart -o build/mono77/selector
dart bench/monorepo/history.dart
dart bench/monorepo/replay.dart
```

Compare the `sha256` fields in the generated JSON files under
`build/mono77/` with the published digests. The upstream projects leave
these locks untracked. Fresh resolutions can differ. We reused the seven
verified locks and added `--offline --enforce-lockfile` to the scripts'
`pub get` commands. The selector lock's SHA-256 was
`62f2e7addc3f388e8dd1d9ecc4bf334ce7e7e76b9da53f27e7d36dc34b7a193f`.
It lists `yaml` as transitive. The selector declares it directly. All 49
resolved dependency versions matched the lock, including `yaml` 3.1.4.

For the extra reverse check, use a disposable copy of
`build/mono77/9970042`. Run `git restore --source=HEAD^ --staged --worktree -- docs`
at its root. From `packages/bloc_test`, repeat the [rename checks](replay.dart)
with `--base HEAD`. Use the three ignores in [results.json](results.json).
Omit each glob in turn, then force each glob over all three ignores.
Repeat with isolation. For the sibling check, use its exact ignore path
as `--full-on` with both options enabled.

### What the timers include

We ran this replay separately from other benchmarks on macOS 26.7.3 with
18 logical CPUs. At each commit, [history.dart](history.dart) and
[replay.dart](replay.dart) reversed the order of the four options on
alternate rounds. Five rounds across 26 commits gave 520 `select` and
520 `run` samples. The timers include process startup and exclude
checkout, dependency resolution, and compilation of the selector.

- `planMs` times `select --base HEAD^` and decoding its JSON.
- `runMs` times the complete `run --base HEAD^ [options] -- dart test -r json`
  process. Each plan must match `select`. Of the 520 commands, 290 ran
  full suites, 20 ran subsets, and 210 produced no test output.
- `fullMs` and `selectedMs` time separate `dart test` processes in the six
  individual cases. These 40 samples never enter the `runMs` calculation.

The scripts check the plan reason and files against the published JSON.
Pass counts include repeated tests. The [test result reader](../test_results.dart)
checks the exit status and compares each selected file's test names,
positions, outcomes, and repetition counts with the full suite.
