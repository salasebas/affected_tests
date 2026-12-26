# Agent instructions

- Before adding a guard, special case, or test for one, link evidence of real use
  from a public project, documented workflow, or affected user. Otherwise, report
  the case and leave the code alone.
- Prefer running extra tests over missing one, and one general rule over several
  special cases.
- Prefer changes that remove or replace code, tests, and docs over ones that add.
- Test behavior through the compiled CLI in [test/harness.dart](test/harness.dart).
  Run only the tests that cover your change, then the complete suite once before
  you push.
- Before opening a PR, read [CONTRIBUTING.md](CONTRIBUTING.md).
- Add a line here only for a mistake agents keep making. Edit or delete first.
