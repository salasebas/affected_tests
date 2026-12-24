# Changelog

## [0.1.0](https://github.com/salasebas/dart_affected/compare/v0.0.1...v0.1.0) (2026-12-24)


### Features

* balance selected tests with historical file timings ([#14](https://github.com/salasebas/dart_affected/issues/14)) ([7339880](https://github.com/salasebas/dart_affected/commit/7339880b7b2417bddbd0ec6e7ae1a4b19c565358))
* explain why each test was selected ([#24](https://github.com/salasebas/dart_affected/issues/24)) ([e4f87f7](https://github.com/salasebas/dart_affected/commit/e4f87f7d7c236dd338ddf8aea1cbd0dfe0fd935a)), refs [#20](https://github.com/salasebas/dart_affected/issues/20)
* let callers name inputs that require the full suite ([#23](https://github.com/salasebas/dart_affected/issues/23)) ([8c34734](https://github.com/salasebas/dart_affected/commit/8c347341a6c3e4f29182c1cfe540bd2f0e83da81)), refs [#19](https://github.com/salasebas/dart_affected/issues/19)
* safely select tests across workspaces and local packages ([#15](https://github.com/salasebas/dart_affected/issues/15)) ([2cb9c89](https://github.com/salasebas/dart_affected/commit/2cb9c897d41a7ebfd6eb8f8b22ac5a5ce43f9aff))
* select and safely run affected Dart and Flutter tests ([#8](https://github.com/salasebas/dart_affected/issues/8)) ([c5a74ba](https://github.com/salasebas/dart_affected/commit/c5a74ba072256152aa6d7132f453088b47d321c4))


### Bug Fixes

* accept valid Dart sources across local packages ([#17](https://github.com/salasebas/dart_affected/issues/17)) ([9405d03](https://github.com/salasebas/dart_affected/commit/9405d03e4137e5a329e5b15a525c236c1887f287))
* accept valid package sources and measure selection tradeoffs ([#16](https://github.com/salasebas/dart_affected/issues/16)) ([9fca72a](https://github.com/salasebas/dart_affected/commit/9fca72a2f3d4400978e468dd69613b8626220c68))
* reject --full-on patterns that can never match ([#25](https://github.com/salasebas/dart_affected/issues/25)) ([462ecfe](https://github.com/salasebas/dart_affected/commit/462ecfec42674ec90a66003414c5f69eb4bc13e7))
* resolve relative imports that climb past lib/ the way Dart does ([#26](https://github.com/salasebas/dart_affected/issues/26)) ([7ced9bd](https://github.com/salasebas/dart_affected/commit/7ced9bd743509948e075528e827e779c0d984c64))
* select tests when the Pub cache is inside the repository ([#29](https://github.com/salasebas/dart_affected/issues/29)) ([ed5b6b5](https://github.com/salasebas/dart_affected/commit/ed5b6b59470f815aa90f5e708950f7a1cc6ac955))

## 0.0.1

- Project setup. No public API yet.
