# dart_affected

[![CI](https://github.com/salasebas/dart_affected/actions/workflows/ci.yml/badge.svg)](https://github.com/salasebas/dart_affected/actions/workflows/ci.yml)
[![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)

Select and run affected test files in one Dart or Flutter package.

```sh
dart_affected select --base origin/main
dart_affected run --base origin/main -- flutter test --no-pub
```

The CLI builds a dependency graph from your current `lib/` and `test/` sources.
It follows imports, exports, parts, and every conditional branch, then selects
the tests that reach a changed file. It does not need an earlier test run.

**Status:** working v1, not yet published to pub.dev. Selection is package-local
and conservative. Unknown inputs stop execution or require an explicit full run.

## Install from source

Requires Git and Dart 3.8 or later. Flutter packages also need Flutter.
Activate with a Dart SDK at least as new as the target package's language version.

```sh
dart pub global activate --source git https://github.com/salasebas/dart_affected.git
```

Add the [pub cache's executable directory](https://dart.dev/tools/pub/cmd/pub-global#running-a-script-from-your-path)
to your `PATH`. Run `dart pub get` or `flutter pub get` in the target package
before selection. The CLI reads its package configuration without changing it.

To use a local checkout:

```sh
dart pub get
dart pub global activate --source path .
```

## Select tests

```sh
dart_affected select --base origin/main --root path/to/package
```

`select` prints one JSON object on stdout:

```json
{
  "mode": "selected",
  "reason": "Tests transitively depend on the changed Dart sources.",
  "base": "<merge-base commit SHA>",
  "head": "<HEAD commit SHA>",
  "changed_files": ["lib/cart.dart"],
  "tests": ["test/cart_test.dart"],
  "total_tests": 12
}
```

`base` is the unique merge base of your ref and `HEAD`. Changes include commits
since that base, staged edits, unstaged edits, and untracked non-ignored files.
Deleted paths and both sides of a rename are retained. `changed_files` uses
Git repository-relative paths. `tests` uses package-relative paths with `/`
separators. Lists are sorted. The checkout is never modified.

A `selected` plan with no changed files has an empty `tests` list and explains
why nothing runs. A `full` plan lists every `test/**/*_test.dart` file and gives
the first reason that prevents safe selection.

Fetch the base ref yourself. Missing or shallow history exits with an error;
the CLI does not fetch or guess a base. There is no `--head` option.

## Run the plan

```sh
dart_affected run --base origin/main -- dart test
dart_affected run --base origin/main --root app -- flutter test --no-pub
```

Put runner options after `--`. The process runs from `--root`, which defaults
to the current directory. The plan goes to stderr, leaving stdout to the runner.
Selected test paths are appended through Dart's process argument list without
enabling `runInShell`. On Windows, the operating system can still use a shell
for `.bat` and `.cmd` runners, as documented by
[`Process.start`](https://api.dart.dev/dart-io/Process/start.html).
The runner's exit status is preserved. An empty selected plan launches nothing.

A full plan exits 65 and launches nothing unless you opt in:

```sh
dart_affected run --base origin/main --allow-full -- flutter test --no-pub
```

For a full plan, the command runs exactly as supplied, with no appended paths.
Use a command that runs your complete suite.

| Result | Exit status |
| --- | ---: |
| Valid selection, or empty selected run | 0 |
| Invalid command or options | 64 |
| Invalid inputs, or full run without `--allow-full` | 65 |
| Executed test command | Its exit status |

## Selection boundaries

Relative and this package's `package:` URIs are resolved with `package_config`.
SDK and external hosted dependencies are graph boundaries. Generated Dart files
are parsed like other sources. Test helpers and cycles are included.
Tests also depend on their nearest `flutter_test_config.dart`, including a
configuration at the package root. Its imported helpers retain those tests.

These inputs require a full plan:

- Deletions, renames, file type changes, and unmerged paths.
- Dart sources with no mapped dependent test, unresolved directives, and symlinks.
- Local path dependencies and Dart workspaces, including transitive path dependencies recorded in the lockfile.
- Manifests, lockfiles, overrides, SDK selection, test configuration, and code-generation configuration.
- Assets, fixtures, goldens, native files, localization inputs, and other paths outside the supported Dart source roots.

`flutter_test_config.dart` and files in directories named `fixtures`, `goldens`,
or `assets` require a full plan even when they are Dart files. Documentation
changes also require a full plan in v1. There is no ignore configuration yet.

Unreadable files, malformed Dart, invalid package metadata, and invalid or
ambiguous Git history exit 65 without producing a plan or executing tests.
This is a file dependency graph. It does not resolve symbols or infer runtime
file access. Changes to runtime inputs must remain visible to Git.

## Benchmarks

The [benchmark](bench/README.md) uses pinned checkouts of Dart's `args`
and AppFlowy Editor's 196-file Flutter test suite. It measures selector time
separately from tests and checks that selected and full runs detect the same
injected failures.

The source edits select 9/10 Dart test files and 181/196 Flutter test files.
A test-only edit selects one file. Fewer files do not guarantee a faster run.
The results include process startup and show the cost of selection, including
cases where it does not pay off.

The separate [consumer pilot](bench/consumer.md) checks five ordinary upstream
AppFlowy Editor changes against independent complete runs, then recommends
whether to adopt selection for that project.

```sh
dart run bench/run.dart
```

## Development

```sh
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test test/cli_test.dart
dart pub publish --dry-run
```

CLI tests use real temporary Git repositories and a compiled executable.
See [CONTRIBUTING.md](CONTRIBUTING.md) for the pull request and release process.
See [bench/README.md](bench/README.md#implementation-sources) for the parser APIs
and Dart prior art evaluated for v1.

## License

[BSD 3-Clause](LICENSE)
