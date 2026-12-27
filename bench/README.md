# Benchmark

A selected run can pass while an omitted test fails. We run the clean
suite, introduce one defect, then compare the selected and full runs on
the same checkout. Each defect must fail in the full suite. We check
the exact files and [compare test outcomes](test_results.dart), including
repeated tests. A `full` plan cannot demonstrate that selection worked.

| Question | Evidence |
| --- | --- |
| Did selection miss a failure? | [Dart and Flutter results](results.json) and [a cross-package change to a Dart part](workspace/README.md) |
| Which files can we skip? | [AppFlowy Editor](#appflowy-editor), [stream helpers](streams/README.md), and [a list toggle](#a-historical-fix-in-fast_immutable_collections) |
| When does a sibling force a full run? | [Single-package replays](monorepo/README.md) and [a workspace with two sample apps](monorepo/workspace.md) |
| How much time does selection add? | [Cold and warm launches](startup/README.md) |
| Do the same checks work on real apps? | [Thunder and Lichess, including two limits of automatic discovery](apps/README.md) |
| What happens above 5,000 Dart files? | [Flutter SDK, 5,067 scanned](large_flutter/README.md) and [Dart SDK, 5,555 scanned](large_dart/README.md) |
| Should the CLI persist the graph? | [Repeated edits and cache invalidation](cache/README.md) |

## Replay the measured revision

To test your current `HEAD`, run the benchmarks in your clean checkout.
Two revisions of the CLI produced the published results. The
[monorepo replays](monorepo/README.md) used `89079f9`. The rest used
`556a412`, which removed the [analyzer-based check](#already-tried).
Isolation does not use that check. To replay either one after a squash,
fetch the history of PR #85 and create a separate checkout. Use `bb82eec`
for the monorepo replays. It has the sources of `89079f9` and their scripts.

```sh
git fetch https://github.com/salasebas/affected_tests.git refs/pull/85/head
git worktree add --detach ../affected-tests-replay 556a412578afca4c08bb59d4dd1dc025587ec7a5
```

## Replay the defects

We used Git, Dart 3.14.0, and Flutter 3.50.0. Put Flutter's matching
Dart SDK on `PATH`. Run from the repository root.
The scripts fetch public projects and restore tracked files in disposable
checkouts under `build/`. They can discard local edits there.

```sh
dart pub get
dart run bench/run.dart --suites
dart compile exe bin/affected_tests.dart -o build/selector
dart run bench/workspace/run.dart
dart run bench/streams/run.dart
```

The [main replay](run.dart) pins both projects, enforces their [lockfiles](locks),
and runs `select --check-extensions`. Omit `--suites` to skip Flutter tests.
The ten-commit AppFlowy history still needs Flutter. It compares each
commit with its first parent. Six plans selected files and four were full.

The script writes `build/bench/results.json`. It estimates total time by
adding the median of five fresh selections to the median runner time.
The [recorded results](results.json) use selector `556a412`. We paired
selected and full runs five times per Dart edit and once per Flutter edit.

| Edit | Files selected | Failures in both runs |
| --- | ---: | ---: |
| Invert the `asyncWhere` predicate | 1/22 | 6 |
| Increment the next document path by two | 179/196 | 15 |
| Make `PathExtensions.next` throw | 179/196 | 47 |
| Disable the toolbar highlight | 1/196 | 1 |

Each test-only edit selected one file and passed. The separate
[workspace replay](workspace/run.dart) checks three packages in
`dart-lang/build`. Its [earlier results](workspace/results.json) at
`83d3655` show 37 of 45 files selected for a defect in `BuiltList.map`.
Both runs caught all ten failures, nine in a different package.

## Startup with the default options

The [startup driver](startup/run.dart) compared a locked `dart run` with
a compiled executable. Both returned identical plans for six cases with
`--base HEAD`. Neither used `--check-extensions`.

At `556a412`, 232 of 240 warm native calls finished within 100 ms, up
from 186 at `f62fa2b`. No warm `dart run` call met that target. Compiling
took 4.78 seconds. The [estimated break-even point](startup/README.md#first-launch-and-build-cost)
was 8 to 21 calls, depending on the edit.

## Package isolation

Both histories measured the whole `run` command, including selection.
Each time below is the median of five rounds. Each round sums the
elapsed time across the commits.

- On [20 commits outside `cli_util`](monorepo/history.json), the
  [history script](monorepo/history.dart) compared options at `89079f9`.
  The default ran the full suite 20 times in 36.377 s. With
  `--isolated-packages`, four full runs remained and the total fell
  to 8.455 s.
- On [seven Gemini sample changes](monorepo/workspace.md), both revisions
  used `--workspace --isolated-packages`. The [workspace results](monorepo/workspace.json)
  show seven full runs at `f62fa2b` and two at `89079f9`. Total time fell
  from 4.235 s to 1.484 s. Both changes with JPEGs still required a full
  run. With `--workspace` alone, both revisions ran the full suite seven times.

The [separate six-commit replay](monorepo/replay.dart) includes a rename,
shared configuration, and a runtime dependency. Scoped ignores reduced
[four of the six plans](monorepo/results.json). These
[runner timings](monorepo/README.md#six-specific-changes) exclude selection.

## AppFlowy Editor

### Why AppFlowy Editor selects 181 files

At [the pinned revision](https://github.com/AppFlowy-IO/appflowy-editor/tree/01eccc6ee36bd07698bd80915289fe7070478cd2),
167 test files import [`appflowy_editor.dart`](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/appflowy_editor.dart#L5)
directly. It exports [`core.dart`](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/core.dart#L6),
which exports `document/path.dart`. Another 14 files load the path library
by other routes. The default plan selects 181 of 196 files.
The [remaining 15](path_unrelated.txt) have no route to the library.

### What the extension check skips

For edits to `PathExtensions.next`, `--check-extensions` selects 179 files.
It skips two that reach the getter's file through exports alone. In both
explanations, the first unnecessary step is the export of
`document/path.dart` from `core.dart`.

- [attributes_test.dart](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/core/document/attributes_test.dart)
  uses three [map functions](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/document/attributes.dart).
- [keybinding_test.dart](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/service/shortcut_event/keybinding_test.dart)
  uses [Keybinding](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/service/shortcut_event/keybinding.dart).
  Its imports lead to a key map, Flutter services, and Dart's JSON codec.

Most of the 179 files do not need to run for these inputs. Changing
`last + 1` to `last + 2` broke 15 tests in ten files. With
`throw StateError('next');` as the getter body, 47 tests in 21 files
[failed](path_failures.json). [Issue #76](https://github.com/salasebas/affected_tests/issues/76)
tracks a smaller selection.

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
So does a changed file that tests also load through a link.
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

For `package:` imports, the CLI follows packages in the repository, path
dependencies, and packages of unknown origin. It skips external packages
marked `hosted`, `git`, or `sdk` in `pubspec.lock` only when Pub's graph
shows no dependency on a package it follows.

Use `--isolated-packages` only if tests, generators, and subprocesses
cannot read unrelated packages. With `--workspace`, all resolved packages
stay in the plan. Isolation protects every package a full run would visit.
A full run always visits a sole package. With multiple packages, it visits
each one where the directory named by `--test-dir` exists. Even an empty
directory counts. The CLI also protects each target's resolved dependencies
and all loaded files, including links through external path dependencies.

The [monorepo replay](monorepo/README.md) compares the default, scoped
ignores, isolation, and both options together. Use `--full-on` for runtime
inputs, including source files that tests inspect as text. It takes
priority over both options on either end of a rename.

## Already tried

The [baseline for `83d3655`](https://github.com/salasebas/affected_tests/blob/f62fa2b5c738ce3552f3dd42d05134832f159381/bench/results.json)
used the default import graph. Removing `async_where_test.dart` from the
21-file predicate plan left 20 passing files. The comparison caught all
six missing failures.

The [earlier runner measurements](comparison.json) compare `139c6c5` with
the name check at `f62fa2b`. The [historical tables](https://github.com/salasebas/affected_tests/blob/f62fa2b5c738ce3552f3dd42d05134832f159381/bench/README.md#runner-measurements)
cover the change from 181 to 179 AppFlowy files and the cost of adding
the analyzer to the CLI.

**Resolving callers with the analyzer.** For the same edits to
`PathExtensions.next`, this check cut the plan from 179 files to 104 and
saved about 8.5 seconds per run with a native build. Every executable
included it, even without the flag. The binary grew from 9.4 to 19.6 MB
and took 9.7 seconds to compile instead of 4.2. With the flag, the Action
took 14.0 seconds to build and plan instead of 7.4. If a conditional import changed
an inferred type, it could skip a failing test. The code, the review of
all 196 files, and the measurements are at [8a782b9](https://github.com/salasebas/affected_tests/tree/8a782b9ef9a0346015a7c3b3d76f79b92d488775/bench).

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
