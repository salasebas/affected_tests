# Collect AppFlowy coverage by test file

This [#106](https://github.com/salasebas/affected_tests/issues/106) experiment
runs the pinned AppFlowy Editor suite once per sample. It leaves test
selection and artifact publishing unchanged.

The [five measured runs](samples.md) reproduced the isolated map in
82.84 seconds at the median. The result depends on file order.

## Reproduce on macOS

Use the [benchmark SDK](../README.md), Flutter 3.50.4 and Dart 3.14.4.
These commands download and run third-party code. Use a disposable checkout.
Run one driver at a time because the drivers share the AppFlowy checkout.

```sh
export PATH="$FLUTTER_ROOT/bin/cache/dart-sdk/bin:$FLUTTER_ROOT/bin:$PATH"
dart pub get
dart bench/ordering/train.dart appflowy_editor
dart bench/coverage/run.dart
```

The [first driver](../ordering/train.dart) runs 195 files separately and
writes `build/ordering/editor.json`. Reuse that file for the same SDK,
[revision](../project.dart) and [lock](../locks/appflowy_editor.lock).
The [second driver](run.dart) enforces the lock and prints the output
directory and reference digest. It rotates the three modes over five rounds.
Each starts with an empty Flutter test compilation cache and runs
`flutter test --no-pub -j 4 -r json` with all 196 paths.

| Mode | Additional arguments | Output |
| --- | --- | --- |
| Plain | None | Test results |
| Merged | `--coverage` | One LCOV report |
| Per file | `--enable-vmservice` and the [test configuration](flutter_test_config.dart.template) | Gzipped JSON keyed by test path, then source path, then line numbers |

## What the map means

[Dart's test runner](https://github.com/dart-lang/test/blob/test_core-v0.6.20/pkgs/test_core/lib/src/runner/coverage.dart#L14-L34)
can save coverage for each suite. [Flutter](https://github.com/flutter/flutter/blob/fd84ba6db81a704a5cc59ea539c3ecc244c930b3/packages/flutter_tools/lib/src/test/coverage_collector.dart#L142-L201)
combines the hits before writing LCOV. The merged report cannot say which tests hit a line.

The [Flutter test hook](https://api.flutter.dev/flutter/flutter_test/)
registers a root teardown before the test file registers its own.
It asks the [VM service](https://pub.dev/documentation/vm_service/15.4.0/vm_service/VmService/getSourceReport.html)
for line coverage of the test isolate, with forced compilation like
[`package:coverage`](https://pub.dev/documentation/coverage/1.15.1/coverage/collect.html).
The [JSON reporter](https://github.com/dart-lang/test/blob/test_core-v0.6.20/pkgs/test/doc/json_reporter.md)
links each message to a test and suite ID. Four workers can finish in any order.
No private SDK imports, SDK patch or new dependency are required.

The hook assumes this project's one test configuration and package name.
It covers the current isolate through teardown. Other isolate groups and
code that runs later are outside this measurement. The pinned sources use
only `coverage:ignore-file` directives. The driver drops those files.

Each sample must match the plain run's test identities, multiplicities
and outcomes. Each test file must send exactly one row. The reference
omits [the file with no tests](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/service/toolbar_service_test.dart).
The driver expects an empty row for it and compares both directions for
every other file, source and line.

A failed or incomplete suite cannot produce a finished map. Each invocation
uses a fresh directory. The driver renames a `.partial` file after writing
the compressed bytes. A complete map that differs from the reference ends
in `.mismatch.json.gz` and makes the command fail. Only matching maps end
in `-perFile.json.gz`.

If a hard kill leaves the disposable checkout dirty, compare its
`test/flutter_test_config.dart` with the template. Remove the leftover
copy before rerunning.

## Why the file order matters

The [isolated driver](../ordering/train.dart#L38-L66) runs paths in sorted
order. A [test that imports only Flutter](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/extensions/text_node_extensions_test.dart)
precedes three narrow tests for text styles, URLs and the clipboard.
Starting with a test that loaded the whole editor gave 135 extra
constructor hits, 45 per file, and zero missing hits. An empty
compilation cache alone did not fix the difference.

We rotated the sorted list to start at that Flutter-only test in all
three modes. This preserves the next three paths and avoids loading the
whole editor before them. We also clear the disposable checkout's
`build/test_cache` before each sample. Flutter
[reuses the compiled kernel](https://github.com/flutter/flutter/blob/fd84ba6db81a704a5cc59ea539c3ecc244c930b3/packages/flutter_tools/lib/src/test/test_compiler.dart#L306-L327)
between invocations. We used the same reference to choose and verify this
order. The result applies only to this revision and order. A different
order or SDK needs a fresh comparison.

We also tested a private SDK patch that copied each map before the merge.
It missed 8,329 hits in one run. The
[coverage cache](https://pub.dev/documentation/coverage/1.15.1/coverage/collect.html)
lets the VM skip forced compilation for previously seen libraries.
A small shared-constructor fixture reproduced the missing line without
forced compilation. Collecting outside the test over a second socket
required a handshake and still showed extra timer hits.

A native Flutter implementation would need to pass the test path to
[the watcher](https://github.com/flutter/flutter/blob/fd84ba6db81a704a5cc59ea539c3ecc244c930b3/packages/flutter_tools/lib/src/test/flutter_platform.dart#L738-L749),
export a separate hit map before merging, and preserve per-file compilation
semantics. Passing the file name alone would still lose constructor hits.
