# Dart test selectors and the limits of caching

Checked on 2026-11-12. This is source research, not a comparative benchmark. Only first-party docs,
code, and tests support the external-tool claims. Tests were read, not executed. No SDKs were
downloaded. Inspected clones are ignored under `build/bench/.dart-selector-comparison/`.

## Decision

The closest tools mostly use the same idea: find changed inputs, follow reverse dependencies, and
run the resulting packages or test files. Melos selects packages; Flutter Diff Action selects files.
Neither removes the broad-export dependencies measured here. `flutter_testmap` contains a different,
resolved-symbol graph, but its current CLI does not supply changed symbol IDs to that graph's impact
calculation. Its persistent cache stores file analysis, not successful test results. The inspected
code does not establish a more precise drop-in replacement compatible with this project's safety
contract. This finding concerns these revisions; the search is not exhaustive.

Our [consecutive-commit study](history.md) has 18 comparable changes in two fixed ten-commit
windows, including 11 production-code changes. None reaches 10% median savings. AppFlowy's
production-change median saving is 2.3%, with broad exports retaining about 93% of test files.
LocalSend's comparable whole changes produce full plans, with roughly 1.89 s of selection before
suites whose per-commit medians range from 3.79 to 5.71 s. Selector-plus-test medians range from
5.68 to 7.60 s. The [isolated LocalSend edit](localsend-source.md) selects 5/13 files and
saves median 7.7–11.1% across two collections on one source file. These results describe these
inputs and warmed runs, not general Dart performance.

## Source identities and activity

Each pin was the repository's default-branch HEAD when inspected. Dates are committer dates, checked
through GitHub's API. All three repositories were unarchived. Activity is not safety evidence.

| Tool and inspected manifest version | Exact source revision | Latest HEAD commit date |
| --- | --- | --- |
| Invertase Melos 8.10.1 | [`d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e`][melos-pin] | 2026-11-06 |
| ProjectAJ14 Flutter Diff Action, `dart_diff_cli` 0.1.2+2 | [`aab07d0692793f2f0e94cd3b5755ba3a667dc110`][diff-pin] | 2026-09-30 |
| `faroukmoamed337-blip/flutter_testmap` 0.2.2 | [`33893d7aa704aaec5057390ea936cc2a37da53cf`][map-pin] | 2026-08-25 |

These are a package baseline and the two closest file or symbol selectors found in the search. The
inspected [Melos][melos-manifest], [Diff CLI][diff-manifest], and [TestMap][map-manifest] manifests
establish version and repository identity. TestMap's [Pub metadata][map-pub] identifies 0.2.2,
published on 2026-08-25. Its archive was not compared byte-for-byte with the repository.

## Melos selects whole packages through manifest dependencies

`melos exec --diff=origin/main --include-dependents -- flutter test` combines [package
filtering][melos-filters] with transitive dependent expansion. Selection uses package names from
`dependencies`, `dev_dependencies`, and `dependency_overrides`, matched against workspace packages.
It does not build Dart AST, symbol, or runtime edges. The [implementation][melos-packages] also
handles cycles while collecting transitive packages. [Workspace tests][melos-tests] exercise direct
and transitive dependent expansion and duplicate removal.

Exports, barrels, conditional imports, and parts do not narrow the result. The whole selected
package runs. Cross-package safety depends on declared workspace relationships. The manifest-name
graph does not use per-consumer `package_config` resolution or inspect hosted-library bodies for
bridges back into local code. This is inferred from the implementation, not a consumer-context test.

The [Git implementation][melos-git] checks whether `git diff --name-status <range> -- .` has any
output inside each package. A single ref becomes `<ref>...HEAD`. Uncommitted changes, including
staged, unstaged, and untracked files, are absent from that command. Native or asset changes inside
a selected package still select that package. There is
no automatic repository-wide fallback for an unowned root file. The root package joins selection
only with [`useRootAsPackage`][melos-workspace]. Invalid supplied refs raise an error in
[`applyDiff`][melos-diff]. Caller policy must cover shared inputs and the intended package
inventory.

