# dart_affected

[![CI](https://github.com/salasebas/dart_affected/actions/workflows/ci.yml/badge.svg)](https://github.com/salasebas/dart_affected/actions/workflows/ci.yml)
[![pub package](https://img.shields.io/pub/v/dart_affected.svg)](https://pub.dev/packages/dart_affected)
[![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)

Run only the Dart and Flutter tests a change can affect.

> **Status:** early development. There is no public API yet.

## Installation

Once the package is published to pub.dev:

```sh
dart pub add --dev dart_affected
```

For a Flutter project:

```sh
flutter pub add --dev dart_affected
```

## Development

Requires Dart SDK 3.8 or later.

```sh
dart pub get
dart format .
dart analyze --fatal-infos
dart test
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the pull request and release process.

## License

[BSD 3-Clause](LICENSE)
