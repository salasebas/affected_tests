# Findings from earlier studies

Except for the [`integration_test/` measurement](#selection-under-integration_test),
these studies ran in November 2026. Their runners took up to 46 minutes and
their raw data 8 MB, so only the conclusions stay here. Each link opens the full
report at the commit that holds its runner and data.

| Question | Answer |
| --- | --- |
| Does selection make real commits faster? | Rarely in the two projects measured. None of 11 comparable production commits saved 10% or more. AppFlowy Editor selected about 93% of its files. LocalSend needed full plans, and its suite of about 4 s made the 1.9 s selector expensive. [History](https://github.com/salasebas/affected_tests/blob/4abf222b641825282a52b386f6146d3647c25898/bench/history.md) |
| Can it help an isolated change? | Yes. One shared LocalSend source selected 5 of 13 files, with median savings of 8–11%. [Isolated edit](https://github.com/salasebas/affected_tests/blob/4abf222b641825282a52b386f6146d3647c25898/bench/localsend-source.md) |
| Can coverage remove more tests, as Crystalball does? | Not safely. Coverage missed tests that start a child process, read a file or take a branch that did not run in training. [Experiment](https://github.com/salasebas/affected_tests/blob/9405d03e4137e5a329e5b15a525c236c1887f287/bench/coverage.md), [Crystalball pilot](https://github.com/salasebas/affected_tests/blob/4abf222b641825282a52b386f6146d3647c25898/bench/crystalball-pilot.md) |
| Does the import graph miss anything? | Yes, dependencies that exist only at runtime. A test in `http_parser` starts a Dart process and fails outside the selected plan. [Failure comparison](https://github.com/salasebas/affected_tests/blob/4abf222b641825282a52b386f6146d3647c25898/bench/crystalball-pilot.md#failure-comparison) |
| Would a parser cache help? | Not enough to justify it yet. Parsing took 56 ms of 303 ms in AppFlowy Editor and 830 ms of 1,928 ms in LocalSend. A cache cannot make a plan smaller. [Profile](https://github.com/salasebas/affected_tests/blob/4abf222b641825282a52b386f6146d3647c25898/bench/selector-profile.md) |
| Do historical timings or extra processes help? | No repeatable gain, so both stay opt in. Two Flutter processes in one checkout can fail on shared build files. [Execution](https://github.com/salasebas/affected_tests/blob/9405d03e4137e5a329e5b15a525c236c1887f287/bench/balance.md), [sources](https://github.com/salasebas/affected_tests/blob/9405d03e4137e5a329e5b15a525c236c1887f287/bench/timing-research.md) |
| Do local packages work? | Yes, with `--workspace`. A source edit in `package:file` still selected all five files, because the test framework reaches that package through `glob`. [Local packages](https://github.com/salasebas/affected_tests/blob/9405d03e4137e5a329e5b15a525c236c1887f287/bench/local-packages.md) |
| What do other tools do? | Melos selects whole packages. Flutter Diff Action follows imports with regular expressions. Jest and Vitest also start from a file graph. [Dart tools](https://github.com/salasebas/affected_tests/blob/4abf222b641825282a52b386f6146d3647c25898/bench/dart-selector-comparison.md), [JavaScript tools](https://github.com/salasebas/affected_tests/blob/4abf222b641825282a52b386f6146d3647c25898/bench/selector-strategy-comparison.md), [workspace research](https://github.com/salasebas/affected_tests/blob/9405d03e4137e5a329e5b15a525c236c1887f287/bench/selection-research.md) |

## Selection under `integration_test/`

Measured in December 2026 for
[issue #33](https://github.com/salasebas/dart_affected/issues/33). A copy of the
import graph that also read `integration_test/` replayed the latest commits that
touched each project's `lib/`, `test/` or `integration_test/`. It applied the
CLI's rules for changed files that require a full plan. All counts are test files,
and the second column is the count at the latest commit.

| Project | Integration test files | Changes | Full plan | Selects all | Selects all but one | Selects fewer |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [AppFlowy](https://github.com/AppFlowy-IO/AppFlowy/tree/8fcee27d9bd93aad4ee0191d5d8d915d6a9a4e93/frontend/appflowy_flutter) | 124 | 20 | 8 | 0 | 12 | 0 |
| [Immich](https://github.com/immich-app/immich/tree/a88c60d46e8140536407656fd89468d0e66c9266/mobile) | 6 | 50 | 22 | 0 | 28 | 0 |
| [Ente Photos](https://github.com/ente-io/ente/tree/5d7fff238489b8b50dbf2a349e803cd8d11f85ad/mobile/apps/photos) | 10 | 50 | 34 | 0 | 16 | 0 |
| [Compass](https://github.com/flutter/samples/tree/6e54d9000b5d39be3e29c4938a248da570579347/compass_app/app) | 2 | 20 | 10 | 10 | 0 | 0 |
| [Sentry example](https://github.com/getsentry/sentry-dart/tree/f53d0ec5051790340186d6659e6d24bf7ab881cc/packages/flutter/example) and its local packages | 15 | 30 | 12 | 0 | 12 | 6 |
| Total | | 170 | 86 | 10 | 68 | 6 |

Many of these tests import the app's entry point, a shared helper that starts the
app, or one file that exports a whole package. The sources in `lib/` also import
each other so widely that a test of one feature reaches most of the app. In
AppFlowy, Immich, Ente Photos and Compass, every file in `lib/` reaches either no
integration test file or at least 75% of them. In Sentry, four of the six smaller
selections are empty and the other two have three files.

Limits of this measurement:

- No integration test ran, so there are no run times.
- Imports that do not resolve, such as generated files outside Git, and
  `pubspec_overrides.yaml` are ignored. The CLI requires a full plan for both.
- No `--ignore` pattern was used. Some full plans come only from files such as
  changelogs. Without counting such inputs, 80 of the 86 changes with a full plan
  still reach every integration test file or all but one.

## Decisions

- Let `--test-dir` select tests in a renamed directory or in `integration_test/`,
  but do not promise savings for integration tests. In the projects measured, most
  changes reach every file or all but one.
- Keep the import graph as the only evidence that can leave a test out.
- Keep a complete run in CI for suites that start processes or read files.
- Judge a project by its own plans before adopting selection. The share of
  selected files depends on how its imports are organized.

## Sources for the v1 design

The parser uses the directive AST of [`analyzer`](https://pub.dev/documentation/analyzer/latest/dart_analysis_utilities/parseString.html)
and resolves packages with [`package_config`](https://pub.dev/documentation/package_config/2.2.0/package_config/PackageConfig-class.html).
Changes start at the [merge base](https://git-scm.com/docs/git-merge-base). The
nearest `flutter_test_config.dart` follows Flutter's own
[search](https://github.com/flutter/flutter/blob/ab2912035e/packages/flutter_tools/lib/src/test/test_config.dart).
The [v1 benchmark guide](https://github.com/salasebas/affected_tests/blob/9405d03e4137e5a329e5b15a525c236c1887f287/bench/README.md#implementation-sources) compares the Dart
projects reviewed before building it.