The inspected filter path rebuilds workspace state per invocation. Dependency maps use in-memory
`late final` values, with no persistent graph cache, disk keys, or cross-run invalidation rules. The
registry publication-status cache in `applyFilters` is unrelated. Affected-package filtering does
not reuse test results. Melos is a coarse baseline for a modular monorepo; it cannot improve
AppFlowy's within-package barrel selection and may run more tests.

## Flutter Diff Action follows a similar file graph with weaker boundaries

The Action delegates selection to `dart_diff_cli`. Its [`dependentFiles`][diff-graph] builds reverse
file edges with regular expressions for `import`, `export`, and `part`, then traverses them from
changed paths. It starts from Dart files under `lib`, `bin`, `test`, `integration_test`, and
`test_driver`. Test mode returns whole test files, not symbols or individual test cases. Barrels
propagate every exported dependency regardless of which symbol the test uses.

The scanner follows every quoted URI in a matched directive, including conditional alternatives. It
follows library-to-part directives, but excludes `part of` and has no bidirectional ownership.
[Graph tests][diff-tests] exercise exports, a conditional alternative, parts, deleted imports, and
cross-local-package traversal. These examples do not establish Dart grammar correctness.

The resolver reads the nearest parent `package_config.json` once and uses that map throughout
traversal. It drops every package whose raw `rootUri` has a scheme, including valid absolute `file:`
roots for local packages. Without a usable map, it guesses this package's `lib/` from the manifest
name. Hosted libraries are boundaries, so hosted-to-local bridges are absent. It retains one
consumer map per invocation, not a graph of multiple consumer resolutions. Unreadable sources are
skipped. Unresolved directives can disappear from the graph without a full-run trigger. These are
source-observed differences from dart_affected's explicit metadata and source errors.

[`_plan`][diff-plan] runs no tests if no test reaches a changed source.
[`affectsAllTests`][diff-policy] instead forces full runs for named configuration files, Flutter
test configuration, and non-Dart inputs under `test`, `lib`, or `assets`. Parent workspace
configuration has separate triggers. Arbitrary unknown paths, such as native inputs outside those
rules, do not automatically force full execution. Callers can add `--run-all-on` globs. The
[execution tests][diff-exec-tests] explicitly expect no run for an unmapped source. A smaller result
here can therefore reflect a weaker fallback policy.

The graph has no persistent cache: every call scans sources and builds edges. The [Action
setup][diff-action] reuses a compiled executable in `$RUNNER_TEMP` within a job, checking executable
existence and a source-directory marker against `$GITHUB_ACTION_PATH`. That is executable reuse, not
a dependency or test-result cache. The Action also disables Melos diff filtering for root-level
changes before asking the CLI to decide per package. Its [README][diff-readme] warns about runtime
dependencies, code generation, and setup cost. Its compilation cost of a few seconds is an upstream
claim, not a measurement here.

## TestMap has a symbol mechanism, but the CLI does not use it to narrow tests

The default [file parser][map-parser] uses analyzer's directive AST for imports and exports, but
reads only `directive.uri`, without conditional configurations or parts.
[`ImportAnalyzer`][map-imports] maps this package's `package:` URIs to `lib/` by name and ignores
other packages. It does not use `package_config`. [`ProjectAnalyzer`][map-project] scans `lib/`,
skips `.g.dart` and `.freezed.dart`, and combines those files with [`*_test.dart`
discovery][map-tests-discovery]. Other Dart helpers under `test/` are not recursively analyzed into
this graph. Barrel exports still spread file-level impact. Fewer edges from omitted parts, branches,
generated bodies, helpers, or local packages are not improved precision.

