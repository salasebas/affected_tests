# Benchmark

A selected run can pass while an omitted test fails. We run the clean
suite, introduce one defect, then compare the selected and full runs on
the same checkout. Each defect must fail in the full suite. We check
the exact files and [compare test outcomes](test_results.dart), including
repeated tests. A `full` plan cannot demonstrate that selection worked.

| Question | Evidence |
| --- | --- |
| Did selection miss a failure? | [Dart and Flutter results](results.json) and [a cross-package change to a Dart part](workspace/README.md) |
| Which files can we skip? | [AppFlowy Editor](#appflowy-editor), [stream helpers](streams/README.md), and [list sorting](#fast_immutable_collections) |
| When does a sibling force a full run? | [Single-package replays](monorepo/README.md) and [a workspace with two sample apps](monorepo/workspace.md) |
| How much time does selection add? | [Cold and warm launches](startup/README.md) and [six pairs per AppFlowy edit](path_comparison.json) |
| Do the same checks work on real apps? | [Thunder and Lichess, including two limits of automatic discovery](apps/README.md) |
| What happens above 5,000 Dart files? | [Flutter SDK, 5,067 scanned](large_flutter/README.md) and [Dart SDK, 5,555 scanned](large_dart/README.md) |
| Should the CLI persist the graph? | [Repeated edits and cache invalidation](cache/README.md) |

## Replay the measured revision

To test your current `HEAD`, run the benchmarks in your clean checkout.
The Windows path fix changed `lib` after we measured `89079f9`. To replay
that version after a squash, run these commands from the repository root.
They fetch the history of PR #85 and create a separate checkout.

```sh
git fetch https://github.com/salasebas/affected_tests.git refs/pull/85/head
git worktree add --detach ../affected-tests-replay bb82eecfaa3fdfe063e43de4716fceec8bfdbc49
cd ../affected-tests-replay
git ls-tree HEAD -- bin lib pubspec.yaml
```

`bb82eec` has the same selector sources as `89079f9` and the same benchmark
scripts as `897c28a`. The selector IDs match `production_git_objects.final`
in the [AppFlowy comparison](path_comparison.json).

```text
040000 tree 070a6f6e590cd2793a40022ad264a881ce9fdece	bin
040000 tree ec55c8444334dd2c8e824094f3b96fc9baaab647	lib
100644 blob eadb97849d8d05ea68b49014fdf5855f5d29e152	pubspec.yaml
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
The [recorded results](results.json) use selector `89079f9`. We paired
selected and full runs five times per Dart edit and once per Flutter edit.

| Edit | Files selected | Failures in both runs |
| --- | ---: | ---: |
| Invert the `asyncWhere` predicate | 1/22 | 6 |
| Increment the next document path by two | 104/196 | 15 |
| Make `PathExtensions.next` throw | 104/196 | 47 |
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

At `89079f9`, all 240 warm native calls in the [reference run](startup/samples.csv)
finished within 100 ms. In the [busier run](startup/README.md#sensitivity-to-machine-load),
223 of 240 did. No warm `dart run` call met that target. Compiling took
9.66 seconds. The [estimated break-even point](startup/README.md#first-launch-and-build-cost)
was 46 to 70 calls, depending on the edit.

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

### Why the extension check keeps 104 files

For both edits to `PathExtensions.next`, `--check-extensions` selects
104 files at `89079f9`. The [source review](path_review.md) traces calls,
arguments, and callbacks independently of selection. It explains why
75 of the 179 files selected at `f62fa2b` dropped out.

We recorded reads of the [getter](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/document/path.dart#L67-L77)
without changing its return value. All 948 tests passed. The 79 reads
came from 47 tests in 21 files, including the layout-dependent Shift+Down
case. Those same 47 tests failed with `throw StateError('next');` as the
getter body. Changing `last + 1` to `last + 2` broke 15 of them in ten files.

None of the 322 tests in the other 83 selected files read the getter with
these inputs. The graph still links each file to a read during
[selection deletion](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor/command/selection_commands.dart#L139-L154)
or [newline insertion](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor/command/text_commands.dart#L25-L39).
Other tests executed both sites. A test can register a handler for Enter
without ever pressing the key.

With the getter set to throw, group the [review rows](path_review.tsv) by
`selected` and `throw`. Add the [15 unlisted files](path_unrelated.txt)
to the group with two dashes. Pass each group's files to
`flutter test --no-pub -j 4 --test-randomize-ordering-seed=761226`.
Test order changed in 106 files. The 21 files with reads reproduced all
[47 failures](path_failures.json). The 83 extras and 92 omitted files had none.

### Comparing two versions of `--check-extensions`

The [six pairs per edit](path_comparison.json) compare `f62fa2b` with
`89079f9`. Both used `--check-extensions` without `--explain`. They ran
179 and 104 files respectively, alternating which version ran first.
Both matched the full suite's failures in all six accepted pairs per edit.
This comparison checked the default 181-file plan without timing its tests.

Times are medians in seconds on a shared machine. Each run started five
fresh selector processes. The direct total spans the fifth launch, plan
validation, and Flutter execution with four workers. The estimate adds
the median of the five selections to that run's Flutter time.

| Edit | Selector | Flutter | Direct total | Estimated total | Faster pairs at `89079f9` |
| --- | ---: | ---: | ---: | ---: | ---: |
| Add two | 1.63 → 4.94 | 48.91 → 34.95 | 50.59 → 39.85 | 50.55 → 39.78 | 5/6 |
| Throw | 1.66 → 4.87 | 46.10 → 36.82 | 47.90 → 41.78 | 47.84 → 41.69 | 6/6 |

We subtracted the direct totals within each pair. The median savings
were 8.51 s for the increment and 8.77 s for the exception. We kept the
5.42 s slowdown in the fifth increment pair. For the exception, we
repeated the fifth pair after an unrelated [150 ms performance test](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/performance/selection_update_performance_test.dart#L77-L83)
took 250 ms. The medians use the retry. The record includes both attempts.

The full suite ran once per edit, taking 55.55 s and 47.52 s respectively.
The [main replay results](results.json) use the first pair's `89079f9`
measurements.

## When fewer stream tests take longer

The [stream replay](streams/run.dart) above compares the current selector
with the full suite. To compare [two executables](streams/README.md#replay),
pass the older one as an argument. Both `f62fa2b` and `89079f9` used
`--check-extensions --explain`. The [five-round medians](streams/results.json)
include selection, plan checks, test execution, and reading the report.

- Discarding the previous debounce buffer cut the selection from 21 files
  to one and the elapsed time from 983 to 882 ms. All three failures remained.
- Both `aggregateSample` edits cut the selection from eight files to four.
  Elapsed time rose from 838 to 1005 ms and from 851 to 1011 ms.
- Inverting the `asyncWhere` predicate still selected one file. Elapsed time
  rose from 583 to 807 ms. [Time outside the runner](streams/README.md#why-fewer-files-can-take-longer)
  includes resolving references and checking the edited file.

## fast_immutable_collections

On [the pinned revision](https://github.com/marcglasberg/fast_immutable_collections/tree/2f9245f53ca8a948bd54ce9aaeb7f387e63f5656),
run `dart pub get` and `dart test`. All 103 files passed. Apply each edit
separately in `lib/src/ilist/list_extension.dart`. Compare `dart test` with
`affected_tests run --base HEAD --check-extensions -- dart test`. Omit
`--check-extensions` when you run the older CLI at `139c6c5`.

- Add `end: 0` to [the `mergeSort` call in `sortOrdered`](https://github.com/marcglasberg/fast_immutable_collections/blob/2f9245f53ca8a948bd54ce9aaeb7f387e63f5656/lib/src/ilist/list_extension.dart#L67-L69).
  The check selected 89 of 101 importers and caught all seven failures.
  Two came through [callers in the same extension](https://github.com/marcglasberg/fast_immutable_collections/blob/2f9245f53ca8a948bd54ce9aaeb7f387e63f5656/lib/src/ilist/list_extension.dart#L110-L136).
  The 12 omitted files cover other operations, including `List.sort`.
- For the [historical comparison](comparison.json), reverse the list half
  of [a toggle fix](https://github.com/marcglasberg/fast_immutable_collections/commit/48b11dd3a52b3eb2a79fcbcb67c15333be000638).
  Change `return !result;` to `return result;` in `FicListExtension.toggle`.
  The default at `139c6c5` selected 101 files. The check at `f62fa2b`
  selected 95. Both caught the single failure in `list_extension_test.dart`.
  Planning took 83 ms and 2899 ms respectively. The full suite took 9803 ms.

## Extension members

[Dart resolves extension methods statically](https://dart.dev/language/extension-methods).
By default, the CLI selects every test that loads the edited file.
The CLI excludes ignored and isolated paths before it checks extension
members. For `--check-extensions` to narrow the selection, all remaining
changes since the merge base must fit inside the body of one extension
method, getter, or setter. The member needs an explicit return type.
Both versions must parse. Operators and `call` keep the original selection.

The CLI follows resolved references through functions, variables, and
extension members, even when the edited name repeats in the same file.
For example, `debounce` and `debounceBuffer` both call the private
[`_debounceAggregate` helper](streams/README.md#why-these-files).
Only `debounce_test.dart` uses those methods.

AppFlowy's [node iterator](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/document/node_iterator.dart#L50-L59)
reads `LinkedListEntry.next`, a different getter from `PathExtensions.next`.
The check groups class members together, so constructing a class can keep
a test in the plan even if it never calls the affected method.
`--explain` still shows the shortest file chain.

The CLI runs [`dart analyze`](https://dart.dev/tools/dart-analyze) on the
changed file with `dart` from `PATH`. If it cannot locate the Dart SDK
or analysis fails, it keeps the original selection. Removing `await`,
for example, kept all [21 files that failed to load](streams/README.md).
A different SDK, build flags, analyzer exclusions, or ignored diagnostics
can hide compiler errors.

The 104-file plan used a separate CLI build with
[`analyzer` 14.8.0](startup/selector.lock) and [`cli_util` 0.6.2](startup/cli_util.lock).
On Flutter 3.50.0 with [AppFlowy's dependencies](locks/appflowy_editor.lock),
`analyzer` 8.4.0 reported errors at [`Focus` and `Shortcuts`](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor/editor_component/service/keyboard_service_widget.dart#L135-L145).
That run kept 181 files. So did a native build with `cli_util` 0.4.2
that could not locate the SDK.

The CLI keeps the original selection if it finds an alias for the changed
file, needs multiple analysis contexts, or finds no callers. The same
applies to conditional imports or exports, `flutter_test_config.dart`, and
[parts](https://dart.dev/language/libraries) in the files under analysis.
[Thunder's state extension](https://github.com/thunder-app/thunder/blob/6618c0433f6a5fe5eb7364d4ad7f857625960a19/lib/src/features/settings/application/state/theme_preferences_cubit/theme_preferences_state.dart#L216-L228)
shows how a part can declare members missing from its library file.

Some tests [export their entry point](https://github.com/PlugFox/spinify/blob/fa9b24a6ad926c47e55c37dd30c156556dd49ddd/test/smoke/platform_smoke_test.dart)
or [start a server in a separate isolate](https://github.com/grpc/grpc-dart/blob/bb2598507160effa853fe684b48cc44208761282/test/grpc_web_test.dart).
Even when the check narrows the plan, it keeps tests that export a library,
import `dart:io` directly, or depend on [platform-specific receiver types](../test/selection_test.dart#L157-L263).
It also keeps tests that reach local references to `Process`, `Isolate`,
`spawnHybridUri`, or `spawnHybridCode`.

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
