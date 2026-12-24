# Benchmark

See what the selector would run on real commits, and check that a selected run
catches the same failures as the complete suite.

```sh
dart pub get
dart run bench/run.dart            # about 30 s, or 50 s the first time
dart run bench/run.dart --suites   # about 2 min, adds the large Flutter suite
```

You need Git, Dart, Flutter and, the first time, network access. Checkouts stay in
the ignored `build/bench/.cache/`.

The runner plans the last ten changes of AppFlowy Editor up to a pinned commit. It
then runs a test edit and an injected bug in `stream_transform`, and with `--suites`
in AppFlowy Editor. It stops if the selected and complete runs fail on different
tests.

## Results

Measured on 2026-12-23 on an Apple M5 Pro with Dart 3.14.0 and Flutter 3.50.0.
[results.json](results.json) has every plan and failing test.

Of the ten AppFlowy Editor changes, four need the complete suite and six select about
92% of the test files. The selector takes 258 to 292 ms.

| Case | Files | Selector + tests | Complete suite |
| --- | ---: | ---: | ---: |
| stream_transform, test edit | 1/22 | 0.9 s | 1.4 s |
| stream_transform, injected bug | 21/22 | 1.3 s | 1.3 s |
| AppFlowy Editor, test edit | 1/196 | 3.0 s | 30.7 s |
| AppFlowy Editor, injected bug | 181/196 | 31.8 s | 33.5 s |

The AppFlowy Editor rows are single runs. Its test edit took between 2.4 s and 10.8 s
in five runs.

To publish a new result, commit any selector change and run with `--suites` on an
idle machine. Copy `build/bench/results.json` over `bench/results.json` and update
this section.

## Already tried

- **Coverage instead of imports.** It missed tests that start a process, read a file,
  or take a branch that did not run in training.
- **A parser cache.** Parsing took 56 ms of 303 ms in AppFlowy Editor, and a cache
  cannot make a plan smaller.
- **Timing history and extra processes.** They showed no repeatable gain, so they stay
  opt in. Two Flutter processes in one checkout can fail on shared build files.
- **Selecting integration tests.** In five public projects, 164 of 170 changes would
  run every `integration_test/` file or all but one.

The [reports of the first three](https://github.com/salasebas/affected_tests/blob/00d411412f21e7160f5e7219e1f948a8a5e1ef13/bench/findings.md)
are in the Git history. [#34](https://github.com/salasebas/affected_tests/pull/34)
describes the last one.
