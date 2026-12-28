# Profile CLI startup

See [CLI launch costs](launch.md) for first calls, repeated calls, memory,
and the cost of installing the native executable. For fresh CI runners,
see [installation, cache restores, and release downloads](install.md).

Use a full clone with `f62fa2b`, Git, and Flutter 3.50.0 with Dart 3.14.0.
Set `FLUTTER_ROOT` to the SDK. The driver restores disposable checkouts
under `build/startup80/` and can overwrite edits there. Run from the
repository root in a separate shell.

```sh
export PATH="$FLUTTER_ROOT/bin/cache/dart-sdk/bin:$FLUTTER_ROOT/bin:$PATH"
export PUB_CACHE="$PWD/build/startup80/pub-cache"
dart pub get
dart bench/startup/run.dart f62fa2b HEAD
```

The [driver](run.dart) builds both Git revisions with [locked dependencies](selector.lock).
It compares `dart run affected_tests`, a prepared Kernel file, and a native
executable for clean, test, and source edits in stream_transform and
AppFlowy. All three use
`select --base <commit> --root <package>` with default options.
The driver checks identical plans. It runs no tests.

Open the output directory printed at startup. In `samples.csv`, use
`plain` for elapsed time and `profile` for instrumented phases. Round zero
is the first launch. The remaining 40 plain and 20 profile rounds alternate
revision order within each launch method. This keeps the same binary from
running twice in a row across rounds. Only the package and native executable
run with phase markers. `results.json` records build inputs, native and Kernel
compilation times in microseconds, and launch summaries.
The `refs` phase ends when Git starts comparing revisions. It can overlap
with `packages`, which includes time spent waiting for the repository root.
Use `toScan` for the elapsed time from Git startup to source discovery.
If source changes invalidate a phase marker, update [the probe](profile.dart)
before comparing. See the [historical analysis](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/startup/README.md).
