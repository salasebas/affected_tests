# Check a selector change

Run this before a release or after changing selection. Regular PR CI
runs the [compiled CLI tests](../test/harness.dart) without downloading
benchmark projects.

Use Git and Flutter 3.50.4 with its Dart 3.14.4 SDK. Set `FLUTTER_ROOT`
to the SDK directory. Run at the root of a clean checkout. The driver
downloads and executes third-party code and restores tracked files in
disposable checkouts under `build/`.

```sh
export PATH="$FLUTTER_ROOT/bin/cache/dart-sdk/bin:$FLUTTER_ROOT/bin:$PATH"
dart pub get
dart run bench/run.dart
```

Read [the baseline](baseline.md) for the pinned revisions and timings.
The command builds one native selector, prints `RUN`, `PASS`, `FAIL`, and
`SKIP`, and exits nonzero on failure. A failed group skips its remaining
edits. Other groups continue. To repeat individual groups, append their
names, for example `dart run bench/run.dart stream_transform build`.
On macOS, put `caffeinate -is` before the command. Bloc has a debounce
test that fails if the Mac sleeps while it runs.

| Group | What it checks |
| --- | --- |
| `stream_transform` | The predicate, two aggregate defects, debounce, a helper, a test, and a compiler error |
| `build` | A [part used by a second package](workspace/edits.dart) and an independent package |
| `appflowy_editor` | A test, two edits to the same getter, and a toolbar widget |
| `thunder` | Dropped URI ports across several files and a feed state change |
| `sibling`, `shared` | An unrelated bloc example and a change that includes the workspace manifest |

Each defect must break a clean suite. The [comparison](replay.dart)
checks the full failures against the pinned names, then compares the
selection with the full suite. It counts repeated failures and checks
test locations, outcomes, and skips. Only the missing `await` case permits
load errors. A full plan fails a defect check. The bloc cases report
expected full plans separately.

Each invocation replaces `build/bench/results.json`. Keep raw runs under
`build/` or attach them to the change. Review the baseline by hand.
The scripts use [Pub lock enforcement](https://dart.dev/tools/pub/cmd/pub-get#--enforce-lockfile)
and the [Dart JSON reporter](https://github.com/dart-lang/test/blob/master/pkgs/test/doc/json_reporter.md).

To check the comparison itself, use a disposable copy. Insert
`selected.remove('test/async_where_test.dart');` immediately before
`final subset = await tests(` in [replay.dart](replay.dart). Run
`dart run bench/run.dart stream_transform`. The predicate case
must exit 1 and list six missing failures even though the other 20 files pass.

## What belongs in Git

Keep the reviewed [baseline](baseline.md), replay instructions, and
dependency locks. The [app](apps), [workspace](workspace/failures.json),
and [monorepo](monorepo) JSON files contain expectations. AppFlowy uses
[failure names](path_failures.json) and [independent files](path_unrelated.txt).
Never replace these inputs with a run's output.

## On demand

Use the same environment and run `dart pub get` first. For the monorepo
and SDK drivers, build the selector if the routine check has not run.

```sh
mkdir -p build
dart compile exe bin/affected_tests.dart -o build/selector
```

| When | Command or instructions |
| --- | --- |
| Generated app code or source-reading tests change | `dart run bench/run.dart lichess`. This runs the app's code generator. Thunder uses committed translations and needs no build_runner step. See [app discovery limits](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/apps/README.md#what-the-default-suite-can-miss). |
| Isolation, ignore patterns, renames, or runtime inputs change | [Six commits and the 20-commit history](monorepo/README.md) |
| File discovery, graph size, or memory use changes | [Dart SDK](large_dart/README.md) and [Flutter SDK](large_flutter/README.md) on macOS |
| Launch, compilation, or Action overhead changes | [Startup profiling](startup/README.md) |

## Earlier experiments

The archived coverage studies include their drivers and reproduction steps.
Use the revision in each link to repeat a study.

- [Coverage-based ordering](https://github.com/salasebas/affected_tests/blob/6e634e469023b77b1b9a0fe24feeca254df4c0f8/bench/ordering/README.md) had no clear advantage over running previous failures first on retries.
- [Coverage predictions](https://github.com/salasebas/affected_tests/blob/6e634e469023b77b1b9a0fe24feeca254df4c0f8/bench/prediction/results.md) missed a load error on a passing run.
- [Single-run Flutter coverage](https://github.com/salasebas/affected_tests/blob/6e634e469023b77b1b9a0fe24feeca254df4c0f8/bench/coverage/samples.md) depended on test order.
- [Smaller batches with static rules](https://github.com/salasebas/affected_tests/blob/b91f8536c71588ea8b56682ad9d5043b4b529338/bench/hybrid/results.md) saved little on unseen changes.

For the last study, run `git fetch origin refs/pull/125/head` to get
the experimental commit, then check out `b91f853` separately.

The [previous driver](https://github.com/salasebas/affected_tests/tree/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench)
includes the ten-commit AppFlowy history, the two-selector stream
comparison, and the [extension analysis decision](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/README.md#already-tried).
To replay those versions, fetch `refs/pull/85/head` and check out
`43fe9c4` separately. [Issue #90](https://github.com/salasebas/affected_tests/issues/90)
explains why the CLI no longer checks extension callers.

[Issue #79](https://github.com/salasebas/affected_tests/issues/79)
found no repeatable end-to-end gain from persisting the graph.
The [prototype and measurements](https://github.com/salasebas/affected_tests/tree/f62fa2b5c738ce3552f3dd42d05134832f159381/bench/cache)
used selector `83d3655`. The CLI rebuilds the graph on each invocation.
