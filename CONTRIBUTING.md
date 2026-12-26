# Contributing

Use [Dart](https://dart.dev/get-dart) 3.8 or later. Run these checks before
opening a pull request.

```sh
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
dart pub publish --dry-run
```

## Pull request titles

Use [Conventional Commits](https://www.conventionalcommits.org/). The PR title
becomes the squash commit title on `main` and determines the next version.

| Title prefix | Version change |
| --- | --- |
| `fix:` | Patch |
| `feat:` | Minor |
| `feat!:` or `fix!:` | Major, or minor before 1.0.0 |
| `chore:`, `docs:`, `ci:`, `test:`, `refactor:` | None |

Do not edit `CHANGELOG.md` or the version in `pubspec.yaml` by hand.

## Releases

After merges to `main`, [Release Please](https://github.com/googleapis/release-please)
updates the version and changelog in a release PR. Merging it creates a GitHub
release and a `vX.Y.Z` tag that [publishes to pub.dev](.github/workflows/publish.yml).

### One-time setup

1. Enable only squash merges. Use the PR title as the commit title.
2. Install the GitHub App only on this repository. Grant read and write access
   to **Contents**, **Issues**, and **Pull requests**.
3. Restrict the `release` environment to `main`. Set the variable
   `RELEASE_APP_CLIENT_ID` and secret `RELEASE_APP_PRIVATE_KEY`.
4. Restrict the `pub.dev` environment to `v*` tags.
5. Publish the first version with `dart pub publish`. In **Admin** on pub.dev,
   enable [automated publishing](https://dart.dev/tools/pub/automated-publishing)
   for `salasebas/affected_tests` with tag pattern `v{{version}}`.
   Require the `pub.dev` environment.
