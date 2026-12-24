# Findings from earlier studies

These studies ran in November 2026. Their runners took up to 46 minutes and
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

## Decisions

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
