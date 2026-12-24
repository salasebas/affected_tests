# Benchmark

See what the selector would run on real commits, and check that a selected run
catches the same failures as the complete suite.

```sh
dart pub get
dart run bench/run.dart            # about 30 s, or 50 s the first time
dart run bench/run.dart --suites   # about 2 min, adds the large Flutter suite
```

You need Git, Dart, Flutter and, the first time, network access. The runner
keeps its checkouts in the ignored `build/bench/.cache/`. Delete that folder to
start over.

## What it measures

1. **Plans.** The last ten changes of AppFlowy Editor up to a pinned commit,
   each against its parent. No tests run. This shows how much of a suite real
   changes select, and what selection costs.
2. **Tests.** One test edit and one injected bug in Dart's `stream_transform` package,
   selected and complete, three times each in alternating order. `--suites`
   does the same once in AppFlowy Editor.

The runner stops if a run leaves out a requested file or ends early, if a passing
case fails, or if the selected and complete runs fail on different tests.

Selector times are the median of three new processes. Times exclude checkout,
dependency resolution and compilation. Dependencies resolve to the current
compatible versions, so compare runs made with the same SDK on the same machine.

## Results

Measured on 2026-12-23 on an Apple M5 Pro with Dart 3.14.0 and Flutter 3.50.0.
[results.json](results.json) has the full commit IDs, reasons and failing tests.

| AppFlowy Editor commit | Plan | Files | Selector |
| --- | --- | ---: | ---: |
| `955db55` | full | 193/193 | 294 ms |
| `301d0fa` | selected | 178/193 | 263 ms |
| `9bb1ca1` | full | 193/193 | 263 ms |
| `99e7e1e` | selected | 179/193 | 271 ms |
| `37521c2` | selected | 178/193 | 260 ms |
| `6fbe7ba` | selected | 180/194 | 271 ms |
| `e95e16a` | selected | 179/194 | 325 ms |
| `b43e534` | selected | 180/195 | 317 ms |
| `41335c5` | full | 196/196 | 333 ms |
| `01eccc6` | full | 196/196 | 304 ms |

| Case | Files | Selector + tests | Complete suite |
| --- | ---: | ---: | ---: |
| stream_transform, test edit | 1/22 | 0.8 s | 1.1 s |
| stream_transform, injected bug | 21/22 | 1.2 s | 1.2 s |
| AppFlowy Editor, test edit | 1/196 | 10.8 s | 32.7 s |
| AppFlowy Editor, injected bug | 181/196 | 31.6 s | 30.5 s |

Editing one test pays off. Six of the ten AppFlowy Editor changes get a selected
plan, with about 92% of the test files, because most tests import one file that
exports the whole package. The other four need the complete suite.
The two AppFlowy Editor test rows are single runs, so read small differences as
noise. Its test edit took between 2.4 s and 10.8 s in four runs, depending on how
much Flutter had to compile again.

## Publish a new result

Commit any selector change, then run with `--suites` on an idle machine. Copy
`build/bench/results.json` over `bench/results.json` and update the tables above
with the printed ones. Keep only the latest result here. Git keeps the earlier
ones.

## Earlier studies

[Findings](findings.md) lists what the longer studies concluded and links to
their reports, runners and raw data.
