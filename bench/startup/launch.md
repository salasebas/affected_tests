# CLI launch costs

Use the [installed executable](https://dart.dev/tools/dart-install) for
repeated selections. If a project already pins `affected_tests`, use
[`dart run affected_tests`](https://dart.dev/tools/dart-run#in-a-depended-on-package)
to run that version. A global install resolves its own dependencies.

## Startup

Times are in milliseconds, shown as median [minimum, maximum].
Each selection ran in a new process and included JSON output and exit.
Each source edit had five first calls with separate builds or fresh
consumers, then 11 calls reusing one build. Peak RSS is the highest
`/usr/bin/time -l` reading from five more calls, in MiB.

| Project | Entry point | First | Warm | Peak RSS |
| --- | --- | ---: | ---: | ---: |
| Control | Minimal `dart run` | 273 [263, 290] | 211 [194, 246] | 38.7 |
| stream_transform | `dart run affected_tests` | 1125 [872, 1257] | 366 [340, 629] | 58.9 |
| | Direct source | 2728 [1850, 4232] | 1594 [1173, 5700] | 403.2 |
| | Kernel | 290 [226, 412] | 220 [190, 429] | 58.1 |
| | Local native | 127 [116, 187] | 86 [69, 127] | 19.2 |
| | Installed | 123 [119, 183] | 88 [66, 120] | 19.2 |
| AppFlowy Editor | `dart run affected_tests` | 926 [769, 1217] | 507 [398, 540] | 77.2 |
| | Direct source | 1673 [1482, 1871] | 1639 [1172, 2010] | 402.7 |
| | Kernel | 329 [305, 348] | 330 [247, 389] | 77.2 |
| | Local native | 168 [124, 190] | 119 [77, 149] | 27.3 |
| | Installed | 176 [122, 177] | 112 [76, 141] | 27.6 |

The minimal Git dependency had the same lock and package graph apart
from its revision and location. Its only code change replaced the entry
point with `void main() => print('ok');`. It measures the cost of launching
a package without selecting tests. The real package has more inputs for
the SDK to check.

The separate [profile run](README.md) used five plain and five instrumented
rounds, down from the default 40 and 20. The median time before
`main` was 218 of 408 ms on stream_transform and 183 of 446 ms on AppFlowy
with `dart run`. Native startup took 18 and 16 ms. Git then overlapped
with graph construction. The selector waited another 20 ms for Git on
stream_transform and less than 1 ms on AppFlowy.

## Setup and reuse

Each row covers five trials per cache state. The install row includes
resolution and native compilation. The other rows time separate commands.
Both compilers used the consumer's package configuration after resolution.
Peak RSS covers both cache states.

| Command | Empty Pub cache | Populated Pub cache | Peak RSS, MiB | Output bytes |
| --- | ---: | ---: | ---: | ---: |
| `dart install` | 3055 [2901, 4375] | 3016 [2634, 3315] | 170.5 | 7,227,456 |
| `dart pub get --enforce-lockfile --no-example` | 888 [825, 1289] | 232 [220, 258] | 103.4 | |
| `dart compile exe` | 2336 [2126, 2564] | 2352 [2114, 3968] | 171.0 | 7,227,440 |
| `dart compile kernel --no-link-platform` | 436 [425, 481] | 474 [424, 718] | 129.3 | 2,436,312 |

For a populated Pub cache, estimate the total as setup plus the first
call plus the warm median for each remaining call. Include dependency
resolution for the consumer and the full install cost for the installed
tool. Both use projects whose own dependencies are already resolved.

| Entry point | stream_transform, 1 call | stream_transform, 10 calls | AppFlowy, 1 call | AppFlowy, 10 calls |
| --- | ---: | ---: | ---: | ---: |
| `dart run affected_tests` | 1357 | 4652 | 1158 | 5723 |
| Kernel | 996 | 2974 | 1035 | 4007 |
| Local native | 2710 | 3485 | 2751 | 3822 |
| Installed | 3140 | 3933 | 3193 | 4197 |

At these medians, installation pays for itself against `dart run` at
eight calls on stream_transform and seven on AppFlowy. These estimates
depend on machine load. With an empty cache the estimates are six and
five. If the consumer has already run
`pub get`, they are nine and seven. The installed and locally compiled
binaries have similar warm times. A [Kernel file](https://dart.dev/tools/dart-compile#kernel)
costs less to prepare but requires a rebuild when its inputs change.

## Git on macOS

If `command -v git` prints `/usr/bin/git`, resolve Apple's Git once per
shell and try the following for repeated selections.

```sh
git_dir="$(dirname "$(xcrun --find git)")"
PATH="$git_dir:$PATH" affected_tests select --base origin/main
```

Both paths used Apple Git 2.50.1. In 11 alternating pairs, verifying
`HEAD^{commit}` took 24 [21, 27] ms through `/usr/bin/git` and 10 [8, 11]
ms directly. With the installed CLI, the warm source edit took
44 [40, 54] ms on stream_transform and 92 [64, 134] ms on AppFlowy.
The AppFlowy ranges overlap. These times exclude the one-time lookup.

## Reproduce the comparison

Use the [startup driver](README.md) with revision
[`fd762c0`](https://github.com/salasebas/affected_tests/commit/fd762c0746cc3c7047761568b98bc71e119cbeb2).
This run used Dart 3.14.0, Flutter 3.50.0, Apple Git 2.50.1, and macOS
26.7.3 on arm64. Other builds and tests shared the 18 cores. Command
order reversed each round. Treat the results as local estimates.

The driver checks the plans for a locked Git dependency, Kernel, and a
local native build. For the installation study, use a local bare clone
of that revision as the Git URL for both the dependency and the installer.
This holds the code constant and excludes the download of the package
itself from pub.dev. After the driver finishes, run this example from
the repository root in a separate shell for the clean stream_transform case.

```sh
revision=$(git rev-parse fd762c0)
repo="$(mktemp -d)/selector.git"
git clone --bare --no-local --single-branch . "$repo"
root="$PWD/build/startup80/build/bench/.cache/stream_transform/pkgs/stream_transform"
base=$(git -C "$root" rev-parse HEAD)
export PUB_CACHE="$(mktemp -d)"
export DART_DATA_HOME="$(mktemp -d)"
dart install "affected_tests@{git: {url: '$repo', ref: $revision}}"
"$DART_DATA_HOME/install/bin/affected_tests" select --base "$base" --root "$root"
```

Repeat with a new `DART_DATA_HOME` and the same `PUB_CACHE`. Use separate
caches for the locked consumer. Check the Git revision and all 13 hosted
versions and hashes in both lockfiles. For the direct source comparison,
run `dart --packages=.dart_tool/package_config.json "$entry"` from the
consumer, where `entry` is the resolved `bin/affected_tests.dart`.
Pass the same selection arguments to each command.

All 414 selections exited successfully and produced byte-identical
JSON for clean, test, and source edits. The plans selected 0, 1, and 21
of 22 tests on stream_transform and 0, 1, and 181 of 196 on AppFlowy.
No application tests ran.