There is a real alternative mechanism in [`SymbolAnalyzer`][map-symbols] and
[`SymbolAstVisitor`][map-visitor]: analyzer-resolved units supply element-based call, constructor,
property, and inheritance relationships. Its impact API can select test files from changed symbol
IDs. It does not select individual test cases. Symbol edges could avoid a barrel's unrelated exports
in principle. All-branch completeness, part ownership, dynamic dispatch completeness, and multiple
consumer contexts are unverified for this implementation. It analyzes one root context's local files
and skips generated source bodies.

However, both calls in [`CliRunner`][map-cli] omit `changedSymbolIds`.
[`analyzeSymbolImpact`][map-impact] defaults that argument to an empty list and returns file-level
impact with `isFallback: true`. The CLI's `run` path executes all discovered tests whenever that
flag is true. Thus `affected --symbol-level` reports file fallback, and `run --symbol-level` runs
the discovered suite rather than demonstrating symbol pruning. This conclusion is traced through
source, not an executed CLI check. The API fallback also fails to forward the supplied Git,
conservative-mode, and `forceAll` flags into its file analyzer.

The [symbol tests][map-symbol-tests] manually construct graph nodes, edges, and changed IDs. The
conditional-import and barrel cases in the [adversarial tests][map-adversarial] also inject
dependencies. They do not test extraction from directives or barrel source. The [integration
test][map-integration] establishes small file-transitivity behavior, leaving the symbol CLI and safe
pruning in these consumers unverified by that test.

Default file mode's [Git detector][map-git] reads `git status --short`, not a committed base range.
It requires a `.git` directory at the project root, so worktree `.git` files and nested package
roots are not recognized there. It requests full fallback for named configuration or native
directories. [`ImpactAnalyzer`][map-file-impact] also handles reported analysis errors and optional
non-Dart conservative mode. Unknown unmapped Dart inputs can yield zero tests. These policies differ
from this project's fail-without-plan errors and mandatory full plan for unsupported or unmapped
inputs.

Its [`AnalysisCache`][map-cache] stores serialized file imports, exports, flags, and content hashes
in `.dart_tool/flutter_testmap/cache.json`. A hit requires the relative path and SHA-256 of current
content. It still reads and hashes source, rebuilds file edges, and reruns symbol analysis. There is
no stored test outcome. Changed contents miss; corrupt JSON clears the cache. The written version is
not checked on load, and package identity, analyzer version, language version, and resolution
context are absent from the key. Deleted entries remain on disk but are not enumerated into the
current graph. Parse warnings are not stored, so a cached source bypasses warning collection on a
subsequent run. The [cache test][map-cache-tests] covers hash-based persistence, not those
invalidation or diagnostic cases. This cache is a precedent to improve upon.

## What to adopt and what a cache cannot fix

