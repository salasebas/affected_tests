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

Install once and reuse `affected_tests` for repeated runs. If your project
already pins the tool as a dev dependency, use `dart run affected_tests`
to follow its lockfile. The [startup measurements](bench/startup/launch.md)
show when the native executable pays for its build.

In `v0.2.0`, the CLI lacks `--isolated-packages` and `--name-first`.
The GitHub Action in that release also lacks `--isolated-packages`.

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
- After changing dependencies, run `dart pub get` or `flutter pub get` again.
  A stale lockfile or package configuration can hide a path dependency.

## Select across packages

The CLI follows imports into path dependencies and Dart workspace members.
If a test reaches a broken export in a path dependency, the CLI requests
a full run, even when that dependency lives outside the repository.

Add `--workspace` to select tests across the repository. First resolve
dependencies for every package with the requested test directory, or skip
a package with `--ignore 'fixtures/app/**'`.
By default, `run` tests one package at a time. If packages share no ports,
files, or other state, use `--jobs 4` to test up to four at once. Each
package prints its output when it finishes.

If tests, generators, and child processes cannot read unrelated packages,
use `--isolated-packages` to skip changes in those packages.

```sh
affected_tests select --base origin/main --root packages/client --isolated-packages
```

Editing `packages/server/lib/main.dart` normally requests a full run in
`client`. Isolation selects zero files if `server` is outside the client's
resolution and import graph. The plan lists eligible paths in `isolated_files`
and both ends of renames in `changed_files`. A matching `--full-on` wins.

With `--workspace`, isolation keeps every package a full run would visit.
That includes any package with the directory named by `--test-dir`, even
if it has no `*_test.dart` files. Resolved dependencies and files the tests
load stay in scope, even through symbolic links.

Isolation covers Dart files under `lib/`, `bin/`, and `test/`, Markdown
at the package root, and a standalone package's own manifest. Unknown
inputs, assets, and shared configuration still request the full suite.
See the [single-package](bench/monorepo/README.md) and
[workspace](https://github.com/salasebas/affected_tests/blob/43fe9c42ec50ab1635fc3c54d785d4a0e299f351/bench/monorepo/workspace.md) examples.

Run `affected_tests --help` for all options.

### Pass tests with matching names first

```sh
affected_tests run --base origin/main --name-first -- dart test
```

If you edit `html_document_decoder.dart`, `run --name-first` passes
`html_document_decoder_test.dart`, `html_document_test.dart`, and
`html_test.dart` ahead of other selected tests. It matches the whole name
or a prefix up to an underscore. Names come from all Dart paths in
`changed_files`, even ignored paths or paths in another package. Each
package keeps the plan order within both groups. The runner controls
when tests start. The JSON plan and full runs stay the same.

Use this option with the CLI's `run` command only. It is unavailable
with `--timings`, `select`, or the GitHub Action.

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

#### Reuse a pinned Flutter version (experimental)

On macOS and Linux, use `--experimental-version-cache` only with a pinned
stable Flutter SDK, a trusted local timing file, and a fixed environment.

```sh
affected_tests run --base origin/main --timings .dart_tool/timings.json --experimental-version-cache -- flutter test
```

After a successful run with measurements, the CLI can skip
`flutter --version --machine` when the command, lockfile, launcher, SDK
revision, and Flutter metadata still match. Use an absolute SDK launcher
or put its `bin` directory on an absolute `PATH`. Wrappers and unsupported
SDKs fall back to the version query. Changes to shell tools or environment
variables can go undetected. A hit could then hide a version check failure
or use old durations to order tests. Omit the flag to always query Flutter.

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

The Action publishes the JSON `plan`. If you set `command`, the Action at
`v0.2.0` recalculates the plan before running your tests. The Action in
this revision reuses the published plan. Omit `command` to select only.

With `--workspace`, read each package's tests from `plan`. The `tests`
output is empty in that mode.
See [action.yml](action.yml) for all inputs and outputs.

[Benchmark results](bench/baseline.md) · [Profile CLI startup](bench/startup/README.md) · [Contributing](CONTRIBUTING.md)
