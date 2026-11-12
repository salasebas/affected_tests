# Agent instructions

## Read for the task

- Before changing selection or execution, read [README.md](README.md) for the
  supported inputs, plan format, and CLI contract.
- Before opening a PR, read [CONTRIBUTING.md](CONTRIBUTING.md) for validation
  commands, PR titles, and automated versioning.
- For benchmark changes, read [bench/README.md](bench/README.md). For consumer
  pilot changes, also read [bench/consumer.md](bench/consumer.md) for lockfile
  replay and completeness requirements.

## Preserve selection safety

- Prefer running extra tests over missing an affected test. Unsupported or
  unmapped inputs require a `full` plan. Invalid history, source, or metadata
  must fail without a plan. An empty `selected` plan means no changed files.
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
  command without appending paths.

## Verify changes

- Extend the compiled-CLI harness in [test/cli_test.dart](test/cli_test.dart)
  for selection and runner behavior. Use its real temporary Git repositories
  to exercise plans, exit codes, and process execution together.
- When expanding selectable inputs, cover the newly supported case and the
  nearby unsupported cases that must still produce a full plan or an error.
- When changing the plan or CLI contract, update its consumers in `bin/`,
  `test/`, and `bench/`, and the README examples together.
- Keep routine benchmark output under ignored `build/bench/`. Replace the
  published snapshot only with a reviewed complete run and matching docs,
  following the benchmark guide.
