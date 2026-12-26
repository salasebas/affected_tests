# Contributing

## Setup

1. Install the [Dart SDK](https://dart.dev/get-dart) 3.8 or later.
2. Run `dart pub get`.

## Before opening a pull request

CI runs these checks on every pull request. It tests the stable SDK on Linux,
macOS, and Windows, and Dart 3.8.0 on Linux. After a merge, CI also tests Dart
3.8.0 on macOS and Windows. Run the checks locally first:

```sh
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
dart pub publish --dry-run
```

## Pull request titles

Pull requests are squash-merged, and the PR title becomes the commit on
`main`. Titles must follow [Conventional Commits](https://www.conventionalcommits.org/),
because they decide the next version and the changelog:

| Title | Release |
| --- | --- |
| `fix: ...` | patch |
| `feat: ...` | minor |
| `feat!: ...` or `fix!: ...` | major (minor while the version is below 1.0.0) |
| `chore: ...`, `docs: ...`, `ci: ...`, `test: ...`, `refactor: ...` | none |

Do not edit `CHANGELOG.md` or the version in `pubspec.yaml` by hand.

## Releasing

Releases are automated by [Release Please](https://github.com/googleapis/release-please)
and published to pub.dev with
[automated publishing](https://dart.dev/tools/pub/automated-publishing).

1. Every merge into `main` updates an open release PR that bumps the version in
   `pubspec.yaml`, `.release-please-manifest.json`, and the README's Action example,
   and writes `CHANGELOG.md`.
2. Merging the release PR creates the `vX.Y.Z` tag and the GitHub release.
3. The tag starts [`publish.yml`](.github/workflows/publish.yml), which publishes
   to pub.dev from the `pub.dev` environment. No pub.dev token is stored in the
   repository.

### One-time repository setup

- **GitHub App:** Release Please authenticates as a GitHub App, because tags
  pushed with the default `GITHUB_TOKEN` do not trigger other workflows. The app
  has repository permissions Contents, Issues, and Pull requests (read and
  write) and is installed only on this repository.
- **`release` environment** (branch `main` only): variable
  `RELEASE_APP_CLIENT_ID` and secret `RELEASE_APP_PRIVATE_KEY`.
- **`pub.dev` environment** (tags `v*` only): used by `publish.yml`.
- **Merge settings:** squash merge only, with the PR title as the commit title.
- **pub.dev:** publish the first version manually with `dart pub publish`, because
  automated publishing can only be enabled on an existing package. Then the package's **Admin** tab enables automated publishing from GitHub Actions
  for `salasebas/affected_tests`, tag pattern `v{{version}}`, and requires the
  `pub.dev` environment.
