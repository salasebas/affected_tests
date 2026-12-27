# Replay package isolation

Use the [benchmark setup](../README.md#on-demand) with Git, Flutter
3.50.4, and Dart 3.14.4. The scripts use disposable checkouts under
`build/mono77/`. Start with an empty directory for a fresh resolution.

```sh
dart run bench/monorepo/replay.dart
dart run bench/monorepo/history.dart
```

The [six changes](expected.json) cover an unrelated sibling, a rename,
shared configuration, a local dependency, a runtime read, and a source
edit with a changelog. The last case also reverses the `cli_util` fix.
The [20 consecutive changes](history_expected.json) leave that package untouched.
These fixtures pin expected plans and outcomes. Only the two routine
bloc cases supply locks. Other resolutions can drift. Each driver checks
that its locks stay fixed during the run.

Compare `default`, `scoped` with the listed ignores, `isolated` with
`--isolated-packages`, and `combined` with both. The history replay
uses six reviewed paths for the combined case. Both drivers check
`select --base HEAD^` against `run --base HEAD^ -- dart test -r json`
with the same options. Each reverses the order across five rounds.

Read the generated `results.json` and `history.json` under `build/mono77/`.
`planMs` times selection. `runMs` includes it. `fullMs` and `selectedMs`
time separate test processes. For historical context, see
[the reviewed inputs](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/monorepo/README.md)
and [the Gemini workspace recipe](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/monorepo/workspace.md).
