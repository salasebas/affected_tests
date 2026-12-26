# Flutter application regressions

[Thunder](https://github.com/thunder-app/thunder/tree/6618c0433f6a5fe5eb7364d4ad7f857625960a19)
is a Lemmy client. [Lichess](https://github.com/lichess-org/mobile/tree/272c59a58284cb3646a6259669f8724af4ec3f67)
is a chess app. We ran the complete default Flutter suite in each app
before injecting defects. Each edit must break a named test file in the
full run. The selected run must report exactly the same failing files
and test names. Passing tests alone cannot identify unnecessary files.

## Results

[Thunder](thunder.json) has 669 tracked Dart files under `lib/` and
[Lichess](lichess.json) has 595. Both unmodified suites passed.

| App and edit | Selected files | Failures in both runs | Missed |
| --- | ---: | ---: | ---: |
| Thunder, discard explicit ports | 38/68 | 7 | 0 |
| Thunder, show content during initial load | 32/68 | 1 | 0 |
| Lichess, keep inactive emergency clocks bright | 75/201 | 1 | 0 |
| Lichess, remove the notification entry point annotation | 151/201 | 1 | 0 |

The [notification test](https://github.com/lichess-org/mobile/blob/272c59a58284cb3646a6259669f8724af4ec3f67/test/service/notification_service_test.dart#L40-L47)
reads the source and checks the annotation with a regular expression.
It also imports that file. This checks source selection without exercising
background notifications on a device.

The runs used [selector source 83d3655](https://github.com/salasebas/affected_tests/tree/83d3655b1b57820bc8bc7a49d78ed27b7807b477/lib)
and Flutter 3.50.4 with Dart 3.14.4. We compiled the Thunder selector with
Dart 3.14.0 and the Lichess selector with Dart 3.14.4.

## Replay

Use Flutter 3.50.4 with Dart 3.14.4, Git, and a network connection. Run
these commands at the selector repository root. The scripts download
and execute third-party code in disposable checkouts under
`build/bench/.cache/`.

```sh
dart pub get
mkdir -p build/bench
dart compile exe bin/affected_tests.dart -o build/bench/selector
dart run bench/apps/run.dart thunder > build/bench/thunder.json
dart run bench/apps/run.dart lichess > build/bench/lichess.json
```

[The replay](run.dart) enforces each upstream lockfile and uses the pinned
commit as the Git base. Flutter regenerates Thunder's tracked translations
during setup. We restore the committed translations before measuring.
For Lichess we run [the same code generation step as CI](https://github.com/lichess-org/mobile/blob/272c59a58284cb3646a6259669f8724af4ec3f67/.github/workflows/test.yml#L97-L108).
The runner uses four workers. Each defect has one pair of runs, so the
times in the JSON files cannot establish a speedup.

## What the default suite can miss

Lichess has [eight StormCombo tests](https://github.com/lichess-org/mobile/blob/272c59a58284cb3646a6259669f8724af4ec3f67/test/model/puzzle/storm_combo.dart)
in a file named `storm_combo.dart`. Neither the default runner nor the
app's CI glob discovers that file. Running it explicitly on the clean
checkout passed all eight tests. Changing the five-move bonus from
three seconds to four broke two of them. Both the nine selected files
and all 201 default files passed with the defect. Renaming the file to
`storm_combo_test.dart` raised the plan total to 202. We committed that
rename in a disposable checkout before changing the bonus. The selector
then ran ten files, including all eight StormCombo tests, and caught
exactly the same two failures as the explicit run. The original filename
remains outside default discovery for both runners.

A separate local experiment changed the generated serializer in
`lib/src/model/account/home_preferences.g.dart` to always write
`'customButtonEnabled': true`. The [serialization round-trip test](https://github.com/lichess-org/mobile/blob/272c59a58284cb3646a6259669f8724af4ec3f67/test/model/account/home_preferences_test.dart#L17-L32)
failed when run directly. Git [ignores generated files](https://github.com/lichess-org/mobile/blob/272c59a58284cb3646a6259669f8724af4ec3f67/.gitignore#L11-L14),
so the CLI saw no change and selected zero tests. Regenerate outputs
before selection. This experiment models stale local output and does
not demonstrate an omission for a tracked change.

## Reproduce the discovery gap

After the Lichess replay, run this in a clean disposable checkout.
The first run verifies the eight tests before the edit. The last run
should report failures for `bonus current: 5` and `bonus current: 4 getNext`.

```sh
(
  cd build/bench/.cache/lichess || exit 1
  source_file=lib/src/model/puzzle/storm_controller.dart
  test_file=test/model/puzzle/storm_combo.dart
  git diff --quiet HEAD -- "$source_file" || exit 1
  flutter test --no-pub "$test_file" || exit 1
  trap 'git restore -- "$source_file"' EXIT
  sed 's/level: 5, bonus: 3/level: 5, bonus: 4/' "$source_file" > ../../../storm.edit
  cp ../../../storm.edit "$source_file"
  ../../selector run --base HEAD -- flutter test --no-pub -j 4
  flutter test --no-pub -j 4
  flutter test --no-pub "$test_file"
)
```
