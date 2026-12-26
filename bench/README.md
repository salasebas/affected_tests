# Benchmark

Install Git, Dart, and Flutter. The first run needs network access.

```sh
dart pub get
dart run bench/run.dart
```

The benchmark plans ten AppFlowy Editor changes, then runs a test edit and an
injected bug in `stream_transform`. Add `--suites` to run both cases in AppFlowy
Editor too. It stops if the selected tests and full suite report different
failures.

## Results

Of ten AppFlowy Editor changes, four required the full suite. Six selected
about 92% of test files. Selection took 258 to 292 ms.

The table shows [one AppFlowy Editor run per case](results.json) on an Apple M5
Pro. In five separate runs, the test edit took between 2.4 s and 10.8 s.

| Change | Files | Selection + tests | Full suite |
| --- | ---: | ---: | ---: |
| Test edit | 1/196 | 3.0 s | 30.7 s |
| Injected bug | 181/196 | 31.8 s | 33.5 s |

To publish results, commit your selector changes. Run with `--suites` on an
idle machine. Copy `build/bench/results.json` to `bench/results.json` and
update this section.

## Already tried

See the [experiment reports](https://github.com/salasebas/affected_tests/blob/00d411412f21e7160f5e7219e1f948a8a5e1ef13/bench/findings.md)
for the measurements.

- Coverage missed tests that start processes, read files, or take branches
  unseen during training.
- A parser cache can't reduce the test count. Parsing took 56 ms of 303 ms
  in AppFlowy Editor.
- More than four parsing isolates compete for the shared heap. On
  `package:flutter`, eight took longer than four. Worker processes gained too
  little to justify a second protocol.
- Timing history and extra processes gave no repeatable gain. Concurrent
  Flutter processes can fail on shared build files.
- Across five public projects, [164 of 170 changes](https://github.com/salasebas/affected_tests/pull/34)
  would run every integration test file or all but one.