Retain complete CI. Our [contract](../README.md#selection-boundaries) follows all conditional
branches, parts, and prepared consumer resolutions; unsupported inputs require full execution. The
[runtime pilot's](crystalball-pilot.md) child-process miss remains outside the static graph. None of
these tools supplies evidence that safely closes that gap.

Useful ideas are package-level baselines, dependency-path explanations, and explicit caller-owned
full-run rules for runtime inputs. Explanations can reveal the barrel or hosted bridge responsible
for a wide plan without dropping edges. A future file-analysis cache can reduce repeated parsing
without changing selection. Cache parsed directive data and diagnostics, or key resolved edges by
the full consumer resolution. Include content, parser version, owner language and feature settings,
and cache schema; refresh inventory for additions and deletions. Invalid state must rebuild or fail
safely. These are design proposals, not measured speedups or a request to implement caching in this
change.

A dependency cache saves graph construction. A test-result cache skips execution only by treating an
earlier outcome as reusable; none of the three inspected selectors implements that here. Pub
downloads and compiled-executable reuse are different caches again. Correct caching preserves the
same 93% barrel selection and full-run decisions. It cannot identify hidden runtime dependencies or
make native inputs safe to ignore. Even zero selection cost leaves a full plan with the complete
suite's execution cost.

The parser-warning and owner-language fixes shipped in [PR #17](https://github.com/salasebas/dart_affected/pull/17)
separately from this benchmark publication. The history's negative results, isolated-edit benefit,
and runtime miss remain visible. New caching, symbol selection, and fallback changes are outside
those fixes. Cross-tool speed rankings remain unverified here.

[melos-pin]: https://github.com/invertase/melos/commit/d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e
[diff-pin]: https://github.com/ProjectAJ14/flutter_diff_action/commit/aab07d0692793f2f0e94cd3b5755ba3a667dc110
[map-pin]: https://github.com/faroukmoamed337-blip/flutter_testmap/commit/33893d7aa704aaec5057390ea936cc2a37da53cf
[map-pub]: https://pub.dev/api/packages/flutter_testmap
[melos-manifest]: https://github.com/invertase/melos/blob/d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e/packages/melos/pubspec.yaml
[diff-manifest]: https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/packages/dart_diff_cli/pubspec.yaml
[map-manifest]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/pubspec.yaml
[melos-filters]: https://github.com/invertase/melos/blob/d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e/docs/filters.mdx
[melos-packages]: https://github.com/invertase/melos/blob/d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e/packages/melos/lib/src/package.dart
[melos-tests]: https://github.com/invertase/melos/blob/d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e/packages/melos/test/workspace_test.dart#L382-L547
[melos-git]: https://github.com/invertase/melos/blob/d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e/packages/melos/lib/src/common/git.dart
[melos-workspace]: https://github.com/invertase/melos/blob/d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e/packages/melos/lib/src/workspace.dart#L43-L83
[melos-diff]: https://github.com/invertase/melos/blob/d4e59fea4caf8035ecf7e84c0eaf61b727ca2b0e/packages/melos/lib/src/package.dart#L1005-L1040
[diff-graph]: https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/packages/dart_diff_cli/lib/src/utils/import_graph.dart
[diff-tests]: https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/packages/dart_diff_cli/test/src/utils/utils_test.dart#L451-L543
[diff-plan]: https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/packages/dart_diff_cli/lib/src/commands/exec_command.dart#L244-L301
[diff-policy]: https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/packages/dart_diff_cli/lib/src/utils/common_utils.dart#L61-L88
[diff-exec-tests]: https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/packages/dart_diff_cli/test/src/commands/exec_command_test.dart#L149-L163
[diff-action]: https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/action.yaml#L85-L208
[diff-readme]: https://github.com/ProjectAJ14/flutter_diff_action/blob/aab07d0692793f2f0e94cd3b5755ba3a667dc110/README.md#L46-L53
[map-parser]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/analyzer/dart_file_analyzer.dart#L25-L92
[map-imports]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/analyzer/import_analyzer.dart
[map-project]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/analyzer/project_analyzer.dart#L41-L108
[map-tests-discovery]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/analyzer/test_analyzer.dart
[map-symbols]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/analyzer/symbol_analyzer.dart#L30-L99
[map-visitor]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/analyzer/symbol_ast_visitor.dart
[map-cli]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/cli/cli_runner.dart#L107-L224
[map-impact]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/impact/symbol_impact_analyzer.dart#L24-L62
[map-symbol-tests]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/test/symbol/symbol_level_test.dart#L15-L89
[map-adversarial]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/test/adversarial/adversarial_validation_test.dart#L370-L400
[map-integration]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/test/integration/sample_project_integration_test.dart
[map-git]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/git/git_change_detector.dart#L44-L128
[map-file-impact]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/impact/impact_analyzer.dart
[map-cache]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/lib/src/cache/analysis_cache.dart
[map-cache-tests]: https://github.com/faroukmoamed337-blip/flutter_testmap/blob/33893d7aa704aaec5057390ea936cc2a37da53cf/test/cache/analysis_cache_test.dart
