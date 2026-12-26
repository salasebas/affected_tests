# Changes outside the target package

Keep the current defaults. All [20 consecutive commits](history.json) before
[the cli_util fix](https://github.com/dart-lang/tools/commit/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d)
changed only paths outside `pkgs/cli_util`. All 20 requested its four test
files. The Git tree and lock digest for that package stayed identical.
At the newest commit in that window, the 165 tests took a median of 3001 ms
in five runs, with a range of 2815 to 11780 ms. This sample describes one
package over one interval.

## Which paths can the caller ignore?

We chose six more commits to exercise [the rules in #77](https://github.com/salasebas/affected_tests/issues/77).
Each comparison uses the complete diff against the first parent. All six
default plans requested the full suite. The [raw results](results.json)
list each reason, ignore pattern, changed path, test file, and timing.
Times are medians in milliseconds with the minimum and maximum in brackets.

| Commit | Target | Files after ignores | Full suite | Selected tests |
| --- | --- | ---: | ---: | ---: |
| [Sibling app](https://github.com/felangel/bloc/commit/57a02264a155b6146deffbce7c0f19a4d8b2bbb5) | bloc_test | 0/5 | 3665 [3435, 3792] | Skipped |
| [Docs rename](https://github.com/felangel/bloc/commit/99700429111dadd642c11853031aa0f606a379be) | bloc_test | 0/4 | 3621 [3364, 3675] | Skipped |
| [Shared workspace](https://github.com/felangel/bloc/commit/078e69bb6d8aa215c5f77734732b3e46fcf15182) | bloc_test | 5/5 | 3667 [3558, 3711] | Full |
| [Local matcher](https://github.com/dart-lang/test/commit/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e) | checks | 2/16 | 5884 [5113, 6304] | 4778 [4689, 5781] |
| [Runtime example](https://github.com/dart-lang/test/commit/cd776c8b24fb2856782490dac69bbb0381095687) | checks | 16/16 | 6694 [5186, 6991] | Full |
| [Source and changelog](https://github.com/dart-lang/tools/commit/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d) | cli_util | 2/5 | 2398 [2318, 2504] | 2278 [2039, 2430] |

For `bloc_test`, the sibling example entry point and the docs site have no
imports or file reads in the [target tests](https://github.com/felangel/bloc/tree/57a02264a155b6146deffbce7c0f19a4d8b2bbb5/packages/bloc_test/test).
The docs change moves four files and updates the site's Astro configuration.
Ignoring only one end of the moves leaves a full plan. Ignoring both ends
and that configuration skips the suite. Adding `--full-on` for either end
forces the full suite even when the ignore matches.

Ignoring the Flutter counter README leaves a full plan. That commit also
changes the root workspace manifest. Use `--full-on pubspec.yaml` to name
that shared input in the reason. Keep unknown inputs and assets in scope.

Ignoring only the matcher changelog preserves the [local dependency](https://github.com/dart-lang/test/blob/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e/pubspec.yaml).
Both selected files start child processes. One
[runs the examples](https://github.com/dart-lang/test/blob/cd776c8b24fb2856782490dac69bbb0381095687/pkgs/checks/test/example_test.dart),
and the other [checks fixes](https://github.com/dart-lang/test/blob/5dd63dd4cdaaf57039a264c751ab0a7f40a8c27e/pkgs/checks/test/fix_data_test.dart).
The timing ranges overlap despite the drop in file count. The second
`checks` commit edits a runtime example. Ignoring its changelog still
runs everything. Keep `pkgs/checks/example/**` in scope for that target.

For `cli_util`, ignoring only its changelog selected the keys and select
dialog tests. We then restored the parent's `keys.dart` and kept the
[upstream regression tests](https://github.com/dart-lang/tools/blob/23cb6c3dc0c6ab6199b12f989ed804cd4341e96d/pkgs/cli_util/test/keys_test.dart).
Only the changelog and new test file differed from the parent, so the
selector chose `test/keys_test.dart` alone. Both runs reported the same
five failing tests for split escape sequences. We set a two-second timeout
for this check because the old stream can leave reads pending. We excluded
these failures from the timings.

## Reproduce the measurements

Use Git and Flutter 3.50.0 with Dart 3.14.0. Run these commands at the
repository root with network access.

```sh
dart pub get
mkdir -p build
dart compile exe bin/affected_tests.dart -o build/selector
dart bench/monorepo/history.dart
dart bench/monorepo/replay.dart
```

The scripts write `history.json` and `results.json` under `build/mono77/`.
Compare each generated lock's SHA-256 with the published digest. The
upstream projects leave these locks untracked. A fresh resolution can
differ. The scripts check that each digest stays fixed during measurement.

We used selector `83d3655` on an 18-core M5 Pro running macOS 26.7.3.
Other Dart and Flutter jobs ran concurrently. The one-minute load average
reached 33. Each sample covers a fresh `dart test -r json` process, including
startup. Planning and dependency resolution run separately. We ran each
distinct nonempty test set five times, reversing the order on alternate
pairs. We checked the loaded files, test counts, and exit status.
Treat these timings as local suite costs. The shared host and small sample
limit what we can conclude about speed.
