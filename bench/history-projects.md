# LocalSend application history research

LocalSend is the application chosen for the next consecutive-commit pilot.
The pinned endpoint is
[`8ee9b1bd13f4864eaf2caeee77a59833a2af6906`](https://github.com/localsend/localsend/tree/8ee9b1bd13f4864eaf2caeee77a59833a2af6906).
The complete unchanged endpoint suite passed locally: all 13 files and 58 tests,
with no skips or failures. Dependency setup required no application or manifest
changes. This document records project choice and reproducible setup, not
selection or speedup results.

Research on 2026-11-12 inspected three repositories: LocalSend, Pinball, and
Flutter Samples' Compass app. No selector or selected test command was run to
choose the project or its history window.

## Application and test scope

LocalSend is a deployed file-sharing application. Its
[README](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/README.md)
describes its desktop and mobile downloads. Its
[`main.dart`](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/app/lib/main.dart)
calls `runApp` with `LocalSendApp`. The
[application manifest](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/app/pubspec.yaml)
names `localsend_app`, sets `publish_to: none`, and declares the local `common`
and `rust_lib_localsend_app` dependencies.

The pinned
[CI workflow](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/.github/workflows/ci.yml)
runs the complete app suite with `flutter test` and the complete shared-package
suite with `dart test`. Neither test job starts an application, service, emulator,
or native build. The research scope follows those two commands and preserves
every test file. It does not measure application startup, file transfers between
devices, native integration, or the Rust test suite.

| Package name | Repository-relative root | Test files | Prepared configuration | Complete test command |
| --- | --- | ---: | --- | --- |
| `localsend_app` | `app` | 10 | `app/.dart_tool/package_config.json` | `flutter test --no-pub --reporter json` |
| `common` | `common` | 3 | `common/.dart_tool/package_config.json` | `dart test --reporter json` |
| `rust_lib_localsend_app` | `app/rust_builder` | 0 | `app/rust_builder/.dart_tool/package_config.json` | No test runner launched |

All 13 discovered files are unit tests at this pin. There is no widget test
subsuite to omit. The Rust plugin remains present and prepared for dependency
resolution; its lack of Dart test files is recorded rather than treated as a
successful test execution. The separate `cli` and vendored
`app/rust_builder/cargokit/build_tool` packages have no `*_test.dart` files at this
revision and are outside the app's declared local dependency scope.

The intended selector scope is `--workspace --root app --package common`.
Declared path dependencies bring `app/rust_builder` into that scope. This is
deliberately narrower than automatic discovery of every manifest in the Git
repository. Benchmark execution uses the two package-specific commands above.
Production `dart_affected run --workspace --allow-full` runs its supplied command
in every scoped package, including packages with zero test files. Consequently,
one such command does not implement this benchmark's mixed Flutter and Dart
execution policy. The benchmark must report that distinction and must not
launch a test runner in the zero-test Rust plugin.

The complete endpoint inventory is:

```text
app/test/unit/i18n_test.dart
app/test/unit/model/dto/prepare_upload_request_dto_test.dart
app/test/unit/provider/favorites_provider_test.dart
app/test/unit/provider/last_devices_provider_test.dart
app/test/unit/provider/network_info_provider_test.dart
app/test/unit/provider/receive_history_provider_test.dart
app/test/unit/util/api_route_builder_test.dart
app/test/unit/util/file_path_helper_test.dart
app/test/unit/util/native/content_uri_helper_test.dart
app/test/unit/util/security_helper_test.dart
common/test/unit/model/device_test.dart
common/test/unit/util/network_interfaces_test.dart
common/test/unit/util/task_runner_test.dart
```

Recount from the pinned checkout with
`git ls-tree -r --name-only HEAD app/test common/test | rg '_test.dart$'`.

## Fixed ten-commit window

The window was frozen before inspecting selection or execution timings. It is
the ten first-parent commits ending at the pinned endpoint, without filtering
by changed path, language, or apparent suitability. Each case compares its
complete upstream commit with its immediate first parent. The first case's base
is `a14e610ee015a15b5fcd84c0f46f3033cda9a033`.

| Commit, oldest first | Upstream subject | Test SDK |
| --- | --- | --- |
| [`b6db22f1b5e28df4c9bbff8d64195502dff80792`](https://github.com/localsend/localsend/commit/b6db22f1b5e28df4c9bbff8d64195502dff80792) | Update bug_report.yaml (#2518) | Flutter 3.24.5, Dart 3.5.4 |
| [`ae2780638df1a1356b456ff6043efe03f52eeb69`](https://github.com/localsend/localsend/commit/ae2780638df1a1356b456ff6043efe03f52eeb69) | feat: support windows share sheet (#2555) | Flutter 3.24.5, Dart 3.5.4 |
| [`0b332bdd6185c4c9d274bcc0d1ce580d26c00d8c`](https://github.com/localsend/localsend/commit/0b332bdd6185c4c9d274bcc0d1ce580d26c00d8c) | feat: webrtc discovery (#2204) | Flutter 3.24.5, Dart 3.5.4 |
| [`d7f73b9585e00429d1b9c67ed00ef543d24f6160`](https://github.com/localsend/localsend/commit/d7f73b9585e00429d1b9c67ed00ef543d24f6160) | deps: bump Rust core dependencies | Flutter 3.24.5, Dart 3.5.4 |
| [`13ba9b7008909531c4023b99f75c73b03ca42f4c`](https://github.com/localsend/localsend/commit/13ba9b7008909531c4023b99f75c73b03ca42f4c) | feat: extend http server structure | Flutter 3.24.5, Dart 3.5.4 |
| [`e605e78ebd615bc8542627d08aae5d828760a7fa`](https://github.com/localsend/localsend/commit/e605e78ebd615bc8542627d08aae5d828760a7fa) | feat: add nonce route | Flutter 3.24.5, Dart 3.5.4 |
| [`5a7a15a553a2e25617f5ef79516c1925199fe916`](https://github.com/localsend/localsend/commit/5a7a15a553a2e25617f5ef79516c1925199fe916) | feat: simplify server | Flutter 3.24.5, Dart 3.5.4 |
| [`f57cae55616e6d2f0ab20cad41e0697cba7885e5`](https://github.com/localsend/localsend/commit/f57cae55616e6d2f0ab20cad41e0697cba7885e5) | feat: complete nonce exchange | Flutter 3.24.5, Dart 3.5.4 |
| [`e4c9b0cd3638e3aae04d1c331d8e67052fc2f4d2`](https://github.com/localsend/localsend/commit/e4c9b0cd3638e3aae04d1c331d8e67052fc2f4d2) | docs: add sponsor | Flutter 3.24.5, Dart 3.5.4 |
| [`8ee9b1bd13f4864eaf2caeee77a59833a2af6906`](https://github.com/localsend/localsend/commit/8ee9b1bd13f4864eaf2caeee77a59833a2af6906) | deps: bump flutter from 3.24.5 to 3.32.8 | Flutter 3.32.4, Dart 3.8.1 |

Regenerate the window with
`git log --first-parent --max-count=10 --reverse --format='%H %s' 8ee9b1bd13f4864eaf2caeee77a59833a2af6906`.
Native, documentation, and dependency changes remain in the sample. This is an
operational history sample for this application and period, not an estimate of
the distribution of Flutter changes across applications. No source-only window
was substituted to obtain more selected plans.

The app has ten test files throughout. The first two commits have two `common`
test files and no Rust-plugin package, for twelve test files total. Commit
`0b332bdd6185c4c9d274bcc0d1ce580d26c00d8c` introduces the Rust plugin and the
third `common` test file. The remaining eight cases therefore have thirteen
test files and a zero-test plugin. Preparation must follow each revision's
declared packages rather than require the endpoint's package set in older cases.

## SDKs and dependency replay

The first nine revisions pin Flutter 3.24.5 in their `.fvmrc` and CI workflow.
Their app manifests require `intl ^0.19.0`. The
[endpoint upgrade](https://github.com/localsend/localsend/commit/8ee9b1bd13f4864eaf2caeee77a59833a2af6906)
changes that requirement to `intl ^0.20.2`, changes `path` from 1.9.0 to 1.9.1,
and pins CI to Flutter 3.32.8. Cached Flutter 3.32.4 satisfies the endpoint's
manifest and enforced lockfile, but cannot resolve the preceding nine manifests
because its `flutter_localizations` pins `intl 0.20.2`. No manifest override was
used to bypass that boundary.

| Use | Flutter | Dart | Framework revision | Engine revision |
| --- | --- | --- | --- | --- |
| First nine commits | 3.24.5 | 3.5.4 | `dec2ee5c1f98f8e84a7d5380c05eb8a3d0a81668` | `a18df97ca57a249df5d8d68cd0820600223ce262` |
| Endpoint | 3.32.4 | 3.8.1 | `6fba2447e95c451518584c35e25f5433f14d888c` | `8cd19e509d6bece8ccd74aef027c4ca947363095` |

Flutter 3.24.5 was prepared from a shallow clone of the
[official tag](https://github.com/flutter/flutter/tree/3.24.5), followed by
`bin/flutter --version --machine`. The command succeeded and confirmed Dart
3.5.4 and the framework and engine identities above. The detached tag checkout
reports channel `[user-branch]` and repository URL `unknown source`; Git's origin
is `https://github.com/flutter/flutter.git`. This avoids downloading the full SDK
archive.
The official
[macOS release manifest](https://storage.googleapis.com/flutter_infra_release/releases/releases_macos.json)
identifies that framework revision and the alternative
[macOS ARM64 archive](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_3.24.5-stable.zip),
whose SHA-256 is
`ca9624a6de7a1a8962f2f0a3e2a57b16434ca34f1137b8d9dc68c5ca1f187133`.
The archive hash is release metadata, not a claim that this archive was downloaded.

The endpoint SDK is an existing local installation, rather than the upstream
3.32.8 CI patch. Comparisons must use 3.32.4 for both selected and complete runs
at that revision. A result on 3.32.8 would be a separate environment. Cross-case
timings must not attribute the SDK transition to selection.

The local SDK roots are:

```text
3.24.5: build/bench/.history-research/.sdks/3.24.5
3.32.4: /Users/sebastiansala/.t3/worktrees/dart_affected/t3-af139d5f-c95c4d2c81abff1d/build/bench/.sdks/3.32.4
```

A fresh checkout can fetch the pinned source and its ancestry without checking
out the upstream default branch:

```sh
git clone --filter=blob:none --no-checkout https://github.com/localsend/localsend.git build/bench/.history-research/localsend
git -C build/bench/.history-research/localsend checkout --detach 8ee9b1bd13f4864eaf2caeee77a59833a2af6906
```

From the LocalSend checkout, with `FLUTTER_SDK` set to the appropriate SDK root,
prepare each declared package without changing its manifest:

```sh
cd app
"$FLUTTER_SDK/bin/flutter" pub get --enforce-lockfile
cd ../common
"$FLUTTER_SDK/bin/dart" pub get
cd ../app/rust_builder
"$FLUTTER_SDK/bin/flutter" pub get
```

These three commands succeeded at the endpoint on 3.32.4. Pub emitted existing
`open_filex` default-plugin warnings for desktop platforms; it exited zero and
left tracked inputs unchanged. No native build was run.

A separate disposable checkout of the preceding revision
`e4c9b0cd3638e3aae04d1c331d8e67052fc2f4d2` also prepared all three configurations
with Flutter 3.24.5 and Dart 3.5.4. Its original app lock passed enforcement and
the checkout remained clean. This verifies setup on both sides of the SDK
transition without running another baseline. The earlier SDK incompatibility
was resolved by installing the matching SDK, preserving the frozen window.

The app's configuration resolves `common` through `rootUri: ../../common` and
`rust_lib_localsend_app` through `rootUri: ../rust_builder`, relative to
`app/.dart_tool/package_config.json`. Each dependency also has its own prepared
configuration. All three configurations report Pub 3.8.1 and Flutter 3.32.4.

The endpoint locks have these SHA-256 values:

| Checkout path | Origin | SHA-256 |
| --- | --- | --- |
| `app/pubspec.lock` | Upstream tracked lock, enforcement passed unchanged | `22a392f3b7159ee1b3ecd7bbef06729a471728d801b1d7b9f84d52b132734962` |
| `common/pubspec.lock` | Fresh resolution, ignored upstream | `f05c408f2158d26c798fba06ad3f0bd25ecdcc2d060fc68a3ed91bd7213d4dcb` |
| `app/rust_builder/pubspec.lock` | Fresh resolution, ignored upstream | `774a2105bbeaa12b759edae0fd82377b677922603ae306a079f65a40ca3304b0` |

The preceding revision's separate 3.24.5 setup produced these locks:

| Checkout path at `e4c9b0cd3638e3aae04d1c331d8e67052fc2f4d2` | SHA-256 |
| --- | --- |
| `app/pubspec.lock`, upstream unchanged | `52cbee6f0251d37104024f7b7dc7b358c727340315fc71d6c7f669f49a58dc0b` |
| `common/pubspec.lock`, fresh resolution | `b633ac50b292f04298bf2ce0969158d9651f826326928f007e20860e0273296b` |
| `app/rust_builder/pubspec.lock`, fresh resolution | `1aa0f8db3161079a7d5ff1ed055b953fcca7039507755963c940c3bf17a9a42d` |

The app's two Git dependencies remain at upstream's pinned commits:
`pasteboard` at `58748dae405df5e68a131e4905d48e75d0624be2` and
`permission_handler_windows` at `2dadd8afbf81e0e3e4791d7144e689555e58f649`.
The complete
[upstream app lock](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/app/pubspec.lock)
records hosted hashes and these Git resolutions.

Raw setup artifacts stay under ignored `build/bench/.history-research/`:

- `localsend/` contains the pinned disposable checkout.
- `localsend-locks/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/` preserves all three
  complete lockfiles with their checkout-relative paths.
- `localsend-prior/` and
  `localsend-locks/e4c9b0cd3638e3aae04d1c331d8e67052fc2f4d2/` preserve the
  preceding revision's setup and locks; its setup logs use the
  `localsend-prior-` prefix.
- `localsend-app-pub.log`, `localsend-common-pub.log`, and
  `localsend-rust-plugin-pub.log` preserve setup output.
- `localsend-flutter-version.json`, `flutter-3.24.5-version.json`, and
  `flutter-releases-macos.json` preserve SDK identities and official metadata.
- `localsend-test-inventory.txt` and `localsend-window.txt` preserve the inventory
  and frozen window. `localsend-window-test-counts.tsv` records the per-revision
  app, common, and plugin test counts.

Replays must restore the recorded locks and use `pub get --enforce-lockfile` in
each package. A new common or Rust-plugin resolution is a new dependency input.
The later history runner must preserve locks separately for every revision;
this endpoint setup does not establish dependency replay for all ten commits.

## Baseline evidence

After the other experiment released the machine, one endpoint baseline ran on
2026-11-12 on Apple M5 Pro, macOS 26.7.3, ARM64. The two complete commands used
Flutter 3.32.4 and its Dart 3.8.1.
No services, secrets, emulator, or native application build were needed. No
application, manifest, test, or tracked configuration was changed. The checkout
remained clean, and all three lockfile hashes above were unchanged after testing.

| Package | Complete command | Exit | Files | Actual tests | Loading events | Skips | Failed tests | Command wall time |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `app` | `flutter test --no-pub --reporter json` | 0 | 10/10 | 50 | 10 | 0 | 0 | 9.47 s |
| `common` | `dart test --reporter json` | 0 | 3/3 | 8 | 3 | 0 | 0 | 2.43 s |

`/usr/bin/time -p` measured each complete process, including startup and
compilation. These are single setup observations, not paired performance
comparisons or stable runtime estimates. No selected test execution or history
timing was performed for this research.

Both raw reports parse as JSON event streams with exactly one initial `start`
and one final `done` event whose `success` is true. Their `allSuites` counts and
normalized suite paths match the complete Git inventory: ten app files and
three common files. All suite and test IDs are unique within their reports.
Every started test references a reported suite and has exactly one terminal
`testDone` event with a nondecreasing timestamp and `result: success`. The app
has 60 started and 60 finished events, including ten loader tests. Common has
eleven of each, including three loader tests. Neither report contains an
`error` event or a skipped test.

The ignored raw artifacts are under `build/bench/.history-research/`:

| Artifact | App | Common |
| --- | --- | --- |
| Complete JSON report | `localsend-baseline-app.jsonl` | `localsend-baseline-common.jsonl` |
| Stderr and process timing | `localsend-baseline-app.stderr.log` | `localsend-baseline-common.stderr.log` |
| Process exit status | `localsend-baseline-app.exit` | `localsend-baseline-common.exit` |
| Validated inventory and event counts | `localsend-baseline-app-summary.json` | `localsend-baseline-common-summary.json` |

The raw report SHA-256 values are
`65dd363477dab0edf4ddb216ef6780c6f1b22bb2459d7074e36475ff8cb9b8a5` for app and
`a0c51e768ca464a15d6f04d365ed2441192795ba9c6905854cea4aab800c2697` for common.
The app's stderr contains the same existing `open_filex` plugin warnings seen
during setup. They did not interrupt execution or hide report errors.

This passing endpoint qualifies LocalSend for the preregistered history pilot.
It does not establish passing baselines at the preceding nine revisions; the
history runner must check each unchanged complete suite independently.

## Bounded alternatives and AppFlowy comparison

Pinball at
[`feabc63d4de0d3f9a5f6038334d89a8baa5ed88b`](https://github.com/flutter/pinball/tree/feabc63d4de0d3f9a5f6038334d89a8baa5ed88b)
is an application with many local packages. Its
[CI workflow](https://github.com/flutter/pinball/blob/feabc63d4de0d3f9a5f6038334d89a8baa5ed88b/.github/workflows/main.yaml)
pins Flutter 3.22.2, while its
[manifest](https://github.com/flutter/pinball/blob/feabc63d4de0d3f9a5f6038334d89a8baa5ed88b/pubspec.yaml)
requires Dart `^3.4.3` and `intl ^0.19.0`. Cached Flutter 3.22.0 contains an older
Dart SDK; newer cached Flutter versions pin a conflicting `intl`. No dependency
resolution or baseline was attempted. Its latest history also contains many
Firebase Functions dependency updates.

Compass at
[`9fef1332f3c7e3c5f605d8a7b0ab8b242ba3a633`](https://github.com/flutter/samples/tree/9fef1332f3c7e3c5f605d8a7b0ab8b242ba3a633/compass_app)
is a first-party itinerary sample application with 25 app test files. Its
[manifest](https://github.com/flutter/samples/blob/9fef1332f3c7e3c5f605d8a7b0ab8b242ba3a633/compass_app/app/pubspec.yaml)
resolved without changes on Flutter 3.32.4. Its
[CI project list](https://github.com/flutter/samples/blob/9fef1332f3c7e3c5f605d8a7b0ab8b242ba3a633/tool/flutter_ci_script_stable.sh)
and [test script](https://github.com/flutter/samples/blob/9fef1332f3c7e3c5f605d8a7b0ab8b242ba3a633/tool/flutter_ci_script_shared.sh)
run the app's complete `flutter test` suite. Investigation stopped after setup;
no baseline ran and no passing claim is made. A repository-wide history window
includes unrelated sample applications. LocalSend better matches a deployed
application and exercises declared shared packages.

The existing [AppFlowy Editor pilot](consumer.md#what-the-sample-can-establish)
found 162 of 192 tests directly importing the editor's public export file.
LocalSend's tests instead name concrete providers, DTOs, and utilities. For
example, the
[upload DTO test](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/app/test/unit/model/dto/prepare_upload_request_dto_test.dart)
directly imports several `common` model files, and the
[favorites test](https://github.com/localsend/localsend/blob/8ee9b1bd13f4864eaf2caeee77a59833a2af6906/app/test/unit/provider/favorites_provider_test.dart)
imports its provider and persistence model. This supplies a different dependency
structure; it does not establish narrower selection or faster execution.
