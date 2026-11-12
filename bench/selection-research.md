# Selection research and a public local-package fixture

Research checked on 2026-11-12. This note distinguishes inspected source,
executed checks, and recommendations. It does not replace the published
benchmark results. Investigation files are under ignored
`build/bench/.selection-research/`.

## Use package:file for the local-package benchmark

Use [dart-lang/tools at
`ddda9d89dc111f1683c713a2f6f7951a01cb75ad`](https://github.com/dart-lang/tools/tree/ddda9d89dc111f1683c713a2f6f7951a01cb75ad).
The package root is `pkgs/file`, version `7.0.2-wip`. Its
[manifest](https://github.com/dart-lang/tools/blob/ddda9d89dc111f1683c713a2f6f7951a01cb75ad/pkgs/file/pubspec.yaml)
overrides `file_testing` with `path: ../file_testing`. The sibling's
[manifest](https://github.com/dart-lang/tools/blob/ddda9d89dc111f1683c713a2f6f7951a01cb75ad/pkgs/file_testing/pubspec.yaml)
has no dependency on `file`. Keep both manifests intact.

This is a real path-dependency fixture, not a Pub workspace. The existing
selector returns `full` with reason
`Unsupported local dependency in dependency_overrides.` The new implementation
can demonstrate support for a previously unsupported public package without
rewriting its dependency setup.

The five test files separate local and memory backends. In particular,
[`local_test.dart`](https://github.com/dart-lang/tools/blob/ddda9d89dc111f1683c713a2f6f7951a01cb75ad/pkgs/file/test/local_test.dart)
imports `package:file/local.dart`, while
[`memory_operations_test.dart`](https://github.com/dart-lang/tools/blob/ddda9d89dc111f1683c713a2f6f7951a01cb75ad/pkgs/file/test/memory_operations_test.dart)
imports `package:file/memory.dart`. The shared
[`file.dart`](https://github.com/dart-lang/tools/blob/ddda9d89dc111f1683c713a2f6f7951a01cb75ad/pkgs/file/lib/file.dart)
exports interfaces and forwarding code, rather than both concrete backends.
This provides a narrower dependency boundary than AppFlowy's common editor
export. It does not establish a timing improvement.

### Pinned setup and passing baseline

The investigation used Dart 3.14.0 on macOS ARM64. From this repository:

```sh
gh repo clone dart-lang/tools build/bench/.selection-research/tools
git -C build/bench/.selection-research/tools checkout --detach ddda9d89dc111f1683c713a2f6f7951a01cb75ad
cd build/bench/.selection-research/tools/pkgs/file
dart pub get
dart test --platform vm --reporter=json
```

The complete original suite exited **0** and ended with:

```json
{"success":true,"type":"done","time":14387}
```

The `time` value is the reporter clock in milliseconds, not complete process
wall time. Raw output is `build/bench/file-baseline.jsonl`. No source or manifest
patch was needed for the passing baseline.

Resolve `pkgs/file_testing` separately with `dart pub get` before the workspace
selector inspects its package configuration. It has **no `test/` directory**.
Running `dart test` there exits 65 because there are no test targets. The
benchmark must count zero tests for that package and launch no runner there.

The resolved lockfiles remain in the investigation checkout. Their SHA-256
values are:

- `pkgs/file/pubspec.lock`: `c869a1ee0239ee1db1e68e05ca28cb7027486d58d4596b102691016722b5f143`.
- `pkgs/file_testing/pubspec.lock`: `58c05df672b3784819d0fa529e5371156874ef224a4979498adb285be26c4425`.

The resolution includes `test 1.33.0`, `test_api 0.7.15`, `test_core 0.6.21`,
`analyzer 14.7.0`, and `file_testing 3.1.0` from the checked-out path.
Capture both complete lockfiles in the benchmark's replay data before publishing
a measurement. A source SHA alone does not pin hosted dependency resolution.
Replay with `dart pub get --enforce-lockfile` against the original manifests.

### Memory source target and verified regression

Use
[`pkgs/file/lib/src/backends/memory/memory_file.dart`](https://github.com/dart-lang/tools/blob/ddda9d89dc111f1683c713a2f6f7951a01cb75ad/pkgs/file/lib/src/backends/memory/memory_file.dart).
Inside `MemoryFile.readAsBytesSync`, replace the single occurrence of:

```dart
fileSystem.opHandle(path, FileSystemOp.read);
```

with:

```dart
fileSystem.opHandle(path, FileSystemOp.write);
```

The existing contract test is
[`test/memory_operations_test.dart`, `Read operations invoke opHandle`](https://github.com/dart-lang/tools/blob/ddda9d89dc111f1683c713a2f6f7951a01cb75ad/pkgs/file/test/memory_operations_test.dart#L9).
It reads bytes and strings through both synchronous and asynchronous APIs and
expects four read callbacks. The mutation reports writes instead, so its
read-filtered callback list is empty. The expected result comes directly from
that upstream test. No new assertion is required.

Both executed regression commands exited **1**, emitted a complete `done`
event, and reported exactly this one failing identity:

```text
test/memory_operations_test.dart :: Read operations invoke opHandle
```

The manually specified candidate selection was:

```sh
dart test --platform vm --reporter=json test/memory_test.dart test/memory_operations_test.dart test/chroot_test.dart
```

The independent complete comparison was:

```sh
dart test --platform vm --reporter=json
```

Raw outputs are `build/bench/.selection-research/file-regression-selected.jsonl`
and `file-regression-full.jsonl`. These processes ran concurrently during
research, so their timings are unsuitable for a speed comparison. The manual
three-file list checks the proposed fixture, not the new selector's output.
The benchmark runner must obtain and validate its actual plan.

The manual list includes `chroot_test.dart` because it imports both backends.
It is not a safe static selection. The consumer-context implementation also
follows `test` through `test_core`'s reporter configuration to `glob 2.2.0`,
whose library imports `package:file/memory.dart`. The consumer resolves that
import to this checkout. All five test files therefore reach the memory source.
The corrected selector retains all five. See the published
[local-package experiment](local-packages.md) for its actual plans and timings.
The exact `glob` source is available in its
[2.2.0 archive](https://pub.dev/api/archives/glob-2.2.0.tar.gz).

For the non-regression source case, append a newline to this same source file.
Keep the clean, test-only, global-input, and injected-regression cases from the
existing benchmark method. Run repeated paired measurements with both command
orders, include selection in workflow time, and record setup separately. A
smaller file list is not evidence of a faster workflow.

## Implement workspace resolution through resolved package metadata

Dart's [workspace documentation](https://dart.dev/tools/pub/workspaces) specifies
one root lockfile and one shared `.dart_tool/package_config.json`. Members use
`resolution: workspace`. Pub supports nested workspaces and, from Dart 3.11,
workspace globs. A root package can also own source and tests. Selection must
not require a separate package configuration in every member.

The [package configuration specification](https://github.com/dart-lang/language/blob/main/accepted/2.8/language-versioning/package-config-file-v2.md)
allows absolute and relative `rootUri` values, URI escapes, a configurable
`packageUri`, and nested package roots. The nearest package root owns a file.
Inferring local ownership from a relative URI or an assumed `packages/name/lib`
path misses valid configurations.

Use the existing dependency's `PackageConfig.resolve` for `package:` directives
and `PackageConfig.packageOf` for ownership. Preserve the test consumer's
resolution context throughout its dependency chain, including files inside
dependencies that have their own configurations. Canonicalize filesystem paths and verify that each selected
package's manifest name maps back to its actual root. Treat absent or conflicting
metadata as an error, not permission to skip that package. These APIs already
exist in [package_config 2.2.0's public contract](https://github.com/dart-lang/tools/blob/package_config-v2.2.0/pkgs/package_config/lib/src/package_config.dart).

An API-version distinction matters here. `findPackageConfigAndFile` and
`findPackageConfigAndUri` were added in
[package_config 3.0.0](https://github.com/dart-lang/tools/blob/ddda9d89dc111f1683c713a2f6f7951a01cb75ad/pkgs/package_config/CHANGELOG.md).
Version 3 requires Dart 3.11. This project's declared minimum is Dart 3.8.
Keep 2.2-compatible APIs unless intentionally raising that minimum.
Its `findPackageConfig` searches parents, and `loadPackageConfig` can load an
explicit file. Let errors throw instead of requesting best-effort recovery.

Track the effective configuration directory even for explicit member scopes.
Its shared lockfile and workspace overrides remain safety inputs. Discover glob
members from filesystem directories before checking their resolved identities.
Apply effective overrides before validating path declarations, so superseded
paths are never mistaken for stale resolution. This follows Pub's
[workspace discovery and override precedence](https://github.com/dart-lang/pub/blob/fe190660d68a4dd3070fe33fc406ff58d754dccc/lib/src/package.dart).

The official [Pub workspace list implementation](https://github.com/dart-lang/pub/blob/fe190660d68a4dd3070fe33fc406ff58d754dccc/lib/src/command/workspace_list.dart)
provides `dart pub workspace list --json`, with package names and canonical
paths. This is useful for caller preparation or fixture validation. Keep `pub
get`, bootstrap, fetching, and generation outside the selector. Explicit package
roots plus prepared package configurations also support the public `file`
fixture, which is not a Pub workspace.

Invalidate narrow selection for workspace manifests, member manifests,
overrides, lockfiles, and package-resolution changes. Use repository-relative
source identities in one reverse dependency graph, then group selected tests by
owning package and runner working directory. Test repeated relative filenames,
spaces, nested roots, cross-package parts, every conditional branch, cycles,
missing members, and root-package tests. Unknown files must retain conservative
fallback behavior.

## Related tools provide bounded precedents

### Flutter Diff Action follows files across local packages

Inspected [Flutter Diff Action at
`aab07d0692793f2f0e94cd3b5755ba3a667dc110`](https://github.com/ProjectAJ14/flutter_diff_action/tree/aab07d0692793f2f0e94cd3b5755ba3a667dc110).
Its [graph](https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/packages/dart_diff_cli/lib/src/utils/import_graph.dart)
scans import, export, and part directives, records reverse edges, and traverses
local package dependencies. This supports the cross-package reverse traversal
design. Its regex scanner skips unreadable source and excludes package roots
whose raw URI has a scheme. Do not copy those behaviors into this selector's
AST-based, fail-closed graph.

Its [execution policy](https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/packages/dart_diff_cli/lib/src/commands/exec_command.dart)
includes dry runs, reports, and full-run triggers. It can return no tests when
no test uses a changed file. This project's unmapped-source contract requires
`full`, so compatibility with that permissive policy is not a goal. The
[upstream README](https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/README.md)
also calls out runtime reads, code generation, partial coverage gates, and
setup costs. No comparative performance run was conducted against this tool.

### Melos provides a package-level comparison

The official [Melos filters](https://melos.invertase.dev/filters) combine
`--diff` with `--include-dependents` to expand changed packages to transitive
dependents. This is a useful conservative package-level baseline. It does not
select individual test files. Its
[workspace implementation at `d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e`](https://github.com/invertase/melos/blob/d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e/packages/melos/lib/src/workspace.dart)
includes the root package only when `useRootAsPackage` is enabled. Issue #3's
root-test acceptance case must not inherit that omission.

### Lakos provides graph inspection, not selection evidence

[Lakos at `d16eb0bd272d0776d7a826367a5db84070db8843`](https://github.com/OlegAlexander/lakos/tree/d16eb0bd272d0776d7a826367a5db84070db8843)
visualizes internal library dependencies and detects cycles. Its
[builder](https://github.com/OlegAlexander/lakos/blob/d16eb0bd272d0776d7a826367a5db84070db8843/lib/src/build_model.dart)
parses import and export lines. Its documented scope excludes parts and external
libraries. Use its graph concepts for inspection, while preserving analyzer
directive parsing, part ownership, conditional branches, and explicit errors.

### Runtime tools need attribution and independent failure checks

[pytest-testmon's first-party explanation](https://www.testmon.org/blog/determining-affected-tests/)
describes executed source blocks and checksums. Its
[collector at `86d43f1b5c4e0c4aca421658a61e707f0e224c45`](https://github.com/tarpas/pytest-testmon/blob/86d43f1b5c4e0c4aca421658a61e707f0e224c45/testmon/testmon_core.py)
switches coverage context for each test and reconstructs test-to-file mappings.
It explicitly selects a coverage core that supports contexts, because another
core can attribute a shared line only to the first test. Aggregate coverage is
therefore insufficient evidence of per-test dependencies.

[Crystalball's map-generator documentation](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/docs/map_generators.md)
combines coverage with optional allocation, class, parser, and framework
strategies. Its
[prediction evaluator](https://github.com/pluff/crystalball/blob/1a8448e5e1fdc2c70b5defd0f722885cc8e5c952/lib/crystalball/predictor_evaluator.rb)
separates predicted and unpredicted actual failures. Follow that evaluation
principle: compare against an independent complete run and expose misses.
The GitLab fork referenced by issue #4 returned no readable source through the
web tool, so these citations identify the inspected GitHub revision explicitly.
These precedents do not establish a ready-made Dart coverage selector. Issue #4
requires its separate attribution and overhead experiment.

## Other investigated candidates

`http_parser` at
[`2bac218a1115a58addd140d7a7eaabf803d57631`](https://github.com/dart-lang/http/tree/2bac218a1115a58addd140d7a7eaabf803d57631/pkgs/http_parser)
has a passing complete `dart test --reporter=json` baseline with Dart 3.14.0.
Replacing `type = type.toLowerCase()` with `type = type` in
`lib/src/media_type.dart` produces exactly the same failure in selected and
complete runs: `test/media_type_test.dart :: parse lower-cases type and subtype`.
Both regression commands exited 1 and emitted complete reports. The baseline
exited 0. However, five tests import its public barrel, so the source change
selects **5/7**, not one file. It is a small regression control, not the best
fixture for demonstrating narrow module imports.

Very Good CLI at `65250ade1ea509422326a263565f7ec036210e86` selected 22/40 files
for `lib/src/mcp/lock.dart`. Its ordinary concurrent baseline timed out in a
recursive command test that launched Flutter. A later single-concurrency run
was stopped to keep this investigation bounded. Neither is passing baseline
evidence. Dart Sass was inspected but no baseline was executed. Neither is
recommended for this benchmark implementation.
