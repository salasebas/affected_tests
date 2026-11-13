# Selector cost and the limits of a parser cache

This diagnostic profiles the existing selector; it does not implement or measure a cache. It complements the [consecutive history study](history.md) and the [tool comparison](selector-strategy-comparison.md). Keep compatibility fixes separate from these measurements.

## Inputs and method

The measured source tree is commit `36f4416bb2a9ef2d193228498aaf72a850cab90d`. The selector lockfile SHA-256 is `b8cbd29829ed332fab843601f50b17aafd3302ada32db46eb95e246f4605b741`. The host is the same Apple M5 Pro/macOS machine used for the history study, with Dart 3.14.0 and analyzer 14.7.0. Consumer configurations and lockfiles are the prepared corrected-history fixtures, not freshly resolved dependencies.

| Fixture | Head | Base | Scope |
| --- | --- | --- | --- |
| AppFlowy Editor | `37521c205f8590c4e761582710c7f246ff837920` | `99e7e1efa225d143fb48e7e6b11ee883b0bbfad8` | single package |
| LocalSend | `8ee9b1bd13f4864eaf2caeee77a59833a2af6906` | `e4c9b0cd3638e3aae04d1c331d8e67052fc2f4d2` | `app`, explicit `common`, and resolved local dependencies |

Two disposable source copies were compiled ahead of time with the same dependency lock: an unchanged baseline and an instrumented copy. Both start a fresh process for every selection. Three pairs per fixture alternate baseline/profiled order, with the starting order reversed for LocalSend. Every pair produced structurally identical JSON plans. No test suite ran during this profile.

The probes use wall-clock `Stopwatch` intervals around metadata, discovery, language ownership, source reads, parsing/feature creation, URI resolution, graph construction, and traversal. Read intervals include asynchronous waits. URI resolution includes synchronous existence and symlink checks. These are not CPU samples. Graph totals contain the individual graph phases and must not be added to them. Component medians need not add to the median total. AppFlowy's Git/startup work was not separately instrumented.

The first exploratory attempt overlapped this repository's analysis/CLI validation. It is retained under `build/bench/.selector-phase-profile/contended-attempt/` and excluded. The published six pairs ran after those checks finished, with no competing test suite or compilation launched by this session. Filesystem caches can be warm; this was not a controlled cold-disk experiment.

## Measured phases

All values below are medians over three processes, in milliseconds. Probe overhead is visible in the separate baseline and instrumented totals; it has not been subtracted from individual phases.

| Phase | AppFlowy Editor | LocalSend |
| --- | ---: | ---: |
| Unchanged executable, total | 272.957 | 1,871.031 |
| Instrumented executable, total | 302.950 | 1,928.296 |
| Git | not isolated | 110.531 |
| Workspace scope | not applicable | 12.894 |
| Graph metadata | 4.293 | 3.579 |
| Discovery | 13.619 | 6.571 |
| Language ownership | 2.129 | 22.761 |
| Source reads | 59.271 | 519.230 |
| Parsing and feature creation | 55.820 | 829.939 |
| URI resolution | 25.312 | 346.231 |
| Graph total, including its phases | 162.542 | 1,793.802 |
| Affected-test traversal | 0.152 | 0.075 |

Each AppFlowy process builds one graph and parses 587 files. Each LocalSend process builds two distinct consumer-resolution graphs and makes 4,943 parse calls for 4,454 unique absolute-file/language keys. The 489 repeated keys are about 9.9% of parse calls. That is a diagnostic count, not a cache hit rate: it does not hash contents or validate reuse. Sharing directives would still require separate URI resolution for distinct consumer configurations.

These fixtures exercise different boundaries. Single-package mode stops at external hosted packages. Workspace mode follows hosted sources that can lead back into local packages, using each consumer's resolution. This profile is not a comparison under identical graph workloads. See [source graph construction](../lib/src/source_graph.dart) and [workspace construction](../lib/src/workspace.dart).

AppFlowy emits a selected plan. LocalSend emits a full plan because this whole commit changes `.fvmrc` and other global/native inputs. The profile deliberately retains that behavior. It does not change scope to manufacture a narrower result.
The selector builds and validates the graph before emitting that full plan. This preserves the requirement that invalid source fails without a plan, so full plans still pay graph-construction cost.

## What a cache could change

Parsing/feature creation accounts for roughly 43% of the instrumented LocalSend total. Source reads account for about 27%, and URI resolution about 18%. The reverse traversal itself is negligible. This supports investigating directive extraction reuse; it does not support describing all 1.9 seconds as parser cost.

An idealized zero-cost replacement of only the measured parsing bucket would remove about 830 ms from these instrumented LocalSend runs. That is an attribution exercise, not a measured cache saving or a forecast: real lookup, content checks, invalidation, serialization, remaining reads, and resolution still cost time. AppFlowy's corresponding parsing bucket is only about 56 ms.

A cache of the same graph preserves selection. It cannot narrow a broad barrel dependency, turn a full plan into a selected plan, or discover the [missing child-process dependency](crystalball-pilot.md#failure-comparison). When selection still requires the complete command, reducing its overhead can approach the cost of running that command directly; it creates no test-execution saving by itself.

The smallest useful candidate is a cache of unresolved directives, keyed by source content, parser/cache schema version, and effective language features. Re-resolve those directives under each consumer's current package configuration. Missing or corrupt entries must recompute; removed files, malformed source, conditional branches, parts, and changed metadata must retain their current full/error behavior. Jest's persisted extraction and Nx's hash-validated dependency data are relevant precedents, detailed in the [source comparison](selector-strategy-comparison.md). This candidate remains unimplemented and unmeasured.

## Evidence and reproduction limits

The published `selector_phase_profile` section of [results.json](results.json) retains all six pairs' times/probes, execution order, fixture arguments, plan hashes, the full plan once per fixture, and the exact two diagnostic Ruby scripts. Per-sample plans, binaries, source copies, and stdout/stderr remain under ignored `build/bench/.selector-phase-profile/`. Each per-sample plan matches its published fixture plan by hash. The published section is a compact derivative of that raw output; it is not a fresh execution or a replacement for the history measurements.

For a diagnostic replay, prepare the corrected-history fixtures with their recorded SDKs/locks first, use the recorded source revision and selector lock, and create separate clean and instrumented source copies in the recorded directory layout. Run the recorded instrumenter against only the instrumented copy, resolve the selector copies with the same enforced lockfile, compile each `bin/dart_affected.dart`, then run the recorded pair script. Its fixture paths identify an existing local prepared run, so a new machine must update that prefix to its own equivalent prepared fixtures. Do not run analysis, compilation, or test suites concurrently with the pairs. Equality of all six plans is required before interpreting the phase output.

The archived instrumenter uses text substitutions without match assertions. Its single-package Git substitution did not match the recorded source, which is why AppFlowy's Git phase is not isolated. Inspect the emitted probe keys as well as plan equality. A new instrumenter must reject unexpected missing substitutions; changing it requires a new measurement with new input hashes.

This is a bounded two-fixture diagnosis. It does not establish cache correctness, cache speedup, usage frequency, or a general adoption recommendation.
