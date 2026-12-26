# Benchmark

A selected run can pass while a test it left out fails. We first run the
unmodified suite, introduce one defect, then run both sets on the same
checkout. We compare failures by file and test name. A passing full suite
invalidates a defect case. A full plan tells us nothing about selection.

| Question | Evidence |
| --- | --- |
| Did selection miss a failure? | [Dart and Flutter defects](results.json) and [a cross-package change to a Dart part](workspace/README.md) |
| Do the same checks work on real apps? | [Thunder and Lichess, including two limits of automatic discovery](apps/README.md) |
| Which files could we skip? | [One method with 20 fewer files](streams/README.md) and [AppFlowy Editor](#appflowy-editor) |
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
It enables `--check-extensions` and writes `build/bench/results.json`. Omit `--suites` to skip Flutter tests.
The separate ten-commit AppFlowy history compares each commit with its
first parent and resolves older manifests as needed.

| Edit | Selected files | Full suite failures | Missing failures |
| --- | ---: | ---: | ---: |
| Invert the stream predicate | 1/22 | 6 | 0 |
| Increment the next document path by two | 179/196 | 15 | 0 |
| Disable the toolbar highlight | 1/196 | 1 | 0 |
| Skip the first element in BuiltList.map | 37/45 | 10 | 0 |

The last row covers three workspace members. Nine failures came from a
different package. The two test-only edits each selected one file and passed.
As a negative control, we removed `async_where_test.dart` from the original
predicate plan before running it. The remaining 20 files passed. The comparison
stopped and named all six missing failures.

The [baseline samples](results.json) separate selection from runner time. Each
selection is the median of five fresh processes. Dart used five pairs in
alternating order. AppFlowy used one pair per edit with four workers.
Other processes shared the 18-core Mac. One earlier unmodified AppFlowy run
failed its [150 ms performance test](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/performance/selection_update_performance_test.dart#L77-L83).
We discarded that run before injecting defects. The test stayed enabled.
Treat the Flutter times as observations from one run.

## Runner measurements

[Paired measurements](comparison.json) list the old and new file counts,
runner times and selector times in that order. The baseline executable
came from [139c6c5](https://github.com/salasebas/affected_tests/tree/139c6c5).
Each Flutter row represents one run per selector under different machine
loads. We reused the complete Lichess runs for the second comparison.
The file sets were identical for all four app edits. The name and file
of every failure matched. Use the [five alternating Dart rounds](streams/README.md)
to compare elapsed time with analysis included.

| Change | Files before → after | Runner before → after, ms | Failures |
| --- | ---: | ---: | ---: |
| Thunder URI | 38 → 38 | 16175 → 33214 | 7 |
| Thunder scroll | 32 → 32 | 12717 → 36927 | 1 |
| Lichess clock | 75 → 75 | 163944 → 165616 | 1 |
| Lichess notification | 151 → 151 | 117001 → 252508 | 1 |
| AppFlowy path | 181 → 179 | 84539 → 49550 | 15 |
| AppFlowy toolbar | 1 → 1 | 3170 → 3880 | 1 |
| Collection toggle | 101 → 95 | 10329 → 10757 | 1 |

## Cost without either flag

We alternated two revisions on the clean stream_transform checkout with
`select --base HEAD` and compared JSON byte for byte. No test ran.
The new analyzer dependency makes launching from source slower even with
both options off. Use a compiled executable for frequent calls.

| Invocation | Pairs | Median before → after, ms |
| --- | ---: | ---: |
| `dart compile exe` output | 12 | 61.5 → 63 |
| `dart compile kernel` output | 5 | 195 → 223 |
| `dart bin/affected_tests.dart` | 5 | 746 → 3583 |
| `dart pub global activate --source path` launcher | 5 | 825 → 3395 |

The executable grew from 6.9 MB to 9.4 MB. Compiling the kernel for
the GitHub Action took 0.40 s before and 1.80 s after in a single run.
The path install runs source via `dart pub global run`. These figures
do not measure installation from pub.dev.

## AppFlowy Editor

At [the pinned revision](https://github.com/AppFlowy-IO/appflowy-editor/tree/01eccc6ee36bd07698bd80915289fe7070478cd2),
167 test files import `appflowy_editor.dart` directly. It exports `core.dart`,
which exports `document/path.dart`. Another 14 reach that file indirectly.
We followed local imports, exports, and parts independently and recorded
[the 15 files with no path](path_unrelated.txt). The old plan selected the
other 181. Only the toolbar widget test imports the edited widget. No other
test imports the edited path test.

For the edit to `PathExtensions.next`, ten files exposed 15 failures.
Two tests reached the file through exports alone. In both explanations,
the first unnecessary step was the export of `document/path.dart` from
`core.dart`.

- [attributes_test.dart](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/core/document/attributes_test.dart)
  uses three [map functions](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/document/attributes.dart).
- [keybinding_test.dart](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/service/shortcut_event/keybinding_test.dart)
  uses [Keybinding](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/service/shortcut_event/keybinding.dart).
  Its imports lead to a key map, Flutter services, and Dart's JSON codec.

Neither implementation imports the editor barrel or calls the extension.
As a separate check, replace the body of `PathExtensions.next` with
`throw StateError('next');` in the disposable checkout and run the tests.

```sh
flutter test --no-pub test/core/document/{attributes,path}_test.dart test/service/shortcut_event/keybinding_test.dart
```

All three attribute tests and eight keybinding tests passed. The direct
path test failed. We kept the other 169 files without known failures
because passing alone cannot establish independence.

## A historical fix in fast_immutable_collections

We reversed the list half of [a real toggle fix](https://github.com/marcglasberg/fast_immutable_collections/commit/48b11dd3a52b3eb2a79fcbcb67c15333be000638)
on a [Dart 3 revision](https://github.com/marcglasberg/fast_immutable_collections/tree/2f9245f53ca8a948bd54ce9aaeb7f387e63f5656).
Run `dart pub get` and `dart test` at that revision. All 103 files passed.
Change `return !result;` to `return result;` in `FicListExtension.toggle`
in `lib/src/ilist/list_extension.dart`. Compare `dart test` with
`affected_tests run --base HEAD -- dart test`, then repeat with
`--check-extensions` before `--`. The full suite and both selections
failed only `test/ilist/list_extension_test.dart: toggle`. The six omitted
files exercise map entries, numbers, objects, and fixed-length lists.
This run saved files but took longer. Analysis brought planning from
83 ms to 2899 ms, and the full suite took 9803 ms.

## Extension members

[Dart resolves extension methods statically](https://dart.dev/language/extension-methods).
With `--check-extensions`, the selector compares the working source and
merge base. The entire change must fit inside one explicitly typed
extension method or getter. Both versions must parse. Operators, implicit
`call`, and edits outside the body keep the original selection. Before
dropping a file, the selector runs [dart analyze](https://dart.dev/tools/dart-analyze)
on the changed source. A nonzero exit keeps the original selection,
including all [21 load errors](streams/README.md) after removing `await`.
Analysis does not compile every target. A different SDK, build flags,
analyzer exclusions, or ignored diagnostics can hide compiler errors.

The selector keeps the import graph. It checks test tokens against the
edited member and declarations in libraries that can call it. A helper
can pass on the change through a class, function, variable, or extension.
Name collisions keep extra tests. A parse error, a changed declaration
with other references in the same file, or a library split across
[parts](https://dart.dev/language/libraries) keeps the file-level plan.
[Thunder's state extension](https://github.com/thunder-app/thunder/blob/6618c0433f6a5fe5eb7364d4ad7f857625960a19/lib/src/features/settings/application/state/theme_preferences_cubit/theme_preferences_state.dart#L216-L228)
shows why a part can expose names that the importing file never declares.

Tests can [export their entry point](https://github.com/PlugFox/spinify/blob/fa9b24a6ad926c47e55c37dd30c156556dd49ddd/test/smoke/platform_smoke_test.dart)
without naming the changed member. The selector keeps tests with exports.
The class name can follow `const` in a
[primary constructor](https://github.com/sass/migrator/blob/62e88cbe2cbba12f52edd0a63b4b3fd46c07f642/lib/src/patch.dart).
Tests can also start a [server in a separate isolate](https://github.com/grpc/grpc-dart/blob/bb2598507160effa853fe684b48cc44208761282/test/grpc_web_test.dart).
The check retains tests that reach local references to `Process`, `Isolate`,
`spawnHybridUri`, or `spawnHybridCode`. External packages and arbitrary
file reads can still hide runtime dependencies.

## What the graph cannot prove

[Jest](https://jestjs.io/docs/cli#--onlychanged) also requires a static graph
for changed files. [Bazel](https://bazel.build/query/quickstart) follows
reverse dependencies between declared targets. Explicit build inputs could
cover runtime reads if a project declares them. A [Dart workspace](https://dart.dev/tools/pub/workspaces)
shares dependency resolution, but that alone cannot establish which files
a test reads at runtime.

Use `--isolated-packages` only if the project guarantees isolation.
The [monorepo replay](monorepo/README.md) compares that promise with explicit
ignores. Keep `--full-on` for runtime inputs, including source files that
tests inspect as text. The CLI cannot infer arbitrary subprocess reads.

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
