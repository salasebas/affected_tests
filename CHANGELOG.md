# Changelog

## [0.3.0](https://github.com/salasebas/affected_tests/compare/v0.2.0...v0.3.0) (2026-12-29)


### Features

* isolate workspace test selection and run the Action's published plan ([#85](https://github.com/salasebas/affected_tests/issues/85)) ([a937321](https://github.com/salasebas/affected_tests/commit/a937321d8c02785855ba0f87b9294343272953e4)), refs [#87](https://github.com/salasebas/affected_tests/issues/87)
* narrow test selection for extension edits and isolated packages ([#83](https://github.com/salasebas/affected_tests/issues/83)) ([f62fa2b](https://github.com/salasebas/affected_tests/commit/f62fa2b5c738ce3552f3dd42d05134832f159381))
* **run:** add --experimental-version-cache for timed Flutter tests ([#124](https://github.com/salasebas/affected_tests/issues/124)) ([6e634e4](https://github.com/salasebas/affected_tests/commit/6e634e469023b77b1b9a0fe24feeca254df4c0f8))
* **run:** pass tests matching changed Dart names first with --name-first ([c78fb0c](https://github.com/salasebas/affected_tests/commit/c78fb0c8775669b1f07c48deea79895ed365de4a))
* **run:** prioritize matching tests with --name-first ([#117](https://github.com/salasebas/affected_tests/issues/117)) ([c78fb0c](https://github.com/salasebas/affected_tests/commit/c78fb0c8775669b1f07c48deea79895ed365de4a))


### Bug Fixes

* **select:** overlap Git revision and package metadata reads ([#110](https://github.com/salasebas/affected_tests/issues/110)) ([dcfa71a](https://github.com/salasebas/affected_tests/commit/dcfa71ac652ce77c66c306a459a0e95ff055b84b))


### Performance Improvements

* overlap workspace discovery with bounded directive reads ([e2b18be](https://github.com/salasebas/affected_tests/commit/e2b18be4b9445c13816a2b2bf9346f24ff406fa7))
* overlap workspace discovery with directive reads and reduce peak memory ([#103](https://github.com/salasebas/affected_tests/issues/103)) ([e2b18be](https://github.com/salasebas/affected_tests/commit/e2b18be4b9445c13816a2b2bf9346f24ff406fa7))
* reduce GitHub Action setup time and peak memory ([#101](https://github.com/salasebas/affected_tests/issues/101)) ([fd762c0](https://github.com/salasebas/affected_tests/commit/fd762c0746cc3c7047761568b98bc71e119cbeb2))
* resolve the repository root and HEAD in one Git process ([#100](https://github.com/salasebas/affected_tests/issues/100)) ([321f1ca](https://github.com/salasebas/affected_tests/commit/321f1ca51a0217024e7edcd8158d9b885e0195e5))
* **run:** suppress analytics for the Flutter timing version check ([#120](https://github.com/salasebas/affected_tests/issues/120)) ([9900c29](https://github.com/salasebas/affected_tests/commit/9900c292f484be1adc6dc8c6dd68be1d20032461))
* **select:** read plain directive strings in one match ([#119](https://github.com/salasebas/affected_tests/issues/119)) ([679d8fa](https://github.com/salasebas/affected_tests/commit/679d8fa5d129fc5e2acecaa4d118c6331acf18ad))
* skip development dependencies and platform linking in the Action ([fd762c0](https://github.com/salasebas/affected_tests/commit/fd762c0746cc3c7047761568b98bc71e119cbeb2))

## [0.2.0](https://github.com/salasebas/affected_tests/compare/v0.1.0...v0.2.0) (2026-12-26)


### ⚠ BREAKING CHANGES

* run the whole suite on a full plan
* run full plans by default in the CLI ([#68](https://github.com/salasebas/affected_tests/issues/68))
* select with one graph and one plan format
* select one package or a workspace with the same graph and plan ([#67](https://github.com/salasebas/affected_tests/issues/67))
* let --ignore skip every file it names ([#66](https://github.com/salasebas/affected_tests/issues/66))
* remove local shards and delegate concurrency to the test runner ([#63](https://github.com/salasebas/affected_tests/issues/63))

### Features

* let --ignore skip every file it names ([#66](https://github.com/salasebas/affected_tests/issues/66)) ([96912ca](https://github.com/salasebas/affected_tests/commit/96912ca37215805f5bf16423fe07c758dcd9d840))
* remove local shards and delegate concurrency to the test runner ([#63](https://github.com/salasebas/affected_tests/issues/63)) ([40c67b3](https://github.com/salasebas/affected_tests/commit/40c67b3112b0f299602d07f879589cb8425061ce))
* run full plans by default in the CLI ([#68](https://github.com/salasebas/affected_tests/issues/68)) ([82c6055](https://github.com/salasebas/affected_tests/commit/82c60553506d07949daa692a715f153ad0d488cf))
* run the whole suite on a full plan ([82c6055](https://github.com/salasebas/affected_tests/commit/82c60553506d07949daa692a715f153ad0d488cf))
* select and run affected tests with a GitHub Action ([#41](https://github.com/salasebas/affected_tests/issues/41)) ([c91bf3c](https://github.com/salasebas/affected_tests/commit/c91bf3c4de8570ae35702ac0dc75a0fae4e2c0e0))
* select one package or a workspace with the same graph and plan ([#67](https://github.com/salasebas/affected_tests/issues/67)) ([5928c3f](https://github.com/salasebas/affected_tests/commit/5928c3f8a1f081c476d0c3add25d1d298476e53a))
* select with one graph and one plan format ([5928c3f](https://github.com/salasebas/affected_tests/commit/5928c3f8a1f081c476d0c3add25d1d298476e53a))
* test workspace packages at the same time with --jobs ([#74](https://github.com/salasebas/affected_tests/issues/74)) ([ed4f108](https://github.com/salasebas/affected_tests/commit/ed4f108b40e1472bd6223b500fafb02417eb7991))


### Bug Fixes

* select tests of a package nested inside a named --test-dir ([#39](https://github.com/salasebas/affected_tests/issues/39)) ([c10f2f2](https://github.com/salasebas/affected_tests/commit/c10f2f2f46fd7186b28996312d256f5f33d175be))
* stop timed workers from failing on Windows, and run the tests in parallel ([#50](https://github.com/salasebas/affected_tests/issues/50)) ([68aa885](https://github.com/salasebas/affected_tests/commit/68aa885aee9228ba4357609a5eb5afa3feab9300))
* stop timed workers from racing to build the test runner ([68aa885](https://github.com/salasebas/affected_tests/commit/68aa885aee9228ba4357609a5eb5afa3feab9300))


### Performance Improvements

* find packages by path instead of scanning them all ([4301f50](https://github.com/salasebas/affected_tests/commit/4301f50d9ba6e7262c5896e0a4f4852c65eb28d8))
* follow only dependencies that can reach a local package ([6907ed2](https://github.com/salasebas/affected_tests/commit/6907ed280ffd288bc0fc98d04a3638f58fdc5052))
* parse files that packages share only once ([647434d](https://github.com/salasebas/affected_tests/commit/647434dd55816d2ae49f19a49e86e767200fd03b))
* parse sources on several isolates ([ee3a0fd](https://github.com/salasebas/affected_tests/commit/ee3a0fd06adc6b3b1d22f03f2a04e27b40ed4d58))
* plan up to 5.8x faster in workspaces with thousands of packages ([#70](https://github.com/salasebas/affected_tests/issues/70)) ([4301f50](https://github.com/salasebas/affected_tests/commit/4301f50d9ba6e7262c5896e0a4f4852c65eb28d8))
* prepare the Action faster by compiling to kernel ([#73](https://github.com/salasebas/affected_tests/issues/73)) ([d3c4b18](https://github.com/salasebas/affected_tests/commit/d3c4b18167da4f8afc0177d59e046fdbd4131b89))
* read Git changes while the source graph builds ([#61](https://github.com/salasebas/affected_tests/issues/61)) ([2d27a0e](https://github.com/salasebas/affected_tests/commit/2d27a0e3639397ecaa84b5d7264af369cff01278))
* read only the directives of each file, without analyzer ([291b289](https://github.com/salasebas/affected_tests/commit/291b289b6e0313d6366411a49f1a62b3c5bab175))
* resolve each imported file once ([#60](https://github.com/salasebas/affected_tests/issues/60)) ([053fbfc](https://github.com/salasebas/affected_tests/commit/053fbfc4de2a0f5262158786b466a9bf2bfab93f))
* run independent Git reads at the same time ([#46](https://github.com/salasebas/affected_tests/issues/46)) ([5c50e74](https://github.com/salasebas/affected_tests/commit/5c50e74cdccdf20a471ea7df6c3dc20710149678))
* select 1.3x faster by not recomputing paths in the import graph ([#69](https://github.com/salasebas/affected_tests/issues/69)) ([c508743](https://github.com/salasebas/affected_tests/commit/c5087435535691ca301080703ae4635cfc3c1e73))
* select 3x faster when a workspace change touches many files ([#58](https://github.com/salasebas/affected_tests/issues/58)) ([affd363](https://github.com/salasebas/affected_tests/commit/affd363f7bc7f3ef148d82706d630b3db2587e4e))
* select up to 1.5x faster when workspace packages resolve separately ([#72](https://github.com/salasebas/affected_tests/issues/72)) ([647434d](https://github.com/salasebas/affected_tests/commit/647434dd55816d2ae49f19a49e86e767200fd03b))
* select up to 2x faster by parsing sources in parallel ([#59](https://github.com/salasebas/affected_tests/issues/59)) ([ee3a0fd](https://github.com/salasebas/affected_tests/commit/ee3a0fd06adc6b3b1d22f03f2a04e27b40ed4d58))
* select up to 7x faster with --workspace by skipping unrelated dependencies ([#56](https://github.com/salasebas/affected_tests/issues/56)) ([6907ed2](https://github.com/salasebas/affected_tests/commit/6907ed280ffd288bc0fc98d04a3638f58fdc5052))
* start up to 2.6x faster by reading imports without analyzer ([#71](https://github.com/salasebas/affected_tests/issues/71)) ([291b289](https://github.com/salasebas/affected_tests/commit/291b289b6e0313d6366411a49f1a62b3c5bab175))
* stop recomputing paths in the import graph ([c508743](https://github.com/salasebas/affected_tests/commit/c5087435535691ca301080703ae4635cfc3c1e73))
* walk the source graph once for all changed files ([affd363](https://github.com/salasebas/affected_tests/commit/affd363f7bc7f3ef148d82706d630b3db2587e4e))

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
