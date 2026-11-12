# Contributing

## Setup

1. Install the [Dart SDK](https://dart.dev/get-dart) 3.8 or later.
2. Run `dart pub get`.

## Before opening a pull request

CI runs these checks on every pull request. Run them locally first:

```sh
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
dart pub publish --dry-run
```

Add an entry to `CHANGELOG.md` for any user-facing change.

## Releasing

Releases are published to pub.dev by the
[`publish` workflow](.github/workflows/publish.yml) using
[automated publishing](https://dart.dev/tools/pub/automated-publishing) from
GitHub Actions. No pub.dev token is stored in the repository.

### One-time setup

1. Publish the first version manually: `dart pub publish`. pub.dev only lets you
   enable automated publishing on a package that already exists.
2. On pub.dev, open the package's **Admin** tab, enable
   **Automated publishing from GitHub Actions**, set the repository to
   `salasebas/dart_affected` and the tag pattern to `v{{version}}`.

### Every release

1. Bump `version` in `pubspec.yaml` and add the matching section to
   `CHANGELOG.md`.
2. Merge the change into `main`.
3. Tag the merge commit and push the tag:

   ```sh
   git tag v1.2.3
   git push origin v1.2.3
   ```

The tag must match the version in `pubspec.yaml`, or pub.dev rejects the upload.
