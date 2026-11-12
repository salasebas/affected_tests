# Public local-package benchmark

This experiment adds Dart's `file` package to the existing AppFlowy Editor and
`args` evidence. It measures a supported local dependency setup and keeps the
previous experiments in [results.json](results.json). Its section is
`local_packages`. The [research note](selection-research.md) records source
inspection and the upstream test contract behind the injected failure.

## Reproduce the complete experiment

From the repository root, with Git, Dart 3.14.0, and network access:

```sh
	dart pub get
	dart run bench/local_packages.dart 3 > build/bench/local-packages-results.json
```

The selector's `lib/`, `bin/`, and manifest must be committed. The runner compiles
that selector, creates an ignored disposable sparse checkout, and records its
source commit. It fetches `dart-lang/tools` at
[`ddda9d89dc111f1683c713a2f6f7951a01cb75ad`](https://github.com/dart-lang/tools/tree/ddda9d89dc111f1683c713a2f6f7951a01cb75ad).
The original `pkgs/file` manifest overrides `file_testing` with a sibling path.
Both packages resolve independently. No manifests or overrides are patched.
`file_testing` has no test directory and launches no runner.

Replay the published resolution with the original manifests:

```sh
	dart run bench/local_packages.dart 3 --replay=bench/results.json > build/bench/local-packages-replay.json
```

Replay restores both recorded lockfiles and uses `pub get --enforce-lockfile`.
A missing dependency stops the run. Initial resolution can change over time;
compare exact SDK and dependency identities when comparing fresh runs.

The JSON contains source revisions, both complete lockfiles, selector plans,
individual paired samples, preparation time, and failure identities. After a
complete run, the runner prints its retained artifact path to stderr. Routine
outputs stay under `build/bench/`. Publish only a reviewed complete run, replacing
`local_packages` in the existing snapshot while preserving other experiments.

## Measure total workflow time and failure agreement

The unchanged complete suite must pass before measurement. Selection first
checks the clean checkout produces no selected tests. Each scenario then changes
only one original upstream file:

- Source edit appends a newline to `lib/src/backends/memory/memory_file.dart`.
- Test edit appends a newline to `test/utils_test.dart`.
- Regression changes the memory file's read operation callback into a write
  callback. The existing `Read operations invoke opHandle` test must fail.

Each scenario uses a fresh selector process for each repetition. The benchmark
runs its actual selected paths and a separate complete suite, alternating which
execution comes first. Both use the same default VM runner and JSON reporter.
Selection time includes process startup, Git, metadata, discovery, parsing, and
traversal. Workflow time is selection plus selected execution. Preparation,
compilation, dependency resolution, and initial complete warm-up are separate.

Selected and complete failures must agree by package, test file, and test name.
An unexpected exit, missing regression failure, or different failure identity
stops the experiment. The ordinary single-package selector must still report a
full plan for this path-dependent package. The new workspace command supports
that original setup with an explicit scope:

```sh
	dart_affected select --base ddda9d89dc111f1683c713a2f6f7951a01cb75ad \
	  --workspace --root pkgs/file --package pkgs/file_testing
```

## Results

Measured on 2026-11-12, macOS, Apple M5 Pro, Dart 3.14.0. The selector
source is `6e8e17f36448e1e1c09588cbd0201315d22e3d53`. Each row contains three paired
observations with alternating execution order. Values below are medians; workflow
medians use each observation's complete selection-plus-execution sum.

| Case | Selected files | Selector | Selection + tests | Complete suite |
| --- | ---: | ---: | ---: | ---: |
| Source change | 5/5 | 198 ms | 13.35 s | 12.92 s |
| Test-only change | 1/5 | 233 ms | 0.73 s | 12.43 s |
| Injected regression | 5/5 | 224 ms | 12.91 s | 12.87 s |

The test-only case demonstrates a useful reduction in this sample. Source
selection retains all five files because the test framework reaches the local
memory backend through glob. These tests retain the complete execution cost. The
source and regression observations vary and do not establish a stable source
change speedup. Use the complete suite as the reference gate.

All original baselines and non-regression selected and complete runs passed.
Each injected run exited 1 in both workflows and detected exactly the same
failure, `file: test/memory_operations_test.dart: Read operations invoke opHandle`.
No observed failure lay outside the selected files. This bounded mutation
does not prove protection against every possible regression.

Because source selection retains all five files, regression agreement checks
execution wiring rather than narrower source selection. The CLI fixtures exercise
cross-package edges independently. This fixture demonstrates its original local
dependency setup and the test-only execution gain. The later full-command
dispatch fix does not change the measured selection path.

Preparation took 5.51 s; the initial complete warm-up took
14.91 s. Both are excluded from the table. Test-file counts
are not test-case counts, and the memory/chroot files remain indivisible. These
are local warmed observations on one host, with possible machine activity and
filesystem cache effects. They do not predict another project's CI runtime.
