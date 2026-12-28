# Reuse the CLI in CI

Cache the executable if your jobs repeatedly install the same version.
A populated Pub cache still left about two seconds of compilation per job.
Restoring the executable and downloading a prebuilt release both avoided
that cost. Neither consistently beat the other on the same connection.
Keep the existing release process for now.

## Cache the executable

Use a trusted cache with an exact key that includes the CLI version, OS,
architecture, and Dart SDK, such as `affected_tests-0.2.0-macos-arm64-dart3.14.0`.
On a miss, run these commands in a macOS GitHub Actions job with Dart 3.12
or later. Save only `$RUNNER_TEMP/cli/affected_tests` under that key.

```sh
export DART_DATA_HOME="$RUNNER_TEMP/dart"
dart install affected_tests@0.2.0
mkdir -p "$RUNNER_TEMP/cli"
cp -L "$DART_DATA_HOME/install/bin/affected_tests" "$RUNNER_TEMP/cli/"
```

On macOS, the installed command was an absolute symlink into the install
directory. `cp -L` copies its target. On a hit, skip installation. In either
case, run `"$RUNNER_TEMP/cli/affected_tests" select --base origin/main`.
Change the pinned version and key together to upgrade or roll back.
Avoid partial key matches. Rebuild under a new key to refresh dependencies.

This applies to jobs that use [`dart install`](https://dart.dev/tools/dart-install).
Keep `dart run affected_tests` for a project pin. The [GitHub Action](../../action.yml)
builds a Kernel file through a separate path.

## Time to the first correct plan

Each row shows milliseconds as median [minimum, maximum] over six trials
per project. The timer ran from shell launch through the first successful
`select` on a source edit, including JSON output and exit.

| Method | stream_transform | AppFlowy Editor | Archive bytes | Peak RSS, MiB |
| --- | ---: | ---: | ---: | ---: |
| Install, empty Pub cache | 3146 [2845, 3846] | 3250 [2909, 5290] | 1,310,125 | 186.4 |
| Install, populated Pub cache | 2613 [2402, 3402] | 2810 [2403, 5129] | 0 | 186.3 |
| Restore executable, tar.zst | 214 [198, 264] | 304 [275, 549] | 2,882,848 | 27.1 |
| Download prototype, tar.gz | 230 [214, 308] | 271 [211, 301] | 2,886,977 | 27.0 |

Installs used live pub.dev. Both binary paths used fresh HTTP downloads
over loopback. They include directory setup, SHA-256 verification against
a pinned digest, extraction, and a platform check. The table excludes
remote cache and GitHub latency. Archive bytes exclude registry metadata,
headers, and transport overhead. The cold total sums the 13 package
archives checked against Pub's cached hashes. Warm trials reused all 13.

Peak RSS is the largest per-command reading from five separate AppFlowy
trials per method. Run `/usr/bin/time -l` on each command, including
`dart install`. Timing only the parent shell missed the compiler.

## When a download wins

For stream_transform, a release has 2,382 ms of extra network time before
it reaches the warm install median, or 2,915 ms against a cold install.
With 150 ms of fixed overhead, the required throughput is about 10.35
and 8.35 Mbps respectively. AppFlowy needs 9.67 and 8.17 Mbps.
These estimates hold the observed pub.dev times constant.

For a remote cache, compare **mean** times. Let `H` be a hit, `M` a miss
including lookup and installation, and `D` a release download. When
`H < D < M`, always downloading saves time above a miss rate of
`(D - H) / (M - H)`.

The model below assumes 100 Mbps, 50 ms per cache lookup, and 150 ms per
release request. It adds `bytes × 8 / 100000` ms for each binary transfer
and assumes the job saves the cache after selection.

| Project | Hit | Miss, warm / cold | Download | Break-even misses, warm / cold |
| --- | ---: | ---: | ---: | ---: |
| stream_transform | 501 ms | 2760 / 3280 ms | 628 ms | 5.6% / 4.6% |
| AppFlowy Editor | 622 ms | 3377 / 3604 ms | 646 ms | 0.9% / 0.8% |

The thresholds are sensitive to load. Leaving out the first AppFlowy
round moves its warm threshold to 2.4%. Measure misses and transfer times
on real runners before committing to a release workflow.

## Reproduce the comparison

Use the [startup fixtures](README.md) and the source, test, and clean
cases in [the driver](run.dart). This run used macOS 26.7.3 arm64,
Dart 3.14.0, Flutter 3.50.0, and Apple Git 2.50.1. The 18 cores were shared.
Fresh directories simulated new runners on one host. The SDK, filesystem
cache, and resolved fixture dependencies persisted.

1. Install `affected_tests@0.2.0` once with isolated `PUB_CACHE` and
   `DART_DATA_HOME` directories. Keep the populated cache. The published
   `bin`, `lib`, and pubspec matched [v0.2.0](https://github.com/salasebas/affected_tests/tree/v0.2.0).
2. Create a consumer with an exact dependency on that version. Run
   `dart pub get --offline` against the populated cache. Compile the hosted
   `bin/affected_tests.dart` with [`dart compile exe`](https://dart.dev/tools/dart-compile#exe)
   and `--packages` pointing at the consumer's package configuration.
   Check the package hashes against each fresh install.
3. Pack the compiled executable as `affected_tests-0.2.0-macos-arm64.tar.gz`.
   Pack the installed copy with tar and zstd under the cache key. Both
   archives contain one executable named `affected_tests`. Serve them on
   localhost. Download with `curl`, verify with `shasum -a 256 -c`, then
   extract and check `file -b` for a Mach-O arm64 executable on this host.
4. Give each trial a new install directory. Use an empty Pub cache for
   each cold install. Run cold install, cache hit, warm install, and
   release in odd rounds. Reverse the order in even rounds.
   Run `select --base <pinned revision> --root <package>`. Compare each
   plan byte for byte with the installed CLI and check the expected tests.

All 144 plans matched. Clean, test, and source edits selected 0, 1, and
21 of 22 tests on stream_transform and 0, 1, and 181 of 196 on AppFlowy.
Appending one byte failed verification before extraction. An x86_64
Mach-O with its own valid digest failed the platform check before launch.

## Cost of a second distribution channel

Across five builds after resolution, compilation took 2001 [1907, 2217] ms.
Packaging and hashing took 346 [284, 531] ms for the release and
74 [70, 349] ms for the cache. Upload, signing, and publication were
outside the prototype. Each release would add about 2.9 MB per target
at this size.

[Dart Sass](https://sass-lang.com/install/#install-anywhere-standalone)
offers platform archives alongside package managers.
[uv](https://github.com/astral-sh/uv/releases/tag/0.14.0) also publishes
checksums and build attestations. A comparable x64 and arm64 matrix for
Linux, macOS, and Windows would require six builds and smoke tests.
Only macOS arm64 was measured. Dart supports cross-compilation to Linux.

Revisit archives if real jobs frequently miss the cache and a download
reliably beats fallback installation. Keep pub.dev as the fallback.
Pin each version, target, and digest together. Verify provenance against
the release workflow and retain prior versions for rollback. Account for
macOS signing and notarization, plus Windows signing.
