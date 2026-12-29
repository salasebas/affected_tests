# Replay an early test batch

Use this macOS experiment for [#123](https://github.com/salasebas/affected_tests/issues/123).
It runs third-party code in disposable checkouts. Use an empty build directory,
a local copy of Flutter 3.50.4 with Dart 3.14.4, Git, and a local Pub cache.
Keep the merge check independent. A green first batch is provisional.

## Prepare

Set `FLUTTER_ROOT` to the SDK. Run these commands at the repository root.
The lock below serializes local experiments that share the same machine.

```sh
set -e
export PATH="$FLUTTER_ROOT/bin/cache/dart-sdk/bin:$FLUTTER_ROOT/bin:$PATH"
export PUB_CACHE="$PWD/build/123/pub" TMPDIR="$PWD/build/123/tmp"
export CI=true FLUTTER_SUPPRESS_ANALYTICS=true DART_SUPPRESS_ANALYTICS=true
mkdir -p "$PUB_CACHE" "$TMPDIR" build/107/maps
dart pub get
dart compile exe bin/affected_tests.dart -o build/selector
dart bench/hybrid/bases.dart prepare streams http editor entries mounted provided
locked() { /usr/bin/lockf -k /tmp/affected-tests-104-107-bench.lock "$@"; }
```

The [bases](../prediction/cases.dart) use sparse Git checkouts, local package resolution
and [enforced locks](locks). The newer Bloc revision normally resolves
a whole workspace. The experiment uses Dart's
[standalone package override](https://dart.dev/tools/pub/workspaces#temporarily-resolving-a-package-outside-its-workspace)
for both packages and pins the sibling Bloc dependency to its checkout.
It tests only the Flutter Bloc package.

## Collect and check maps

```sh
locked dart bench/hybrid/bases.dart train editor
locked dart bench/hybrid/collect.dart > build/123/collection.jsonl 2> build/123/collection.err
locked dart bench/hybrid/bases.dart train streams http entries mounted provided
locked dart bench/hybrid/check.dart
for i in 1 2 3 4 5; do
  locked dart bench/hybrid/storage.dart editor lib/src/core/document/path.dart \
    lib/src/plugins/html/html_document_decoder.dart >> build/123/storage.jsonl
done
```

The first command builds the isolated map from scratch. To reuse the
[verified #107 map](../prediction/README.md), first place its uncompressed
JSON in `build/107/maps/editor.json`. Training then checks the SDK, lock,
revision, digest, clean suite, active inventory, and five isolated rows.
Each trainer writes a trusted manifest, invalid-map probes, and a gzip
payload under `build/107`. Keep the manifest separate from untrusted input.

The [single-run check](collect.dart) compares both orders and cache states
with that reference. It starts with #121's reference-informed rotation.
Each warm run inherits the preceding cold run's compiler cache.
The JSON Lines file counts changed rows and missing and extra hits.
The error log identifies each difference. The replays always use the isolated
reference. The [storage probe](storage.dart) checks equivalent line sets for
repeated reads, retained decoded data, and an index of compressed source
blocks. The index lives only for the probe and assumes the verified base.

## Replay and report

```sh
for project in streams http conditional entries mounted provided; do
  locked dart bench/hybrid/run.dart "$project" 5 || exit 1
done
locked dart bench/hybrid/run.dart editor 5 html 'next path'
locked dart bench/hybrid/run.dart editor 1 'next throws' toolbar
dart bench/hybrid/report.dart streams http conditional entries mounted provided editor
```

Each JSON Lines record under `build/123` represents one complete round on
one edit. Use a fresh directory for a new study. To resume a specific edit,
pass its label and set `ROUND` to the next zero-based round. The report
rejects duplicate rounds and changes in file sets, failure names, counts,
exit codes, or recorded selection signals across rounds. Within each round,
the driver checks individual outcomes and load messages. It does not compare
actual start order or per-test locations across rounds.
The conditional fixture creates a fresh Git base on each invocation.
Run all its rounds together.

- `observations.tsv` lists every policy and round. The run column identifies
  the actual invocation shared by identical ordered predictions. The fallback
  column describes when a policy kept the static files before any launcher
  additions. Separate selection and lookup times apply to predictions. A
  dash indicates a value the driver did not measure separately.
- [summary.tsv](summary.tsv) gives medians, nearest-rank p95, minima, and maxima.
  Columns ending in `_speedup` and `_saved` give the median ratio and
  milliseconds saved against static within each round. Completion times
  can include incomplete or incorrect results. Check omissions first.
  At five rounds p95 is the largest observation. One-off controls check
  correctness only.
- `evidence.json` groups per-file signals, fallback reasons, executed paths,
  failure identities and load errors by edit. Raw records retain diagnostic
  messages and the per-stage clocks.

See [results](results.md) for the policies, limitations, and decision.
To export the [training measurements](training.jsonl) after all replays,
combine each trainer report and manifest with jq. The two fixed revisions
are trained during the library reversions.

```sh
for map in streams http conditional entries entries-fixed mounted provided provided-fixed editor; do
  jq -cn --arg map "$map" --slurpfile trainer "build/107/$map.training.json" \
    --slurpfile manifest "build/107/$map.manifest.json" '
    {map:$map} + ($trainer[0] | del(.clean.files)) + ($manifest[0] | del(.active))'
done > build/123/training.jsonl

jq -c 'to_entries[] | {edit:.key} + (.value | {base, mode, aliases, evidence,
  cases: (.results | to_entries | group_by(.value.failures) |
    map({runs:map(.key), failures:.[0].value.failures, loads:.[0].value.loads}))})' \
  build/123/evidence.json > build/123/diagnostics.jsonl
```

In [diagnostics.jsonl](diagnostics.jsonl), each alias shares a measured
run. A suffix of `-rest` identifies the separate second stage. Load errors
are a subset of failures. The larger local evidence file also lists the
actual files executed in each run.

To reproduce the speedups for the five HTML rounds, divide times within
each pair before taking the middle value. Adding the same full check
changes the ratio even though the absolute saving stays the same.

```sh
jq -s '
def median: sort | .[length / 2 | floor];
map(select(.edit == "html") | .runs as $r |
  $r[.aliases.hybrid // "hybrid"] as $h |
  {first: ($r.static.first_ms / $h.first_ms),
   finish: ($r.static.total_ms / $h.total_ms),
   cycle: (($r.static.total_ms + $r.full.total_ms) /
           ($h.total_ms + $r.full.total_ms))}) |
{pairs: length, first: (map(.first) | median), finish: (map(.finish) | median),
 cycle: (map(.cycle) | median), tenfold: (map(select(.finish >= 10)) | length)}
' build/123/editor.jsonl
```

For the separate Dart refresh check, run the [existing trainer](../ordering/train.dart)
after the streams replay restores the clean parent. Column four includes extraction.

```sh
locked dart bench/ordering/train.dart stream_transform > build/123/refresh.txt
gzip -dc build/107/streams.json.gz > build/123/streams-envelope.json
```

The trainer alternates coverage and plain suites. Compare positive line
sets in both representations. This command requires jq.

```sh
jq -ne --slurpfile original build/123/streams-envelope.json \
  --slurpfile fresh build/ordering/streams.json '
  def normalize: with_entries(.value |= with_entries(.value |= unique));
  ($original[0].hits | normalize) == ($fresh[0] | normalize)'
```

## Repeat the CPU sample

The first runs recorded wall time and RSS. The current driver also records
user plus system CPU seconds from macOS `time -l`. To keep the separate
sample isolated, run these commands after restoring the same clean bases.

```sh
export HYBRID_OUT=build/123/cpu
locked dart bench/hybrid/run.dart streams 5 predicate passing
locked dart bench/hybrid/run.dart provided 5 history
locked dart bench/hybrid/run.dart editor 1 html
dart bench/hybrid/report.dart streams provided editor
unset HYBRID_OUT
```

The [observations](observations.tsv) and [CPU sample](cpu.tsv) are the
respective `observations.tsv` outputs. CPU recording began at round 3 of
HTML in the primary series. The summary gives the number of available
observations in `cpu_n`. A dash means unavailable.

To reproduce the [repeat without overlapping local checks](recheck.tsv),
leave formatting, analysis and other work idle during these commands.

```sh
export HYBRID_OUT=build/123/recheck
locked dart bench/hybrid/run.dart provided 5 history
locked dart bench/hybrid/run.dart editor 5 html
dart bench/hybrid/report.dart provided editor
unset HYBRID_OUT
```
