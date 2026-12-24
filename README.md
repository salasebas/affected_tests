# affected_tests

[![CI](https://github.com/salasebas/affected_tests/actions/workflows/ci.yml/badge.svg)](https://github.com/salasebas/affected_tests/actions/workflows/ci.yml)
[![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)

Run the Dart and Flutter tests your Git change can reach.

```sh
affected_tests select --base origin/main
affected_tests run --base origin/main -- flutter test --no-pub
```

The CLI follows the imports, exports, and parts of your current sources and selects
the tests that reach a changed file. When it cannot tell which tests a change
affects, it asks for the full suite.

## Install

You need Git and Dart 3.8 or later.

```sh
dart pub global activate affected_tests
```

Add the [pub cache's executable directory](https://dart.dev/tools/pub/cmd/pub-global#running-a-script-from-your-path)
to your `PATH`. Run `dart pub get` or `flutter pub get` in the target package, and
fetch the base ref, before you use the CLI. Selection never changes your checkout.

To run it on a machine without Dart, compile an executable from a clone of this
repository. CI tests the compiled CLI on Linux, macOS, and Windows.

```sh
dart pub get
dart compile exe bin/affected_tests.dart -o affected_tests
```

## Select tests

`select` prints a JSON plan:

```json
{
  "mode": "selected",
  "reason": "Tests transitively depend on the changed Dart sources.",
  "base": "<merge-base commit SHA>",
  "head": "<HEAD commit SHA>",
  "changed_files": ["lib/cart.dart"],
  "ignored_files": [],
  "tests": ["test/cart_test.dart"],
  "total_tests": 12
}
```

Changes are the commits since the merge base of `--base` and `HEAD`, plus staged,
unstaged, and untracked files that Git does not ignore. `changed_files` is relative
to the repository and `tests` to the package.

A `full` plan means that you need to run the whole directory, not only the files it
lists. Its `reason` says what required it. A `selected` plan can be empty. Its `reason` then says why no test needs to run.

**Risk:** plans list only `*_test.dart` files. If `dart_test.yaml` sets another
`filename`, selection misses those files, so run the whole suite instead.

| Option | Use |
| --- | --- |
| `--root <package>` | Package directory. Defaults to the current directory. |
| `--test-dir <name>` | [Test directory](#choose-the-test-directory). Defaults to `test`. |
| `--workspace` | Select across [local packages](#select-across-local-packages). |
| `--ignore <glob>` | [Skip paths](#ignore-or-force-paths) that cannot affect the tests. Repeatable. |
| `--full-on <glob>` | [Require a full plan](#ignore-or-force-paths) when a path changes. Repeatable. |
| `--explain` | Add the shortest import chain from each selected test to a change. `select` only. |

## Run the plan

```sh
affected_tests run --base origin/main --allow-full -- flutter test --no-pub
```

`run` appends the selected files to the command after `--` and runs it from
`--root`. The plan goes to stderr. An empty `selected` plan runs nothing.

A full plan runs your command without file paths, so use a command that runs the
whole suite. Without `--allow-full`, a full plan runs nothing and exits 65.

| Result | Exit status |
| --- | ---: |
| Valid selection, or empty selected run | 0 |
| Invalid command or options | 64 |
| Invalid sources, metadata, or Git history, or a full run that is not allowed | 65 |
| Executed test command | Its exit status |

## Use the GitHub Action

<!-- x-release-please-start-version -->
```yaml
on: pull_request

permissions:
  contents: read

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 0
      - uses: dart-lang/setup-dart@v1
      - run: dart pub get
      - uses: salasebas/affected_tests@v0.2.0
        with:
          base: ${{ github.event.pull_request.base.sha }}
          command: dart test
```
<!-- x-release-please-end -->

Before the Action runs, put Dart 3.8 or later on the `PATH` and resolve your package.
Set `fetch-depth: 0`, because the step fails if the base commit is missing. The Action
needs no token.

The Action runs the CLI from the tag or commit you pin. Pub picks the versions of the
CLI's dependencies for your Dart SDK, as it does with `dart pub global activate`.

| Input | Use |
| --- | --- |
| `base` | Ref or commit to compare with. Required. |
| `root` | Package directory, relative to the workspace. Defaults to the workspace. |
| `options` | Options that both `select` and `run` accept, such as `--workspace` or `--ignore=**.md`. Except `--base` and `--root`, which have their own inputs. |
| `command` | Test command. Without it, the Action only selects. |
| `allow-full` | Set to `true` to run the whole suite on a full plan. Otherwise, a full plan fails the step when you set `command`. |

The Action splits `options` and `command` on whitespace, without a shell, and rejects
quotes. Do not put pull request text, such as a title or a branch name, in either one.

**Windows:** the Action cannot run Flutter tests, because Flutter is a batch file there
and Windows runs batch files in a shell. Run Flutter tests on Linux or macOS.

| Output | Value |
| --- | --- |
| `mode`, `reason` | From the plan. |
| `tests` | JSON array of the plan's files. Empty with `--workspace`, so read `plan`. |
| `selected-count`, `total-count` | Files in the plan, and all test files. |
| `plan` | The whole JSON plan. |

The Action sets the outputs even if the tests fail or it rejects a full plan.

## Choose the test directory

If your tests are not in `test/`, name their directory:

```sh
affected_tests run --base origin/main --test-dir tests -- dart test
affected_tests run --base origin/main --test-dir integration_test -- flutter test -d <device>
```

- Use the exact name of one directory at the package root, not a path or a link.
- A full run appends any directory other than `test` to your command. Do not add it
  yourself.
- A change that only tests in an unselected `test/` or `integration_test/` reach
  selects nothing. Run the command once for each directory you need.
- Tests that start the whole app reach most of `lib/`, so expect them to run for
  most changes.

## What requires a full plan

- Deletions, renames, file type changes, and unmerged paths.
- Anything other than a Dart source in `lib/` or a test directory, such as assets,
  native code, manifests, lockfiles, and documentation.
- `flutter_test_config.dart`, and Dart files in directories named `fixtures`,
  `goldens`, or `assets`.
- Dart sources that no test reaches, imports that do not resolve, and symbolic
  links. In an unselected test directory, imports and links count only if a selected
  test needs them.
- Without `--workspace`: path dependencies, Dart workspaces, and dependencies that
  [depend on your package](#dependencies-on-your-package).

### Runtime dependencies

The CLI sees imports, not runtime access. It misses a test that starts a Dart
process or reads a Dart source without importing it. Name those inputs with
`--full-on`, or keep a complete run in CI.

### Dependencies on your package

A dependency can import the package you are testing. For example, `package:test`
uses `package:path`, so a test in `path` can reach `lib/path.dart` through
`package:test` alone. The CLI requires a full plan when a dependency lists your
package under `dependencies` in its `pubspec.yaml`. If a dependency imports it without declaring it,
tests can be missed. `--workspace` follows these imports and can still select tests.
From your package's directory, add `--package .` to limit it to that package and its
local dependencies.

## Ignore or force paths

```sh
affected_tests run --base origin/main --allow-full \
  --ignore '**.md' --ignore 'apps/api/**' \
  --full-on 'lib/src/http_date.dart' -- dart test
```

**Risk:** the CLI cannot check that an ignored file is safe to ignore. If a test
reads it, a change to that file no longer runs the test.

- Patterns use [`glob` syntax](https://pub.dev/packages/glob#syntax) and match the
  whole path relative to the repository, even with `--root`. Quote them.
- Patterns are case-sensitive and use `/` on every platform.
- `*.md` matches only the repository root. `**.md` matches any depth.
- `--full-on` wins when both match.
- `--ignore` exits 65 if a pattern matches a file that selection depends on, such as
  a Dart source or a manifest in the package. Changed symbolic links are never
  ignored, and a rename is ignored only if both paths match.

## Select across local packages

```sh
affected_tests run --base origin/main --workspace -- dart test
```

`--workspace` covers every package in the repository and follows imports between
them. Resolve all of them first. Package names must be unique.

To cover fewer packages, repeat `--package <path>`, relative to the current directory.
The scope is then `--root`, those packages, and their local dependencies. Include
every package whose tests you want to protect.

The plan replaces `tests` with `packages`, sorted by `root`:

```json
{
  "name": "app",
  "root": "packages/app",
  "working_directory": "/checkout/packages/app",
  "tests": ["test/cart_test.dart"],
  "total_tests": 12
}
```

`run` uses the same command in each package, one at a time, and returns the first
failing status. A full plan runs it in every package, so the command must work in
packages without tests. With a `--test-dir` other than `test`, packages without
that directory are skipped.

If a package is nested inside another package's test directory, the tests in its own
directory of that name run from the nested package. Its other tests run from the outer
package, as they do with `dart test`. If the nested package has tests in its own
directory but is not in the same Dart workspace as the outer package, every change
requires a full plan, because each package can load a different copy of a dependency.

## Run in parallel

Timed runs order files by how long they took before. They are opt in and support one
package under `test/`.

```sh
affected_tests run --base origin/main --timings .dart_tool/affected-timings.json \
  --shards 2 --concurrency 4 -- dart test
```

`--shards` limits the runner processes and `--concurrency` the test files that run
at once across them. Flutter requires `--shards=1`.

Pass only long runner flags or `--option=value`. The CLI sets the paths, concurrency,
sharding, and file reporters. Full plans are rejected, so run those without
`--timings`. Keep the history file out of Git and use one per environment. It never
changes which tests are selected, and it updates only after a successful run.

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md) for checks and releases, and the
[benchmark](bench/README.md) for measured results on real projects.

## License

[BSD 3-Clause](LICENSE)
