# Changelog

## [0.1.0](https://github.com/salasebas/affected_tests/compare/v0.0.1...v0.1.0) (2026-12-24)


### ⚠ BREAKING CHANGES

* rename the package and command to affected_tests ([#31](https://github.com/salasebas/affected_tests/issues/31))

### Features

* balance selected tests with historical file timings ([#14](https://github.com/salasebas/affected_tests/issues/14)) ([7339880](https://github.com/salasebas/affected_tests/commit/7339880b7b2417bddbd0ec6e7ae1a4b19c565358))
* explain why each test was selected ([#24](https://github.com/salasebas/affected_tests/issues/24)) ([e4f87f7](https://github.com/salasebas/affected_tests/commit/e4f87f7d7c236dd338ddf8aea1cbd0dfe0fd935a)), refs [#20](https://github.com/salasebas/affected_tests/issues/20)
* let callers name inputs that require the full suite ([#23](https://github.com/salasebas/affected_tests/issues/23)) ([8c34734](https://github.com/salasebas/affected_tests/commit/8c347341a6c3e4f29182c1cfe540bd2f0e83da81)), refs [#19](https://github.com/salasebas/affected_tests/issues/19)
* rename the package and command to affected_tests ([#31](https://github.com/salasebas/affected_tests/issues/31)) ([75928ee](https://github.com/salasebas/affected_tests/commit/75928ee3afcb3f88e6ed730a776de9a3816069c5))
* safely select tests across workspaces and local packages ([#15](https://github.com/salasebas/affected_tests/issues/15)) ([2cb9c89](https://github.com/salasebas/affected_tests/commit/2cb9c897d41a7ebfd6eb8f8b22ac5a5ce43f9aff))
* select and safely run affected Dart and Flutter tests ([#8](https://github.com/salasebas/affected_tests/issues/8)) ([c5a74ba](https://github.com/salasebas/affected_tests/commit/c5a74ba072256152aa6d7132f453088b47d321c4))
* select tests in another directory with --test-dir ([#34](https://github.com/salasebas/affected_tests/issues/34)) ([6387aeb](https://github.com/salasebas/affected_tests/commit/6387aeb8e3f2576cdf972f6859b8b8cc3734cc49))


### Bug Fixes

* accept valid Dart sources across local packages ([#17](https://github.com/salasebas/affected_tests/issues/17)) ([9405d03](https://github.com/salasebas/affected_tests/commit/9405d03e4137e5a329e5b15a525c236c1887f287))
* accept valid package sources and measure selection tradeoffs ([#16](https://github.com/salasebas/affected_tests/issues/16)) ([9fca72a](https://github.com/salasebas/affected_tests/commit/9fca72a2f3d4400978e468dd69613b8626220c68))
* do not miss tests of a package nested inside test/ with --workspace ([#38](https://github.com/salasebas/affected_tests/issues/38)) ([2bf7844](https://github.com/salasebas/affected_tests/commit/2bf784430e56a02801b1102a69e6208991798de6))
* do not miss tests when a dependency imports the target package back ([#35](https://github.com/salasebas/affected_tests/issues/35)) ([00d4114](https://github.com/salasebas/affected_tests/commit/00d411412f21e7160f5e7219e1f948a8a5e1ef13))
* reject --full-on patterns that can never match ([#25](https://github.com/salasebas/affected_tests/issues/25)) ([462ecfe](https://github.com/salasebas/affected_tests/commit/462ecfec42674ec90a66003414c5f69eb4bc13e7))
* resolve relative imports that climb past lib/ the way Dart does ([#26](https://github.com/salasebas/affected_tests/issues/26)) ([7ced9bd](https://github.com/salasebas/affected_tests/commit/7ced9bd743509948e075528e827e779c0d984c64))
* select tests when the Pub cache is inside the repository ([#29](https://github.com/salasebas/affected_tests/issues/29)) ([ed5b6b5](https://github.com/salasebas/affected_tests/commit/ed5b6b59470f815aa90f5e708950f7a1cc6ac955))

## 0.0.1

- Project setup. No public API yet.
