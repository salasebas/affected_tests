# Selector baseline

[Run the check](README.md) with `dart run bench/run.dart`.
This run used [selector 556a412](https://github.com/salasebas/affected_tests/tree/556a412578afca4c08bb59d4dd1dc025587ec7a5),
Dart 3.14.4, Flutter 3.50.4, Git 2.50.1, and macOS 26.7.3 on arm64
with 18 logical CPUs. Other jobs shared the machine.

## Defect checks

Each row is one pair from `build/bench/results.json`. All clean suites
passed. No defect fell back to a full plan. The full run came first.
These observations cannot establish a speedup. The Flutter test
processes accounted for most of the elapsed time.

Times are milliseconds. Total starts at native `select --base <revision>`
and includes running the selected files and reading the report. Full
runs the same test command without selection. Both use `--reporter=json`.
Flutter adds `--no-pub -j 4`. Setup and compilation are outside the pairs.

| Project and edit | Flags | Files | Failures matched | Missed | Selector | Total | Full |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Streams, predicate | Default | 21/22 | 6 | 0 | 71 | 1871 | 1547 |
| Streams, predicate | E | 1/22 | 6 | 0 | 2088 | 2908 | 1553 |
| Streams, discard aggregate | E | 8/22 | 14 | 0 | 1846 | 2905 | 1503 |
| Streams, keep first | E | 8/22 | 32 | 0 | 1921 | 2877 | 1473 |
| Streams, debounce | E | 21/22 | 3 | 0 | 83 | 1447 | 1410 |
| Streams, missing `await` | E | 21/22 | 21 load errors | 0 | 2211 | 3199 | 1099 |
| Build, skip first element | W | 37/45 | 10 | 0 | 167 | 2923 | 5083 |
| Editor, next path | C | 179/196 | 15 | 0 | 12600 | 67079 | 71346 |
| Editor, next throws | C | 179/196 | 47 | 0 | 9498 | 65326 | 56294 |
| Editor, toolbar | Default | 1/196 | 1 | 0 | 75 | 2406 | 53803 |
| Thunder, URI port | Default | 38/68 | 7 | 0 | 87 | 10854 | 17935 |
| Thunder, feed state | Default | 32/68 | 1 | 0 | 90 | 10103 | 18509 |

E uses `--check-extensions --explain`. C uses only `--check-extensions`.
W uses `--workspace`. Build covers `built_collection`, `built_value`,
and `build_config`. Nine failures came from `built_value`. The passing
controls selected 13 and 1 of 22 stream files, 2 of 45 build files, and
1 of 196 editor files. The default getter plan of 181 comes from the
[earlier import review](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/README.md#appflowy-editor).

[stream_transform](https://github.com/dart-lang/tools/tree/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/stream_transform)
at `23cb6c3`, [build](https://github.com/dart-lang/build/tree/753028b3d7e56ce0e5b721ca17ad82cfdbdf785a)
at `753028b`, [AppFlowy Editor](https://github.com/AppFlowy-IO/appflowy-editor/tree/01eccc6ee36bd07698bd80915289fe7070478cd2)
at `01eccc6`, and [Thunder](https://github.com/thunder-app/thunder/tree/6618c0433f6a5fe5eb7364d4ad7f857625960a19)
at `6618c04` are the pinned inputs.

## Full plans

The [bloc sibling](https://github.com/felangel/bloc/commit/57a02264a155b6146deffbce7c0f19a4d8b2bbb5)
triggered a full plan by default. Isolation or an exact ignore skipped
all five files. The [shared change](https://github.com/felangel/bloc/commit/078e69bb6d8aa215c5f77734732b3e46fcf15182)
ran all five files with every option. All 119 tests passed in each full run.
The [four options](monorepo/README.md) gave five full plans and three
empty selections per round. The separate `--full-on` probes forced full plans.

Times below are medians of five rounds in milliseconds. Brackets show
the minimum and maximum. The selector column times a separate `select`.
Total times the compiled `run --base HEAD^ -- dart test -r json`,
with `--isolated-packages` in the isolation rows. Full times `dart test -r json`.

| Change | Files | Selector | Total | Full |
| --- | ---: | ---: | ---: | ---: |
| Sibling, default | 5/5 | 58 | 3106 [3088, 3169] | 3105 [3020, 4979] |
| Sibling, isolation | 0/5 | 60 | 62 [59, 62] | 3105 [3020, 4979] |
| Shared, default | 5/5 | 163 | 3201 [3168, 3219] | 3071 [3004, 4860] |
| Shared, isolation | 5/5 | 166 | 3207 [3180, 3241] | 3071 [3004, 4860] |

## Time to run the check

Allow about 13 minutes on this machine. After `dart pub get`, the
[previous four commands](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/README.md#replay-the-defects)
took 739 s with Flutter 3.50.0 and Dart 3.14.0. The new command took
759 s. Both are single wall times including fetch, setup, and compilation
with empty project directories and a populated Pub cache. The runs
overlapped. The new check adds Thunder and bloc, drops the editor history,
and runs one pair per edit. The different workloads, SDKs, and load
make the timing difference inconclusive.
