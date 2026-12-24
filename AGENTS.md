# Agent instructions

## Read for the task

- Before changing selection or execution, read [README.md](README.md) for the
  supported inputs, plan format, and CLI contract.
- Before opening a PR, read [CONTRIBUTING.md](CONTRIBUTING.md) for validation
  commands, PR titles, and automated versioning.
- Before changing the benchmark, or proposing coverage, caching or another
  selection strategy, read [bench/README.md](bench/README.md).

## Avoid stalled commands

- Set up a checkout with `dart pub get --offline`. A sandbox that blocks pub.dev
  makes `dart pub get` retry for about 30 seconds before it fails. Go online only
  when the offline command reports a missing package.
- If pub reports `Operation not permitted` under `active_roots`, run the offline
  command once outside the sandbox. `dart analyze` and `dart test` then start
  inside it.
- Pass a path to `rg`, as in `rg pattern .`. Without a path, `rg` can wait on
  standard input until the command times out.

## Preserve selection safety

- Prefer running extra tests over missing an affected test. Unsupported or
  unmapped inputs require a `full` plan. Invalid history, source, or metadata
  must fail without a plan. An empty `selected` plan means no
  changed files, only files that the caller's `--ignore` patterns match, or only
  sources that tests outside `--test-dir` reach.
  Those patterns must never match a file that `lib/src/ignored_files.dart`
  protects.
- Keep selection read-only in the target checkout. Fetching history and
  resolving dependencies belong to the caller.
- Build dependencies with `analyzer`'s directive AST and resolve package URIs
  with `package_config`. Follow every conditional branch, including branches
  inactive on the current platform.
- In `SourceGraph`, `edge(from, to)` records `from` as a dependent of `to`.
  Traverse from changed dependencies toward tests. Preserve cycle handling,
  bidirectional part edges, and implicit nearest Flutter test configuration
  dependencies.
- Parse Git paths as NUL-delimited records. Preserve committed, staged,
  unstaged, and untracked non-ignored changes, including both rename paths.
  Keep `changed_files` repository-relative and `tests` package-relative.
  Emit sorted lists with `/` path separators on every platform.
- Keep runner arguments as a process argument list. An empty selected plan
  launches nothing. A full plan requires `--allow-full` and runs the supplied
  command, appending only a `--test-dir` other than `test`.

## Verify changes

- Extend the compiled-CLI harness in [test/cli_test.dart](test/cli_test.dart)
  for selection and runner behavior. Use its real temporary Git repositories
  to exercise plans, exit codes, and process execution together.
- When expanding selectable inputs, cover the newly supported case and the
  nearby unsupported cases that must still produce a full plan or an error.
- When changing the plan or CLI contract, update its consumers in `bin/`,
  `test/`, and `bench/`, and the README examples together.
- Keep the default benchmark under a minute and its routine output under ignored
  `build/bench/`. Publish only the latest reviewed `--suites` run, with matching
  results in `bench/README.md`.
