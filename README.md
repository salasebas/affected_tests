# affected_tests

[![CI](https://github.com/salasebas/affected_tests/actions/workflows/ci.yml/badge.svg)](https://github.com/salasebas/affected_tests/actions/workflows/ci.yml)
[![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)

Run the Dart and Flutter tests your Git change can reach.

```sh
affected_tests select --base origin/main
affected_tests run --base origin/main -- flutter test --no-pub
```

The CLI builds a dependency graph from your current `lib/` and test sources.
It follows imports, exports, parts, and every conditional branch, then selects
the tests that reach a changed file. It does not need an earlier test run.

Prepared local packages can opt into `--workspace`. Unknown inputs stop
execution or require a full run.

## Install

Requires Git and Dart 3.8 or later. Flutter packages also need Flutter.
Activate with a Dart SDK at least as new as the target package's language version.

```sh
dart pub global activate affected_tests
```

Add the [pub cache's executable directory](https://dart.dev/tools/pub/cmd/pub-global#running-a-script-from-your-path)
to your `PATH`. Run `dart pub get` or `flutter pub get` in the target package
before selection. The CLI reads its package configuration without changing it.

To use a local checkout of this repository:

```sh
dart pub get
dart pub global activate --source path .
```

## Select tests

```sh
affected_tests select --base origin/main --root path/to/package
```

`select` prints one JSON object on stdout:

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

`base` is the unique merge base of your ref and `HEAD`. Changes include commits
since that base, staged edits, unstaged edits, and untracked non-ignored files.
Deleted paths and both sides of a rename are retained. `changed_files` uses
Git repository-relative paths. `tests` uses package-relative paths with `/`
separators. Lists are sorted. The checkout is never modified.

A `selected` plan has an empty `tests` list when no files changed, every
changed file is [ignored](#ignore-paths-that-cannot-affect-the-tests), or only
tests in [another directory](#select-tests-in-another-directory) depend on the
changes. Its `reason` says which. A `full` plan lists every `*_test.dart` file
under the test directory and gives the first reason that prevents safe selection. A matching
[`--full-on`](#runtime-dependencies) pattern takes precedence over other reasons.

Fetch the base ref yourself. Missing or shallow history exits with an error;
the CLI does not fetch or guess a base. There is no `--head` option.

### Select tests in another directory

The CLI selects tests under `test/`. If your tests are in another directory, name
it with `--test-dir`:

```sh
affected_tests run --base origin/main --test-dir tests -- dart test
affected_tests run --base origin/main --test-dir integration_test -- flutter test -d <device>
```

Each plan covers one directory. `flutter test` rejects unit and integration tests
in the same invocation, so run the command once for each directory.

The value is the name of one directory at the package root. A path, `lib`, an
empty name, or a name with `?`, `#`, `%` or `:` exits 64. For any name other than
`test`, a file, a symbolic link, or a name that differs in case exits 65 without a
plan. So does a missing directory. With `--workspace`, only one package in the scope
needs the directory. `--timings` requires `test`.

The graph also reads `test/` and `integration_test/` when they are not selected,
because tests can share helpers across directories. Malformed Dart in any of them
exits 65. A change that only tests in
those directories reach selects nothing. A change that no test reaches requires a
full plan. The CLI does not know about any other test directory, so a change there
also requires a full plan.

If a selected directory is a symbolic link or contains another package in the
scope, the graph does not read the directories that are not selected. A change in
them then requires a full plan.

A [full run](#run-the-plan) appends the directory to your command, because the
test runner uses `test/` when it receives no paths. Do not put the directory in
the command yourself.

Selection may save little for integration tests that start the whole app, because
they reach most of `lib/`. In five public projects, 96 of 170 changes would run
every integration test file and 68 would run all but one. See the
[measurements](bench/findings.md#selection-under-integration_test). Tests that
import one feature benefit most.

### Explain a selection

Add `--explain` to see how each selected test reaches a change:

```sh
affected_tests select --base origin/main --explain
```

```json
{
  "mode": "selected",
  "reason": "Tests transitively depend on the changed Dart sources.",
  "base": "<merge-base commit SHA>",
  "head": "<HEAD commit SHA>",
  "changed_files": ["lib/cart_item.dart"],
  "ignored_files": [],
  "tests": ["test/cart_test.dart", "test/login_test.dart"],
  "explanations": {
    "test/cart_test.dart": ["test/cart_test.dart", "lib/cart.dart", "lib/cart_item.dart"],
    "test/login_test.dart": ["test/login_test.dart", "lib/app.dart", "lib/cart.dart", "lib/cart_item.dart"]
  },
  "total_tests": 12
}
```

Read a chain from left to right as "imports". Here `lib/app.dart` connects the
login test to the cart. A step can also be an export, a `part`, or the
`flutter_test_config.dart` that a test loads implicitly.

Each chain is a shortest path from the test to any changed file. An edited test
has a chain with only itself. Between chains of equal length, the first by path
wins, comparing entry by entry from the test. Other chains can exist, so
removing one import does not always deselect the test.

Keys match the entries of `tests`. Chains use repository-relative paths, so the
last entry is always in `changed_files`. The two forms differ when `--root` is a
subdirectory of the repository.

The flag never changes which tests are selected. An empty selected plan has
empty `explanations`. A full plan has none, because its `reason` names what
required it. `run` rejects `--explain`; use `select` to inspect a plan.

### Ignore paths that cannot affect the tests

A changed path outside `lib/` and the test directories requires a full plan. Use `--ignore`
to exclude paths that you know cannot affect the tests:

```sh
affected_tests run --base origin/main --root apps/pos \
  --ignore '**.md' --ignore 'apps/api/**' -- flutter test --no-pub
```

**Risk:** the CLI cannot check your claim. If a test reads an ignored file, such
as a contract in another app, a change to that file no longer runs the test.
Do not ignore translations, native files, assets, build configuration, or files
that `dart_test.yaml` includes.

Nothing is ignored by default. Patterns follow the same rules as
[`--full-on`](#runtime-dependencies): they match the whole repository-relative
path, even with `--root`. `**` crosses directories, so `**.md` matches Markdown
files at any depth, and `*.md` matches only those at the repository root. If a
changed path also matches `--full-on`, the plan is full.

Ignored paths stay in `changed_files` and are also listed in `ignored_files`.
An ignored deletion does not require a full plan. A rename does unless both of
its paths are ignored. Other reasons for a full plan still apply, including file
type changes and unmerged paths.

A changed symbolic link is never ignored, so it still requires a full plan.
A pattern exits 65 without a plan if it matches one of these files, even when
that file did not change:

- A Dart source, `pubspec.yaml`, `pubspec.lock`, `pubspec_overrides.yaml`, or
  `dart_test.yaml` anywhere under the package root. This includes
  `flutter_test_config.dart`. It also covers hosted and Git dependencies in a Pub
  cache inside the repository. With `--workspace`, it covers every package in the
  scope and any other package in the repository that they import.
- The manifest, lockfile, overrides, or `dart_test.yaml` at the root of a Pub
  workspace that resolves a package in the scope.
- Any other file that the CLI read to build the plan, such as the manifest of
  another workspace member or a tracked package configuration.
- A missing file that a relative import under `lib/` would load from disk, when
  the same import finds another file through its `package:` URI.
- The target of a symbolic link that stands for one of these files. If `lib`,
  `test`, or a directory link that Git tracks in a package leads elsewhere in the
  repository, the Dart sources and metadata there are protected too. Any other
  link that Git ignores counts only if the CLI reads a file through it.

## Run the plan

```sh
affected_tests run --base origin/main -- dart test
affected_tests run --base origin/main --root app -- flutter test --no-pub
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
affected_tests run --base origin/main --allow-full -- flutter test --no-pub
```

For a full plan, the command runs exactly as supplied, with no appended paths.
Use a command that runs your complete suite. With `--test-dir`, any directory
other than `test` is appended.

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
affected_tests select --base origin/main --workspace
affected_tests run --base origin/main --workspace -- dart test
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
affected_tests select --base origin/main --workspace --root packages/app \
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
With `--explain`, each package has its own `explanations` beside `tests`. Chains
can cross packages. A file outside the repository, such as a hosted dependency,
has a path that starts with `../`, or an absolute path if it is on another
Windows drive.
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
command must handle those packages. With `--test-dir`, any directory other than
`test` is appended, and packages without that directory launch nothing. At least one
scoped package must have the directory. Timed execution is currently single-package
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
affected_tests run --base origin/main --timings .dart_tool/affected-timings.json \
  --shards 1 --concurrency 4 -- flutter test --no-pub
affected_tests run --base origin/main --timings .dart_tool/affected-dart-timings.json \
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

See the [findings](bench/findings.md) for sources, overhead, and measured limits.
Extra shards remain opt in until a real suite shows a repeatable end-to-end gain.

## Selection boundaries

Relative and this package's `package:` URIs are resolved with `package_config`.
A relative URI under `lib/` is resolved from the file's `package:` URI, where
extra `../` segments stop at `lib/`, and from its path on disk. A file inside
nested packages has one `package:` URI for each. Every file found is a
dependency. The directive is unresolved when no file is found, when the URI
contains an empty path segment (`//`), or when its path is not the file's real
path, as with a symbolic link or different letter case.
SDK libraries are graph boundaries. In single-package mode, external hosted
dependencies are also boundaries. So are hosted and Git dependencies in a Pub
cache inside the repository, if `pubspec.lock` lists them as `hosted` or `git`.
A change that Git reports in that cache still requires a full plan.
The CLI does not parse dependencies in this mode, so it requires a full plan when
one of them [depends on the target package](#dependencies-on-the-target-package).
Generated Dart files are parsed like other sources. Test helpers and cycles are
included.
Parsing uses the owning package's prepared language version. Documentation
warnings do not invalidate otherwise valid Dart source.
Tests also depend on their nearest `flutter_test_config.dart`, including a
configuration at the package root. Its imported helpers retain those tests.

These inputs require a full plan:

- Paths matching a [`--full-on`](#runtime-dependencies) pattern.
- Deletions, renames, file type changes, and unmerged paths.
- Dart sources with no mapped dependent test, unresolved directives, and symlinks.
- Local path dependencies and Dart workspaces in single-package mode. Use `--workspace` to follow prepared packages in the same repository.
- In single-package mode, a resolved package inside the repository that `pubspec.lock` does not list as `hosted` or `git`, any package that contains the target package or is under its `lib/` or a test directory, or a hosted or Git package with a symbolic link in its `lib/`.
- In single-package mode, a resolved package whose `pubspec.yaml` lists the target package under `dependencies`.
- Manifests, lockfiles, overrides, SDK selection, test configuration, and code-generation configuration.
- Assets, fixtures, goldens, native files, localization inputs, and other paths outside the supported Dart source roots.

`flutter_test_config.dart` and files in directories named `fixtures`, `goldens`,
or `assets` require a full plan even when they are Dart files. Documentation
changes also require a full plan unless you
[ignore them](#ignore-paths-that-cannot-affect-the-tests).

Unreadable files, malformed Dart, invalid package metadata, and invalid or
ambiguous Git history exit 65 without producing a plan or executing tests.

### Test types

Selection depends on where a test file is, not on what kind of test it is. Unit,
widget, golden, and integration tests are all selectable as `*_test.dart` files
under the [selected test directory](#select-tests-in-another-directory).

### Dependencies on the target package

A dependency can import the package you are testing. For example, `package:test`
uses `package:path`, so in a checkout of `path` a test can reach `lib/path.dart`
through `package:test` alone. This affects packages that their own dependencies
use, directly or through other packages. Applications are rarely affected.
The CLI relies on what each dependency declares in its `pubspec.yaml`. If a
dependency imports the target without declaring it, this mode can miss tests.

Single-package mode returns a `full` plan for every change to such a package:

```json
{
  "mode": "full",
  "reason": "Dependency test_core depends on path. Use --workspace to follow its imports."
}
```

[`--workspace`](#select-across-local-packages) follows the imports of
dependencies and can still select tests. In a repository with other packages,
add `--package .` to limit the scope to this one and its local dependencies.

### Runtime dependencies

This is a file dependency graph. It does not resolve symbols or infer runtime
file access. Changes to runtime inputs must remain visible to Git.
Runtime dependencies on changed Dart source can also be hidden. The
[public consumer experiment](https://github.com/salasebas/affected_tests/blob/36f4416bb2a9ef2d193228498aaf72a850cab90d/bench/crystalball-pilot.md#failure-comparison)
found a failing test that starts a Dart child process without importing its
code. The selector does not detect that gap. Name the inputs that such tests
reach at runtime with `--full-on`, a repeatable option of `select` and `run`:

```sh
affected_tests run --base origin/main --allow-full \
  --full-on 'lib/src/http_date.dart' --full-on 'example/**' -- dart test
```

When a changed path matches, the plan is `full` and the reason names both:

```json
{
  "mode": "full",
  "reason": "lib/src/http_date.dart matches --full-on 'lib/src/http_date.dart'."
}
```

Patterns use [`glob` syntax](https://pub.dev/packages/glob#syntax) and match the
whole repository-relative path, as listed in `changed_files`, even with `--root`
or `--workspace`. They are case-sensitive and use `/` on every platform. Quote
patterns so your shell does not expand them.
Both paths of a rename and deleted paths can match.

The option never removes tests, and `run` still requires `--allow-full` for the
full plan. A pattern that matches no changed path has no effect. An invalid
pattern exits 64. So does a pattern with a leading or trailing `/`, or an empty,
`.` or `..` path segment, in any `{a,b}` alternative: Git paths never contain them.

Keep complete CI execution for suites whose runtime dependencies you cannot list.

## Benchmarks

```sh
dart run bench/run.dart
```

The [benchmark](bench/README.md) takes about 30 seconds. It plans ten real
AppFlowy Editor changes and checks that selected and complete runs of a small
suite catch the same injected bug. Add `--suites` to run AppFlowy Editor's
196 test files too.

Four of those changes need the complete suite and the other six select about 92%
of the test files, while editing one test selects only that file. Fewer files do not guarantee a faster run, so check the
plans of your own changes first. The [findings](bench/findings.md) summarize
longer studies of speed, coverage and other tools.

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
See the [findings](bench/findings.md#sources-for-the-v1-design) for the parser APIs
and Dart prior art evaluated for v1.

## License

[BSD 3-Clause](LICENSE)
