# What mature affected-test tools add to a static graph

Research checked on 2026-11-12. This is source inspection, with no new test execution, timing, or execution comparison. The existing Dart measurements below come from the linked repository reports. Recommendations are inferences, not measured improvements.

## Static selection is a normal foundation

`dart_affected` is not fundamentally unusual for starting with static file dependencies. Jest's related-test selection also traverses file dependencies. Vitest's default selection traverses a transformed module graph. Nx ordinarily selects projects, or tasks with declared inputs, rather than individual assertions. None of these default mechanisms proves that arbitrary runtime I/O is represented. Their differences include runner integration, explicit input contracts, persistent discovery and transformation, and, in Nx, reusable task results. [J1], [J2], [V1], [N1], [N2]

Caching is therefore not the only missing capability. A cache of the same correct graph reduces the cost of constructing it, but preserves its selected set. A learned dependency record changes the evidence used for selection. A task-result cache skips execution under an input-equivalence contract. These are three different changes, with different correctness obligations.

## Revisions and evidence scope

The first-party source archives inspected were the current default-branch revisions returned by GitHub. Every external reference below is pinned, including documentation and upstream tests. Tests were read, not run.

| Tool | Inspected revision | Release distinction |
| --- | --- | --- |
| Jest | [`aa88f7cf0bfc7a3a2efbfcab97914886b22d4454`](https://github.com/jestjs/jest/tree/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454) | `main`; package identifies as 30.5.2. Latest release queried was `v30.5.2`, at `202dd8a14777c270607c2416bd5034c3c0abc984`. |
| Vitest | [`47c87ebb5025010141cf8aa5dc69c5b57c10d2fa`](https://github.com/vitest-dev/vitest/tree/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa) | `main`; package identifies as 5.1.0. Latest release queried was `v5.1.0`, at `7a3844954d8753fc0d5bed76a96ffd3a21716c22`. |
| Nx | [`474eb0508caa75d7d1d96aa31fb2325ccc862497`](https://github.com/nrwl/nx/tree/474eb0508caa75d7d1d96aa31fb2325ccc862497) | `master` development snapshot. Latest release queried was `23.3.2`, at `e2566bbc346466f7fefce7ac942b232c4fe19f69`. |

Nx needs particular care: the development snapshot defaults to task-based affected selection. Released 23.3.2 enables that path only with `NX_LEGACY_AFFECTED=false`. Its current documentation also describes Nx 24 Ultracache behavior. Those are not claims about the default behavior of installed 23.3.2. [N1], [N3], [N14]

## Jest uses a persisted file index, not cached passing outcomes

`--findRelatedTests` supplies explicit source paths. `--onlyChanged` supplies SCM changes to the same inverse-dependency search. `--changedSince` enables that changed-file path with a Git reference. Git discovery combines a three-dot committed diff with staged, modified, and untracked non-ignored paths. Its inspected adapter splits newline output, unlike Dart's NUL-delimited contract. [J1], [J4], [J5]

The graph unit is a file in each project's Haste filesystem. The default extractor scans untransformed source with regular expressions for imports, re-exports, literal `require` and `import()` calls, and selected Jest module APIs. It excludes explicit type-only import/export forms. This is not symbol or executed-line analysis. Re-export barrels connect whole files, so importing one barrel member can retain tests through other members' files. Literal dynamic-import syntax is discoverable; a computed `require(variable)` or general runtime file read is not modeled by this extractor. Its extraction tests exercise supported syntaxes. [J2], [J6]

`DependencyResolver.resolve` resolves those strings using the project's resolver, ignores core modules, and includes manual mock dependencies. Unresolvable imports can be omitted. The inverse search repeatedly propagates from changed dependencies to dependents, with a visited set. It maps snapshot files back to their owning test. Only changed paths still present in HasteFS seed this search. There is no general unknown-input or deletion-to-full rule in this path. The resolver's tests cover inverse dependencies and snapshot ownership. [J7], [J8]

Project `roots`, extensions, ignore rules, resolver configuration, and test discovery bound the graph. Multi-project execution has separate contexts; it is not a single language-wide graph of every package installed on disk. HasteMap normally excludes `node_modules`; when retaining those files, its processor skips dependency extraction for them. Package manifests participate in module identity, but that does not create an edge from every test to every lockfile or config. The inspected related-test resolver has no implicit edge for arbitrary setup/configuration inputs. Broad reruns for those changes remain a caller or custom-integration responsibility. [J7], [J9], [J10], [J17]

HasteMap persists file metadata and extracted dependency strings, crawls for changed and removed files, and extracts changed metadata again. Its cache identity includes roots, extensions, platforms, ignore and mock patterns, implementation version, and custom-extractor keys. The Node crawler uses file modification time to reuse metadata. This amortizes discovery/extraction, but the related-test search still resolves indexed dependencies and constructs an inverse module map. A persisted file index is not necessarily a persisted fully resolved graph. [J9], [J11]

Transforms have a separate cache. `ScriptTransformer` keys its default path with source text, filename, serialized project config, instrumentation, caller support, and cache version. Custom transformers supply their own keys. `babel-jest` also keys Babel configuration, `NODE_ENV`, `BABEL_ENV`, and Node version. There is no universal inclusion of every environment variable or lockfile in every cache layer. A custom `dependencyExtractor` can extend extraction and must provide an appropriate `getCacheKey` when its logic changes. [J12], [J13], [J14]

The sequencer's persisted success/failure and duration data orders failures and slow tests earlier. Normal `sort` returns all supplied tests. `allFailedTests` is a separate explicit filtering operation. This cache does not omit selected green tests because their prior result passed. Neither metadata nor transform reuse establishes the outcome of a current test run. Jest documents the static-graph restriction for `--onlyChanged`; its related selection does not independently execute the full suite to validate omitted failures. [J15], [J16]

## Vitest integrates the Vite graph and offers a different learned mode

`vitest related` accepts source paths. `--changed` derives them from Git, with an optional reference. The inspected Git provider uses NUL-delimited records for committed three-dot changes, staged changes, modified files, and untracked non-ignored files. `VitestSpecifications.filterTestsBySource` applies the same source filtering after discovering test specifications. A specification includes its project, file, and pool. [V2], [V3], [V4]

By default, `AffectedModulesResolver` transforms modules through each project's Vite environment, follows imports and literal dynamic imports, and traverses reverse importer edges. Re-exports remain module edges rather than symbol-use proofs. Computed imports are limited by what Vite/plugins can resolve; the CLI documentation explicitly excludes general `import(filepath)` support. The source excludes `node_modules` and nonexistent local files from ordinary traversal. Local linked sources can cross package directories through Vite resolution. Resolution and graph edges remain per project/environment. [V1], [V2]

This integration supplies edges beyond ordinary source imports: setup files, global setup, custom runners and environments, snapshot serializers, snapshots, mock behavior, config imports, `.env` paths, and plugin `addWatchFile` dependencies. A transform failure marks the module affected so its tests can report the error. Static mock handling can avoid traversing a replaced implementation. Upstream `related-deps.test.ts` covers setup/config ownership, dynamic imports, watched plugin files, snapshots, and reuse of cached transforms. These mechanisms reflect knowledge of the runner and plugin lifecycle, not a universally more precise language graph. [V1], [V5]

`forceRerunTriggers` defaults to package manifests and Vite/Vitest config globs. The documentation explicitly recommends it for child-process CLI tests that the Vite module graph cannot connect. Triggers return the whole discovered candidate set before graph filtering. Config imports and env files can broaden selection per project. An arbitrary fixture, unknown path, or lockfile is not automatically a global trigger under those default globs. Transform-cache invalidation on a lockfile change is a separate concern and does not itself select every test. [V3], [V6], [V7]

The ordinary results cache stores failure state, duration, and last-run data for scheduling and explicit failure filtering. The Vite server retains transformed modules in memory. Vitest's filesystem module cache, enabled by default in the inspected snapshot, persists transformed code between processes. Its key includes source content and ID, relevant Vite configuration and config-file contents, plugin names, environment, mode, `NODE_ENV`, coverage information, optimizer identity, and a cache-format version. Workspace lockfile metadata can clear the persisted transforms. Plugins with inputs outside that model need a cache-key generator or an opt-out. `import.meta.glob` currently opts out. These caches save preparation work, without replaying a test's assertions as a prior pass. [V7], [V8], [V9], [V17]

There is also an opt-in experimental `recordDependencies` mode, default `false`, documented for 5.1.0. `createModulesResolver` replaces static traversal with `RecordedModulesResolver`. A versioned `dependencies.json` stores modules actually loaded by each test file, plus config/global-setup records. It includes executed dynamic imports, runner setup, mocks, snapshots, and plugin-watched files. A missing record runs the test. A partial run only unions into an existing record and cannot create a fresh one. The corresponding upstream tests cover this distinction. [V10], [V11], [V12], [V15], [V16]

That learned map avoids transforming every test's graph during selection. It can also narrow sets by excluding unexecuted dynamic branches, so it is not merely a cache of the static graph. Its documented stale-import example matters: if an added import leaves the Git diff before records refresh, a later edit to the newly imported file can miss a test. Ordinary `fs` reads and imports inside externalized dependencies are unrecorded. Neither a version field nor the partial-run checks establish complete process-tree or environment coverage. [V10], [V11]

`--since-last-run` combines these records with an mtime provider. It can skip previously passing files whose recorded dependencies have not changed, and retains failed files until they pass. This is dependency-based incremental selection, not Nx-style content-addressed outcome replay. Its timestamp baseline can miss old mtimes restored by checkout/archive operations and inputs never recorded. The official recipe calls for an unfiltered full run before finishing. With ordinary Git `--changed`, an unchanged reference continues selecting the same affected passing tests after they pass. No results-cache hit alone suppresses them. [V3], [V13], [V14]

## Nx makes project and task contracts explicit

Nx's project graph has workspace projects and external packages as nodes. For JavaScript/TypeScript, `buildExplicitTypeScriptDependencies` consumes native `findImports` results and converts resolved import strings into static or dynamic project edges with a source-file attribution. The SWC-token-based locator handles imports, re-exports, literal dynamic imports, and literal require forms. It does not evaluate arbitrary path expressions. `TargetProjectLocator` maps relative paths, TypeScript aliases, workspace entry points, and external package resolutions to project nodes. Package manifests add declared dependency edges. Other language ecosystems need their own plugins or explicit dependencies. [N4], [N5], [N6], [N7]

This graph collapses files to projects. A barrel does not enable symbol-level pruning, and a selected test target commonly runs its project's suite. Package/project boundaries and target inputs provide the useful separation. In the project-based path, changed files map to owning projects and reverse dependencies. Named global inputs and `nx.json` can mark broader scopes. Unowned arbitrary files are not subject to Dart's blanket unknown-to-full rule. Ignore rules and declared implicit dependencies therefore form part of the user's contract. [N8], [N9]

The newer task-based path instead matches changed paths and dependency updates against the same planned inputs used for hashing. It propagates through consumed outputs and adds prerequisites needed for execution. A `dependsOn` ordering edge alone does not mean a consumer reads all producer inputs. Configuration deletions can select all tasks. Current source tests exercise this path in `affected-tasks.spec.ts`. In 23.3.2 it is opt-in; in the inspected development source it is the default. [N1], [N2], [N3], [N10]

Change discovery supports explicit files and base/head revisions, plus working-tree modes. A base without an explicit head includes committed, uncommitted, and untracked changes. It uses NUL-delimited Git output and disables rename collapsing for working-tree changes. Nx recommends a last-successful-CI baseline so intervening unvalidated commits remain in scope. Lockfile policy is configurable: the project-based default marks all projects affected, while `auto` maps changed packages to consumers and falls back broadly when parsing or mapping fails. Task-based handling can mark the external ecosystem changed and match relevant task plans. [N11], [N12], [N13]

Graph persistence is independent of task-result caching. Nx stores a project graph, file map, and source maps under workspace data. It reuses dependency data for files with unchanged hashes. `shouldRecomputeWholeGraph` rejects reuse after schema/Nx version changes, removed projects, changed path mappings, plugin configuration/versions, or external-node changes. A daemon can maintain this state incrementally from filesystem events. This reduces repeated discovery and edge extraction without inherently narrowing the selected projects or tasks. [N15], [N16]

Task caching does skip execution. A cacheable task hash covers its configured inputs, relevant project configuration, command arguments, source/dependency files, and external dependencies. Inputs can explicitly include environment values, runtime commands such as an SDK version, and workspace files. A matching local or remote entry restores declared output files and terminal output instead of launching the task. The orchestrator normally caches/replays successful results; an explicit `NX_CACHE_FAILURES` setting changes that policy. Thus a green test target can be wholly omitted from execution on a valid hit. [N17], [N18], [N19], [N21], [N22]

That claim relies on deterministic, side-effect-free tasks with complete inputs. An unlisted environment value, network state, fixture, child-process input, or tool version can invalidate the assumption without changing the key. Nx's documentation explicitly excludes ordinary backend-dependent e2e execution from its cacheability example. A narrow input declaration is a responsibility, not proof that omitted inputs cannot matter. An affected run and a cache replay do not independently validate omitted failures against a fresh complete execution. [N17], [N19]

The current development integration also accepts Nx Cloud Ultracache recordings of observed task reads in place of declared filesets. The source consumes those recordings in hashing and affected planning, with eligibility rules and opt-outs. The pinned docs say tracing happens on Cloud Workers and requires Nx 24. This is distinct platform integration for runtime file I/O, not a property of the ordinary static JS project extractor. The cloud recorder itself was not source-inspected, and its child-process, platform, and unobserved-branch completeness were not established here. Do not infer a ready Dart tracing implementation from these integration points. [N1], [N14], [N20]

## What this means for Dart

Our graph already uses analyzer directive ASTs, follows imports, exports, parts, and all conditional branches, and resolves package URIs with `package_config`. Workspace mode resolves dependency chains using each consumer's prepared resolution, sharing identical resolutions in memory. Tests implicitly depend on nearest Flutter test configuration. This is a reasonable conservative static design. It is more deliberate than Jest's regex extraction about Dart syntax, while lacking Vitest's ownership of runner/plugin loading. Its file/barrel granularity naturally yields broad sets. [Local implementation](../lib/src/source_graph.dart), [workspace resolution](../lib/src/workspace.dart), and [supported boundaries](../README.md#selection-boundaries) define those claims.

The recorded [history study](history.md#results-of-the-corrected-history-study) gives AppFlowy production commits +2.3% median paired savings, about 93% of files selected across comparable changes, and 310 ms median selection. LocalSend whole commits run all 12 or 13 files, with 1.89 s median selection. Its per-commit complete-execution medians range from 3.79 to 5.71 s, versus 5.68 to 7.60 s for selection plus execution. Production commits regress by about 47%. Across the historical production sample, 0/11 comparable commits reach 10% median savings. Full plans add selection cost without removing execution.

The [isolated LocalSend source study](localsend-source.md) selects 5/13 files and executes 34/58 tests. Initial paired medians are 10.6% and 11.1%, with replication medians 7.7% and 8.9%. All twelve pairs improve, but they describe one source location, not twelve independent production changes. This demonstrates that graph locality can help. It does not establish general adoption value.

Fewer selected files need not mean faster execution. File counts do not weight test duration, process startup, loading/compilation, shared dependencies, or worker utilization. Import barrels can keep most suites selected; global/native/config changes can require all of them. Caching graph construction can reduce selector overhead in either case, but cannot turn 93% into a narrow set. Transform or task-result reuse attacks execution costs instead. None of these potential savings was measured in this research.

The [http_parser pilot](crystalball-pilot.md#failure-comparison) supplies a correctness counterexample: both the actual static plan and the learned coverage map omit one existing failing child-process test. The selected and complete commands all fail, so exit-code agreement hides the missing failed identity. Cache reuse does not create that absent dependency. A cache of incomplete results could preserve the error longer.

LocalSend's measured overhead justifies revisiting the earlier decision to exclude caching because selection seemed cheap. The separate [phase profile](selector-profile.md) identifies parsing as the largest single bucket, with reads and URI resolution also taking substantial time. The smallest next steps are separate correctness and cost decisions:

1. Keep complete CI execution as the reference for consumers with runtime dependencies. Define a small explicit force-full input policy for subprocess-driven suites before claiming them protected. Start with full reruns for affected subprocess source/input globs. Per-test runtime dependency declarations can come later if broad reruns prove costly. Vitest's documented force triggers are the relevant precedent. Merely declaring the example entry point must also retain its imported dependency closure.
2. Use the [phase profile](selector-profile.md) to choose persistence. Its LocalSend instrumented total attributes about 43% to parsing, 27% to reads, and 18% to URI resolution. Parsing is the largest single bucket, but less than half the total. The smallest cache candidate is versioned per-file extracted directives, keyed by file contents, parser/schema version, and language feature inputs. Re-resolve them under each consumer's current package configuration. A missing or corrupt entry must recompute, and unchanged bytes must not reuse resolution from another consumer. Preserve full/error behavior and removed-file handling. There is no production selector cache today; this proposal remains unimplemented and its speedup unmeasured.
3. Require unchanged plans and failure identities when evaluating such a cache, including conditional branches, resolution differences, config/lock changes, deletions, and invalid source. Then measure the whole selected workflow against independent full runs. A cache hit rate alone does not establish speed or safety. Result reuse needs a later, stronger contract for runner/SDK, lockfiles, environment, runtime inputs, outputs, and complete successful execution.

Do not copy Jest's ignored-unresolved/deleted-input behavior, replace static edges with negative coverage evidence, or port Nx's task platform just to cache a parser. Do not use a daemon, symbol analysis, Cloud tracing, or a test-result cache before its cost and contract justify the complexity. JavaScript libraries do not provide drop-in Dart compatibility. Retain the current static foundation, add the missing runtime-input contract, and optimize only the phase that the profile identifies.

## Pinned first-party references

[J1]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-core/src/SearchSource.ts#L177-L305
[J2]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-haste-map/src/lib/dependencyExtractor.ts
[J4]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-core/src/getChangedFilesPromise.ts#L16-L41
[J5]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-changed-files/src/git.ts
[J6]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-haste-map/src/lib/__tests__/dependencyExtractor.test.ts
[J7]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-resolve-dependencies/src/index.ts#L37-L168
[J8]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-resolve-dependencies/src/__tests__/dependency_resolver.test.ts
[J9]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-haste-map/src/index.ts#L299-L413
[J10]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-haste-map/src/lib/FileProcessor.ts#L193-L214
[J11]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-haste-map/src/crawlers/node.ts#L179-L198
[J12]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-transform/src/ScriptTransformer.ts#L117-L235
[J13]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/babel-jest/src/index.ts#L85-L114
[J14]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/docs/Configuration.md#dependencyextractor-string
[J15]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-test-sequencer/src/index.ts#L175-L254
[J16]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/docs/CLI.md#--onlychanged
[J17]: https://github.com/jestjs/jest/blob/aa88f7cf0bfc7a3a2efbfcab97914886b22d4454/packages/jest-haste-map/src/lib/buildIgnoreMatcher.ts
[V1]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/affected-modules.ts
[V2]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/docs/guide/cli.md#vitest-related
[V3]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/specifications.ts#L129-L186
[V4]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/vcs/git.ts
[V5]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/test/e2e/test/related-deps.test.ts
[V6]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/docs/config/forcereruntriggers.md
[V7]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/cache/fsModuleCache.ts#L327-L423
[V8]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/cache/results.ts
[V9]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/docs/config/fsmodulecache.md
[V10]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/docs/config/experimental.md#L420-L461
[V11]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/cache/dependencies.ts
[V12]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/test/e2e/test/recorded-deps.test.ts#L267-L360
[V13]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/vcs/mtime.ts
[V14]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/docs/guide/recipes/affected-tests.md
[V15]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/modules-resolver.ts
[V16]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/recorded-modules.ts
[V17]: https://github.com/vitest-dev/vitest/blob/47c87ebb5025010141cf8aa5dc69c5b57c10d2fa/packages/vitest/src/node/cache/fsModuleCache.ts#L578-L614
[N1]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/project-graph/affected/affected-tasks.ts
[N2]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/native/affected/tasks/selection.rs#L100-L179
[N3]: https://github.com/nrwl/nx/blob/e2566bbc346466f7fefce7ac942b232c4fe19f69/packages/nx/src/project-graph/affected/affected-tasks.ts#L61-L73
[N4]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/plugins/js/project-graph/build-dependencies/explicit-project-dependencies.ts
[N5]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/native/plugins/js/ts_import_locators.rs#L333-L600
[N6]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/plugins/js/project-graph/build-dependencies/target-project-locator.ts#L122-L199
[N7]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/plugins/js/project-graph/build-dependencies/explicit-package-json-dependencies.ts
[N8]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/project-graph/affected/affected-project-graph.ts
[N9]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/native/affected/projects/implicit_dependencies.rs#L18-L93
[N10]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/project-graph/affected/affected-tasks.spec.ts
[N11]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/utils/command-line-utils.ts#L269-L338
[N12]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/astro-docs/src/content/docs/features/CI%20Features/affected.mdoc
[N13]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/plugins/js/project-graph/affected/lock-file-changes.ts#L28-L143
[N14]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/astro-docs/src/content/docs/features/CI%20Features/remote-cache.mdoc#L78-L124
[N15]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/project-graph/nx-deps-cache.ts#L318-L477
[N16]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/daemon/server/project-graph-incremental-recomputation.ts
[N17]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/astro-docs/src/content/docs/reference/inputs.mdoc
[N18]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/tasks-runner/task-orchestrator.ts#L704-L815
[N19]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/astro-docs/src/content/docs/features/cache-task-results.mdoc#L16-L83
[N20]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/ultracache/overrides.ts
[N21]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/tasks-runner/task-orchestrator.ts#L2896-L2901
[N22]: https://github.com/nrwl/nx/blob/474eb0508caa75d7d1d96aa31fb2325ccc862497/packages/nx/src/native/tasks/hash_planner.rs#L1316-L1450
