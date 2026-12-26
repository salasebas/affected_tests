# affected_tests

[![CI](https://github.com/salasebas/affected_tests/actions/workflows/ci.yml/badge.svg)](https://github.com/salasebas/affected_tests/actions/workflows/ci.yml)

Run only the Dart or Flutter tests that depend on your Git changes.

If you edit `lib/cart.dart`, `affected_tests` selects tests that import it,
even through another file. It follows imports, exports, and parts. If you
edit `pubspec.yaml`, an asset, or anything else it can't trace to tests, it asks
for the whole suite.

## Quick start

You need Git and Dart 3.10 or later. Install the CLI and add
[Dart's install directory](https://dart.dev/tools/dart-install#add-installed-tools-to-your-path)
to your `PATH`.

```sh
dart install affected_tests
```

In your package, fetch the base ref and resolve dependencies. For Flutter, use
`flutter pub get` and replace `dart test` with `flutter test --no-pub`.

```sh
git fetch origin main
dart pub get
affected_tests select --base origin/main
affected_tests run --base origin/main -- dart test
```

`select` prints a [JSON plan](example/README.md) for changes since your branch
diverged from `origin/main`. It includes staged and unstaged changes, plus
untracked files that Git doesn't ignore.

| Plan | What `run` does |
| --- | --- |
| `selected` | Adds the listed files to the command after `--`. An empty list runs nothing. |
| `full` | Runs your command for the whole test directory. Use `--no-allow-full` before `--` to exit with code 65 instead. |

## When selection can miss a test

- If a test runs `lib/server.dart` in a separate process or reads it as a file
  without importing it, the CLI can miss that test. Use
  `--full-on 'lib/server.dart'` to require the whole suite when it changes.
  Write paths from the repository root, with `/` and exact case.
- Documentation changes also need the whole suite unless you add
  `--ignore '**.md'`. Ignore only files that can't affect tests. The CLI skips
  every file you name, even a Dart source, so a wide pattern can skip a needed
  test.
- Plans list only `*_test.dart` files. If a custom `filename` in
  `dart_test.yaml` includes other names, run the whole suite.
- Each run covers one directory. To cover both `test/` and `integration_test/`,
  run once with the defaults and again with `--test-dir integration_test`.
- If a dependency imports your package, it must declare it in its
  `pubspec.yaml`. Otherwise, the CLI can miss the tests that reach your code
  through that dependency.
- After you change a dependency to a local path, run `dart pub get` again. The CLI
  follows the paths that the last resolution wrote.

## Check callers of an extension

By default, a change to an extension method selects every test that loads
the file. If tests use only static dependencies, you can check which tests
could call the [edited member](bench/README.md#extension-members).

```sh
affected_tests select --base origin/main --check-extensions
```

For example, changing the predicate in `asyncWhere` selects one file
instead of 21. The extra check runs `dart analyze` on the changed file
using the SDK on your PATH and the project's analyzer settings. It can
cost more than the tests it saves. Use it only in trusted projects where
analysis reports compilation errors for your test platform. Keep the
default for runtime file reads, custom runners, reflection, or suppressed
errors. Use `--full-on` for inputs the import graph cannot see.

## Select across packages

The CLI follows imports into path dependencies and Dart workspace members. Add
`--workspace` to select tests in every package of the repository. Resolve them
all first, or skip one with `--ignore 'fixtures/app/**'`. `run` tests one package
at a time. Add `--jobs 4` to test four at once if their tests share no ports,
files, or other state. Each package then prints its output when it ends.

If tests, generators, and child processes cannot read unrelated packages,
use `--isolated-packages` to skip changes in those packages.

```sh
affected_tests select --base origin/main --root packages/client --isolated-packages
```

For example, editing `packages/server/lib/main.dart` normally requests a
full run in `client`. With isolation, the plan selects zero files if
`server` is a separate package outside the client's resolution and import
graph. The plan lists paths that qualify for isolation in `isolated_files`
and keeps both ends of renames in `changed_files`. A matching `--full-on`
always wins, even for a path listed in `isolated_files`.

Isolation covers Dart files under `lib/`, `bin/`, and `test/`, Markdown
at the package root, and a standalone package's own manifest. Unknown
inputs, assets, and shared configuration still request the full suite.
See [the monorepo replay](bench/monorepo/README.md) for examples.

Run `affected_tests --help` for all options.

### Run slower files first

Use `--timings` to record durations and pass slower files first on later runs.
The test runner controls concurrency. Remove `--shards` and move
`--concurrency` after `-- dart test` or `-- flutter test`.

```sh
affected_tests run --base origin/main --timings .dart_tool/timings.json -- dart test --concurrency=4
```

Timing requires a selected plan in one package's default `test/` directory.
Keep old timing files out of Git. They can contain the full test command.
A successful timed run with measurements replaces the old history.

## GitHub Action

Use `fetch-depth: 0` so Git can find the base commit. The example fails the
step on a `full` plan. To run the whole suite in that case, add
`allow-full: true` under `with` on the last step.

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
      - uses: salasebas/affected_tests@v0.3.0
        with:
          base: ${{ github.event.pull_request.base.sha }}
          command: dart test
```
<!-- x-release-please-end -->

Keep pull request text, including titles and branch names, out of `options`
and `command`. The Action can't run Flutter tests on Windows.

The `plan` output lists the tests of each package. With `--workspace`, the
`tests` output is empty.
See [action.yml](action.yml) for all inputs and outputs.

[Benchmark results](bench/README.md) · [Contributing](CONTRIBUTING.md)
