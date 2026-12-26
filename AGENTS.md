# Agent instructions

## Read for the task

- Before changing selection or execution, read [README.md](README.md) for the
  supported inputs, plan format, and CLI contract.
- Before opening a PR, read [CONTRIBUTING.md](CONTRIBUTING.md) for validation
  commands, PR titles, and automated versioning.
- Before changing the benchmark, or proposing coverage, caching or another
  selection strategy, read [bench/README.md](bench/README.md).

## Preserve selection safety

- Prefer running extra tests over missing an affected test when the input occurs
  in real use. Before adding a guard, special case, or fallback, find evidence of
  that use and link it in the PR: a public project that has the input, a documented
  Dart, Flutter, Git, or CI workflow that produces it, or a report from someone who
  hit it while using the tool. A reproduction built to find an edge case shows that the bug exists,
  not that it matters. Without evidence, leave the code as it is and report the
  case with what you searched.
- Unsupported or unmapped inputs require a `full` plan. Invalid history, source,
  or metadata must fail without a plan. An empty `selected` plan means no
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

- Extend the compiled-CLI harness in [test/harness.dart](test/harness.dart)
  for selection and runner behavior. Use its real temporary Git repositories
  to exercise plans, exit codes, and process execution together. Put a test in the
  `test/*_test.dart` file for its feature; files run in parallel, so do not combine
  them with `part`.
- When expanding selectable inputs, cover the newly supported case and the
  nearby unsupported cases that must still produce a full plan or an error.
- When changing the plan or CLI contract, update its consumers in `bin/`,
  `test/`, and `bench/`, and the README examples together.
- While you iterate, run only the tests that cover the change, for example
  `dart test --name '^workspace '`. Run the complete suite once, on the final
  diff before you push. After a rebase without conflicts, leave it to CI.
- Keep the default benchmark under a minute and its routine output under ignored
  `build/bench/`. Publish only the latest reviewed `--suites` run, with matching
  results in `bench/README.md`.
