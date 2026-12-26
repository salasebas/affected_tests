# Benchmark

A selected run can pass while a test it left out fails. We first run the
unmodified suite, introduce one defect, then run both sets on the same
checkout. We compare failures by file and test name. A passing full suite
invalidates a defect case. A full plan tells us nothing about selection.

| Question | Evidence |
| --- | --- |
| Did selection miss a failure? | [Dart and Flutter defects](results.json) and [a cross-package change to a Dart part](workspace/README.md) |
| Do the same checks work on real apps? | [Thunder and Lichess, including two limits of automatic discovery](apps/README.md) |
| Which files could we skip? | [One method with 20 extra files](streams/README.md) and [AppFlowy Editor](#why-appflowy-editor-selects-181-files) |
| When does a sibling force a full run? | [Real commits in bloc, test, and tools](monorepo/README.md) |
| What happens above 5,000 Dart files? | [Flutter SDK, 5,067 scanned](large_flutter/README.md) and [Dart SDK, 5,555 scanned](large_dart/README.md) |
| Should the CLI persist the graph? | [Repeated edits and cache invalidation](cache/README.md) |

## Replay the defects

Use Git, Dart 3.14.0, and Flutter 3.50.0. The scripts fetch public projects
and run their tests. Use disposable checkouts under `build/`. The scripts
restore tracked files there and can discard local edits.

```sh
dart pub get
dart run bench/run.dart --suites
dart compile exe bin/affected_tests.dart -o build/selector
dart run bench/workspace/run.dart
dart run bench/streams/run.dart
```

[run.dart](run.dart) pins the two commits and enforces their [lockfiles](locks).
It writes `build/bench/results.json`. Omit `--suites` to skip Flutter tests.
The separate ten-commit AppFlowy history compares each commit with its
first parent and resolves older manifests as needed.

| Edit | Selected files | Full suite failures | Missing failures |
| --- | ---: | ---: | ---: |
| Invert the stream predicate | 21/22 | 6 | 0 |
| Increment the next document path by two | 181/196 | 15 | 0 |
| Disable the toolbar highlight | 1/196 | 1 | 0 |
| Skip the first element in BuiltList.map | 37/45 | 10 | 0 |

The last row covers three workspace members. Nine failures came from a
different package. The two test-only edits each selected one file and passed.
As a negative control, we removed `async_where_test.dart` from the predicate
plan before running it. The remaining 20 files passed. The comparison
stopped and named all six missing failures.

The [samples](results.json) separate selection from runner time. Each
selection is the median of five fresh processes. Dart used five pairs in
alternating order. AppFlowy used one pair per edit with four workers.
Other processes shared the 18-core Mac. One earlier unmodified AppFlowy run
failed its [150 ms performance test](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/performance/selection_update_performance_test.dart#L77-L83).
We discarded that run before injecting defects. The test stayed enabled.
Treat the Flutter times as observations from one run.

## Why AppFlowy Editor selects 181 files

At [the pinned revision](https://github.com/AppFlowy-IO/appflowy-editor/tree/01eccc6ee36bd07698bd80915289fe7070478cd2),
167 test files import `appflowy_editor.dart` directly. It exports `core.dart`,
which exports `document/path.dart`. Another 14 reach that file indirectly.
We followed local imports, exports, and parts independently and recorded
[the 15 files with no path](path_unrelated.txt). The replay checks the exact
complement. Only the toolbar widget test imports the edited widget. No
other test imports the edited path test.

A dependency on a file does not mean every method matters to the test.
For the edit to `PathExtensions.next`, ten files exposed failures.
One selected file was demonstrably unrelated to this body change.
[attributes_test.dart](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/core/document/attributes_test.dart)
uses only three [map functions](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/document/attributes.dart).
They never call the extension. The first unnecessary step in `--explain`
is following the export of `document/path.dart` from `core.dart`.
Removing just the attribute test left all 15 failures in a separate run of
180 files. The other 170 selected files remain unclassified for this edit.

To check that conclusion, replace the body of `PathExtensions.next` with
`throw StateError('next');` in the disposable editor checkout. Run
`flutter test --no-pub test/core/document/{attributes,path}_test.dart`.
The three attribute tests passed and the direct path test failed.

## Can a different graph avoid broad runs?

[Jest](https://jestjs.io/docs/cli#--onlychanged) also requires a static graph
for changed files. [Bazel](https://bazel.build/query/quickstart) follows
reverse dependencies between declared targets. Explicit build inputs could
cover runtime reads if a project declares them. A [Dart workspace](https://dart.dev/tools/pub/workspaces)
shares dependency resolution, but that alone cannot establish which files
a test reads at runtime.

Keep the conservative default. Symbol references could narrow a method
body edit after checking compilation and dispatch. A blanket rule to skip
exports would miss [21 load errors](streams/README.md). Coverage alone
missed runtime dependencies in earlier experiments. Use narrow ignores
only where the project can establish independence.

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
