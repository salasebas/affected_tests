# Changes outside the target package

Use `--isolated-packages` only when tests, subprocesses, and generators
cannot read unrelated packages at runtime. The default runs the whole suite
for unknown inputs. A stable lock and package tree alone cannot prove
that a sibling is safe to skip.

## Twenty commits outside cli_util

We replayed the [20 consecutive commits](history.json) before
[the cli_util fix](https://github.com/dart-lang/tools/commit/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d).
The default requested all four test files for every commit. Two `--ignore`
rules covered the newest commit's `pkgs/html/lib/dom.dart` and
`pkgs/html/test/dom_mutation_test.dart`. Isolation alone skipped 16 suites.
We reviewed the other four commits and added six exact paths to
`--isolated-packages` with `--ignore`. This combination skipped all 20
suites. We chose the paths after seeing the changes, so that result
does not predict how often they will help on future commits.

All times are medians in milliseconds with the minimum and maximum in
brackets. The `run` column includes planning.

| Options | Full runs | `select`, ms | `run`, ms |
| --- | ---: | ---: | ---: |
| Default | 20/20 | 2672 [2529, 2963] | 54770 [50524, 57514] |
| Two HTML paths | 19/20 | 2633 [2545, 2703] | 52403 [48341, 54899] estimate |
| Isolation | 4/20 | 2631 [2556, 2680] | 13501 [12143, 15528] |
| Isolation and six reviewed paths | 0/20 | 2751 [2665, 2843] | 3195 [3073, 3281] |

### Why the six paths are independent

All dependencies of [cli_util](https://github.com/dart-lang/tools/blob/0869afe6a420f4a19d4c3c057863f3066c2dc824/pkgs/cli_util/pubspec.yaml)
resolved outside this checkout. Its [tests](https://github.com/dart-lang/tools/tree/0869afe6a420f4a19d4c3c057863f3066c2dc824/pkgs/cli_util/test)
check SDK paths, temporary directories, system directories, and terminal
behavior. We found no reads of the changed packages. The package tree and
lock digest stayed fixed.

The combined run used the same six paths on every commit.
The `combinedIgnore` list in [history.json](history.json) names each one.

- The [sigstore workflow](https://github.com/dart-lang/tools/blob/a7900cbeb86be60d7ede1abec942a6cf78a9664f/.github/workflows/sigstore.yaml)
  runs conformance tests for `sigstore`. The [cli_util workflow](https://github.com/dart-lang/tools/blob/0869afe6a420f4a19d4c3c057863f3066c2dc824/.github/workflows/cli_util.yaml)
  has its own triggers and runs in `pkgs/cli_util`.
- The [boring workflows](https://github.com/dart-lang/tools/commit/038f37c8c12082817b9e7234aff97bb8733541c2)
  build and check native binaries for `boring`. Their [generator](https://github.com/dart-lang/tools/blob/038f37c8c12082817b9e7234aff97bb8733541c2/pkgs/boring/tool/regenerate_hashes.dart)
  writes `pkgs/boring/lib/src/hook_helpers/hashes.dart`. Ignoring just the
  two workflow files still leaves a full plan for the generator.
- The [source_span lint](https://github.com/dart-lang/tools/commit/27a2c1dc64e49f71c985a2560b9c2f07b00b47fd)
  applies to the checkout's copy. Pub resolved `source_span` 1.10.2 from
  its hosted cache. [cli_util's analyzer settings](https://github.com/dart-lang/tools/blob/0869afe6a420f4a19d4c3c057863f3066c2dc824/pkgs/cli_util/analysis_options.yaml)
  include `dart_flutter_team_lints`.
- The [sigstore license](https://github.com/dart-lang/tools/commit/8feaad7f608158d5fe08a2bd273d4f0fccbba505)
  belongs to a package absent from the target's resolution. The tests
  never read that file.

## Six specific changes

We compared each [commit in #77](https://github.com/salasebas/affected_tests/issues/77)
with its first parent. The [raw results](results.json) list each reason,
ignore pattern, changed path, test file, and timing. The default ran every
file. Combining the two options selected the same files as the scoped
ignores in all six cases.

| Commit | Target | Files with ignores | Files with isolation | Full suite, ms | After ignores, ms |
| --- | --- | ---: | ---: | ---: | ---: |
| [Sibling app](https://github.com/felangel/bloc/commit/57a02264a155b6146deffbce7c0f19a4d8b2bbb5) | bloc_test | 0/5 | 0/5 | 3589 [3455, 3734] | Skipped |
| [Docs rename](https://github.com/felangel/bloc/commit/99700429111dadd642c11853031aa0f606a379be) | bloc_test | 0/4 | 4/4 | 3759 [3398, 4305] | Skipped |
| [Shared workspace](https://github.com/felangel/bloc/commit/078e69bb6d8aa215c5f77734732b3e46fcf15182) | bloc_test | 5/5 | 5/5 | 3568 [3409, 4573] | Full |
| [Local matcher](https://github.com/dart-lang/test/commit/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e) | checks | 2/16 | 16/16 | 4416 [3586, 5299] | 4076 [2985, 5711] |
| [Runtime example](https://github.com/dart-lang/test/commit/cd776c8b24fb2856782490dac69bbb0381095687) | checks | 16/16 | 16/16 | 4649 [3226, 5033] | Full |
| [Source and changelog](https://github.com/dart-lang/tools/commit/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d) | cli_util | 2/5 | 5/5 | 2172 [1915, 3592] | 1410 [1000, 1909] |

The next table estimates the cost of planning and running each suite.

| Commit | Default | Ignore | Isolation | Both |
| --- | ---: | ---: | ---: | ---: |
| Sibling app | 3728 [3595, 3969] | 146 [117, 164] | 145 [114, 167] | 152 [133, 155] |
| Docs rename | 3988 [3573, 4479] | 192 [158, 217] | 3934 [3575, 4468] | 184 [166, 224] |
| Shared workspace | 3749 [3528, 4776] | 3735 [3539, 4743] | 3695 [3534, 4785] | 3694 [3512, 4701] |
| Local matcher | 4530 [3707, 5417] | 4191 [3091, 5863] | 4541 [3701, 5407] | 4211 [3106, 5854] |
| Runtime example | 4741 [3323, 5135] | 4743 [3328, 5131] | 4744 [3319, 5126] | 4743 [3312, 5164] |
| Source and changelog | 2283 [2038, 3710] | 1510 [1116, 2033] | 2272 [2036, 3715] | 1516 [1115, 2021] |

For `bloc_test`, the sibling example entry point and the docs site have no
imports or file reads in the [target tests](https://github.com/felangel/bloc/tree/57a02264a155b6146deffbce7c0f19a4d8b2bbb5/packages/bloc_test/test).
The [sibling app](https://github.com/felangel/bloc/blob/57a02264a155b6146deffbce7c0f19a4d8b2bbb5/packages/hydrated_bloc/example/pubspec.yaml)
has its own manifest outside the target's resolution. A matching
`--full-on` still forces all five files.

The docs change moves four files and updates the site's Astro configuration.
Ignoring only one end of the moves leaves a full plan. Ignoring both ends
and that configuration skips the suite. Adding `--full-on` for either end
forces the full suite even when the ignore matches.

Ignoring the Flutter counter README leaves a full plan. That commit also
changes the root workspace manifest. Use `--full-on pubspec.yaml` to name
that shared input in the reason. Keep unknown inputs and assets in scope.

Ignoring only the matcher changelog preserves the [local dependency](https://github.com/dart-lang/test/blob/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e/pubspec.yaml).
Both selected files start child processes. One
[runs the examples](https://github.com/dart-lang/test/blob/cd776c8b24fb2856782490dac69bbb0381095687/pkgs/checks/test/example_test.dart),
and the other [checks fixes](https://github.com/dart-lang/test/blob/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e/pkgs/checks/test/fix_data_test.dart).
The timing ranges overlap despite the drop in file count. The second
`checks` commit edits a runtime example. Ignoring its changelog still
runs everything. Keep `pkgs/checks/example/**` in scope for that target.

For `cli_util`, ignoring the changelog with or without isolation selected
the keys and select dialog tests. We restored the parent's `keys.dart`
and kept the
[upstream regression tests](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/cli_util/test/keys_test.dart).
Only the changelog and new test file differed from the parent, so the
selector chose `test/keys_test.dart` alone. Both runs reported the same
five failing tests for split escape sequences. We set a two-second timeout
for this check because the old stream can leave reads pending. We excluded
these failures from the timings.

## Reproduce the measurements

Use Git and Flutter 3.50.0 with Dart 3.14.0. Run these commands at the
repository root with network access.

```sh
dart pub get
mkdir -p build/mono77
dart compile exe bin/affected_tests.dart -o build/mono77/selector
dart bench/monorepo/history.dart
dart bench/monorepo/replay.dart
```

The scripts write `history.json` and `results.json` under `build/mono77/`.
Compare each generated lock's SHA-256 with the published digest. The
upstream projects leave these locks untracked. A fresh resolution can
differ. The scripts check that each digest stays fixed during measurement.

We ran five rounds on macOS 26.7.3 alongside other Dart and Flutter jobs.
Each round reversed the previous order of the compiled `select` commands.
All measurements include process startup and exclude checkout and
dependency resolution.

For the history, we also alternated the three measured `run` variants
at each commit. Each invocation used `run --base HEAD^ [options] -- dart test -r json`.
We timed the complete process and matched its plan against `select`.
Each full run passed 165 tests across the same four files. Empty selections
produced no test output. We summed the 20 times at each sample index.
For the two HTML ignores, we measured planning and estimated execution
by reusing the combined run on the newest commit and the default runs
on the other 19.

For the six specific changes, we alternated full and selected suites.
We ran `dart test -r json` once per distinct nonempty test set per round
and checked the files, test counts, and exit status. Each estimate adds
the planning time and the matching suite time at the same sample index.
An empty selection costs only planning time. Shared host load and caches
affect the timings.
