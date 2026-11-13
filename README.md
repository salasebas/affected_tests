# dart_affected

[![CI](https://github.com/salasebas/dart_affected/actions/workflows/ci.yml/badge.svg)](https://github.com/salasebas/dart_affected/actions/workflows/ci.yml)
[![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)

Select and run affected test files in Dart or Flutter packages.

```sh
dart_affected select --base origin/main
dart_affected run --base origin/main -- flutter test --no-pub
```

The CLI builds a dependency graph from your current `lib/` and `test/` sources.
It follows imports, exports, parts, and every conditional branch, then selects
the tests that reach a changed file. It does not need an earlier test run.

**Status:** working v1, not yet published to pub.dev. Prepared local packages can
opt into `--workspace`. Unknown inputs stop execution or require a full run.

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
| Invalid inputs, or full run without `--allow-full` or with `--timings` | 65 |
| Executed test command | Its exit status |

## Select across local packages

Prepare dependencies before selection. For a Pub workspace, run `dart pub get`
once at its root. For separate path packages, prepare each package.

```sh
dart_affected select --base origin/main --workspace
dart_affected run --base origin/main --workspace -- dart test
```

`--workspace` discovers tracked and untracked non-ignored `pubspec.yaml` files
in the Git repository. Each package must have valid resolved metadata. It follows
workspace members and path dependencies declared in manifests or lockfiles.
Ownership and import
resolution come from `package_config`, rather than directory names. Missing
packages or conflicting resolutions exit 65 without a plan. Selection remains
read-only. All packages must be inside the same Git repository.
Package names must be unique within the scope.

For a deliberate subset, supply additional roots with repeated `--package`.
Paths are relative to the invoking directory. This replaces repository-wide
manifest discovery with `--root`, the supplied roots, and their resolved local
packages. Include every consumer whose tests you want to protect. A change
outside that scope requires a full plan for the scoped packages.
Shared workspace metadata is still inspected when the workspace root's tests
are outside the scope. Workspace globs discover directories on disk and require
every member to match the prepared resolution.

```sh
dart_affected select --base origin/main --workspace --root packages/app \
  --package packages/shared --package packages/other_app
```

The opt-in workspace plan replaces the single-package `tests` field with
`packages`. Other top-level fields retain their meaning. Each package has this
shape, including packages with no selected tests:

```json
{
  "name": "app",
  "root": "packages/app",
  "working_directory": "/checkout/packages/app",
  "tests": ["test/cart_test.dart"],
  "total_tests": 12
}
```

`root` is repository-relative, `working_directory` is absolute, and `tests`
is package-relative. Packages are sorted by `root`, and test paths are sorted.
The top-level `total_tests` counts all files across packages. Edges cross local
imports and exports, including every conditional branch, parts, and cycles.
Tests keep their package's nearest Flutter test configuration. Every import in a
test's dependency chain uses that test package's resolution, including imports
inside dependencies. Hosted dependency libraries are followed when imported;
their tests never join the runnable scope. Identical resolutions share a graph.

Execution visits packages sequentially in plan order, using the command you
supply from each package's directory. Supply a command that works for every
package in the scope. Use separate scopes when packages require different SDKs
or runners. No runner is inferred. Empty groups launch nothing.
All non-empty groups run even if one fails, and the first nonzero exit status is returned. A full plan still requires
`--allow-full` and runs the command without appended paths in every scoped
package, including packages with no discovered test files. The supplied complete
command must handle those packages. Timed execution is currently single-package
only.

Manifests, lockfiles, overrides, shared configuration, unknown paths, deletions,
and renames require a full plan across the scope. Local dependencies outside
the repository and `pubspec_overrides.yaml` also
require a full plan. Malformed metadata fails before a plan. Ordinary
single-package commands retain the existing JSON and conservative local-package
fallback.

## Balance selected files with timing history

Timing and parallel workers are opt in. The existing `select` output and
ordinary `run` behavior stay the same.

```sh
dart_affected run --base origin/main --timings .dart_tool/affected-timings.json \
  --shards 1 --concurrency 4 -- flutter test --no-pub
dart_affected run --base origin/main --timings .dart_tool/affected-dart-timings.json \
  --shards 2 --concurrency 4 -- dart test
```

`--shards` caps runner processes. `--concurrency` is the total number of suite
slots across those processes. Both default to one in timed mode. There are at
most `min(shards, concurrency, selected files)` non-empty groups. Slots are
divided evenly; earlier groups receive any remainder. Choose limits for your
machine's memory and shared resources. Preparation such as `flutter pub get`
runs once before this command. Use `--no-pub` to avoid repeating it per worker.

Flutter requires `--shards=1`. Concurrent Flutter invocations share build
artifacts and can fail even after dependency preparation. One runner uses
Flutter's native suite concurrency and receives files in historical duration
order. Multiple local worker processes are supported for Dart tests.

Each file appears in exactly one group. Files are ordered by descending estimated
duration, then path, and assigned to the lightest group. Equal loads prefer fewer
files, then the earlier group. A slow file remains indivisible. Unknown files use
the median known duration, with a minimum estimate of 1 ms. With no history, all
files have the same estimate. The group list and each worker's status go to stderr.

Timed mode accepts `dart test` and `flutter test`, including absolute executable
paths. Runner options must use long flags or `--option=value`, for example
`--reporter=expanded`. Extra test paths, runner concurrency, native shard options,
and file reporters are rejected because the executor owns them. Full plans still
require `--allow-full`; execute them without `--timings` to preserve the complete
runner command. Empty selected plans launch nothing.

The [JSON reporter protocol](https://github.com/dart-lang/test/blob/master/pkgs/test/doc/json_reporter.md)
provides test intervals per suite. Timings include test bodies and hooks, with
overlapping intervals counted once per suite. They exclude virtual suite-loading
tests, process startup, and dependency preparation. An additional file reporter
keeps your console reporter available. Concurrent workers share the console, so
their output can interleave.

The versioned JSON history uses package-relative paths. Its environment identity
contains the runner command, version identity, and lockfile contents. Flutter
uses `--version --machine` without its local SDK path, so relative SDK age text
cannot expire the cache. Dart uses `--version`. Records
expire after 30 days. Missing, incompatible, malformed, or expired history affects
grouping estimates only; it never removes selected files. Put the cache in an
ignored directory, and use one writer per cache path. Use separate caches for
different environments that have the same runner and lockfile, such as different
hardware or environment variables.

History updates atomically only when every worker exits zero and reports a
complete successful run. Only files with a non-skipped test update their duration.
Skipped files keep any valid prior timing, or use the unknown-file estimate.
They do not block updates for the other files. Failed, interrupted, and incomplete
reports leave history unchanged, as do runs with no measured test durations.
Timing-report and cache-write warnings do not change a successful runner status.
All started workers are awaited. If several fail, the first nonzero status in
group order becomes the command's exit status.

See [implementation research](bench/timing-research.md) and the
[execution benchmark](bench/balance.md) for sources, overhead, and measured limits.
Extra shards remain opt in until a real suite shows a repeatable end-to-end gain.

## Selection boundaries

Relative and this package's `package:` URIs are resolved with `package_config`.
SDK libraries are graph boundaries. In single-package mode, external hosted
dependencies are also boundaries. Generated Dart files
are parsed like other sources. Test helpers and cycles are included.
Parsing uses the owning package's language version when its metadata supplies
one; documentation warnings do not invalidate otherwise valid Dart source.
Tests also depend on their nearest `flutter_test_config.dart`, including a
configuration at the package root. Its imported helpers retain those tests.

These inputs require a full plan:

- Deletions, renames, file type changes, and unmerged paths.
- Dart sources with no mapped dependent test, unresolved directives, and symlinks.
- Local path dependencies and Dart workspaces in single-package mode. Use `--workspace` to follow prepared packages in the same repository.
- Manifests, lockfiles, overrides, SDK selection, test configuration, and code-generation configuration.
- Assets, fixtures, goldens, native files, localization inputs, and other paths outside the supported Dart source roots.

`flutter_test_config.dart` and files in directories named `fixtures`, `goldens`,
or `assets` require a full plan even when they are Dart files. Documentation
changes also require a full plan in v1. There is no ignore configuration yet.

Unreadable files, malformed Dart, invalid package metadata, and invalid or
ambiguous Git history exit 65 without producing a plan or executing tests.
This is a file dependency graph. It does not resolve symbols or infer runtime
file access. Changes to runtime inputs must remain visible to Git.
Runtime calls can also hide dependencies on changed Dart sources. In the
[real-package pilot](bench/crystalball-pilot.md#failure-comparison), a test starts
a Dart child process without importing its code. A source change selects other
tests but omits that failing process-driven test. The selector does not detect
this gap or force a full plan for it. Keep complete CI execution for suites with
these runtime dependencies.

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

See the [local-package benchmark](bench/local-packages.md) for an additional
public dependency setup, [selection research](bench/selection-research.md) for
related tools, and the [coverage experiment](bench/coverage.md) for the limits of
runtime dependency evidence. Coverage does not remove tests from selection.
The [consecutive-commit study](bench/history.md) compares whole upstream changes
on AppFlowy Editor and the LocalSend application. The
[Crystalball-inspired pilot](bench/crystalball-pilot.md) compares static and
learned ownership against independent complete failures.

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
