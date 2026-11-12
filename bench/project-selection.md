# Public Flutter benchmark target

AppFlowy Editor is the substantial Flutter case for the v1 benchmark. It is the
rich-text editor package used by AppFlowy, not the complete AppFlowy application.
The small Dart `args` fixture remains as a separate control.

## Verified source

The fixture is pinned to
[`01eccc6ee36bd07698bd80915289fe7070478cd2`](https://github.com/AppFlowy-IO/appflowy-editor/tree/01eccc6ee36bd07698bd80915289fe7070478cd2).
Its [manifest](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/pubspec.yaml)
uses Flutter and hosted or Git dependencies, with no root-level path dependency
or Dart workspace. Its
[test workflow](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/.github/workflows/test.yml)
runs `flutter test --coverage` on desktop runners and pins Flutter 3.38.5.

In a temporary checkout, the complete suite passed with Flutter 3.50.0 and Dart
3.14.0. The package contains 196 `test/**/*_test.dart` files. Recount from that
checkout with:

```sh
rg --files test | rg '_test.dart$' | wc -l
```

The recorded benchmark uses `flutter test --no-pub --reporter json`. No server,
account, emulator, or test-source patch was needed for the passing baseline.
Flutter 3.50's `pub get` rewrites the root and example `analysis_options.yaml`
files. The runner explicitly restores those two tracked files to the pinned
revision after dependency resolution, and records their names in the JSON.
The clean-plan check rejects any other unexpected tracked or untracked input.

## What this case measures

The source target is
[`PathExtensions.next`](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/document/path.dart).
Its existing [path tests](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/core/document/path_test.dart)
check that the last component advances by one. The regression changes that
increment to two. Selected and complete runs must report matching failures.

Many tests import the public `appflowy_editor.dart` export file. A source edit
can therefore select most of this suite under a file-level graph. The benchmark
keeps that outcome visible and also times a one-test-file edit. It does not
promise that a larger fixture produces a larger speedup.

## Other projects considered

- [The complete AppFlowy app](https://github.com/AppFlowy-IO/AppFlowy) includes Rust and local Flutter packages. That is a useful workspace follow-up, but exceeds v1's package-local selection boundary.
- [Google's Pinball app](https://github.com/flutter/pinball/blob/main/pubspec.yaml) has several local path dependencies. Removing those dependencies would change the project being measured.
- [Zulip's Flutter app](https://github.com/zulip/zulip-flutter/blob/main/pubspec.yaml) currently has a local `zulip_plugin` dependency and requires a development Dart SDK. It needs a separate compatible fixture plan.
- [VGV's Slide Puzzle](https://github.com/VGVentures/slide_puzzle/blob/main/pubspec.yaml) requires Dart below 3. It would require a separate old Flutter SDK.

AppFlowy Editor provides a public company-maintained Flutter suite while keeping
the current selector's package boundary intact. These source observations do
not claim that the other projects' test suites were executed.
