# Replay coverage predictions

This macOS experiment for [#107](https://github.com/salasebas/affected_tests/issues/107)
uses the compiled CLI, four workers, the pinned projects and the existing
[JSON report checks](../test_results.dart). It runs third-party code.
Use a disposable checkout with the [benchmark SDK](../README.md).
Keep the SDK, Pub cache and temporary directories local to this checkout.
See [results and decision](results.md) for the measured trade-offs.

## Prepare the bases

Run from the repository root with `FLUTTER_ROOT` pointing to a local copy
of Flutter 3.50.4 with Dart 3.14.4. The HTTP lock comes from the earlier
[pilot](https://github.com/salasebas/affected_tests/tree/9fca72a2f3d4400978e468dd69613b8626220c68/bench/crystalball/locks).
The [saved locks](locks) pin both HTTP cases and the three Flutter Bloc
parents. The streams and editor cases reuse the [benchmark locks](../locks).
Pub [checks the lock](https://dart.dev/tools/pub/cmd/pub-get#--enforce-lockfile)
before training. The build and Thunder cases use the existing benchmark setup.

```sh
export PATH="$FLUTTER_ROOT/bin/cache/dart-sdk/bin:$FLUTTER_ROOT/bin:$PATH"
export PUB_CACHE="$PWD/build/107/pub" TMPDIR="$PWD/build/107/tmp"
export CI=true FLUTTER_SUPPRESS_ANALYTICS=true DART_SUPPRESS_ANALYTICS=true
mkdir -p build/107/maps "$PUB_CACHE" "$TMPDIR"
dart pub get
dart compile exe bin/affected_tests.dart -o build/selector
dart bench/prediction/prepare.dart
```

This builds the current selector. To compare with the exact selector
in [the recorded runs](observations.tsv), compile it at
`e2b18be4b9445c13816a2b2bf9346f24ff406fa7` in a separate checkout
with the same SDK and copy the executable to `build/selector`.

The optional `build/107/maps/editor.json` is the exact #94 artifact.
With it, the driver checks the pinned inputs and samples five rows against
fresh isolated coverage. Without it, the driver runs all active files
separately. An optional `build/107/maps/streams.json` is only a comparison
input. The driver always trains the Dart maps on the clean parent first.

## Run a study

Start with a fresh output directory for a new study. Each invocation adds
observations to the project's JSON Lines file. A failed comparison aborts
that case before recording it. Run the driver in a shell with the project's
benchmark lock when sharing the machine. The following commands reproduce
the cases and order indices. Run each block serially.

```sh
for project in streams http conditional chunked cancel build thunder \
  bloc-selector bloc-docs bloc-listener; do
  dart bench/prediction/run.dart "$project" || exit 1
done
dart bench/prediction/run.dart editor 1 'next path' || exit 1
REUSE=1 dart bench/prediction/run.dart editor 1 'next throws' || exit 1
REUSE=1 ROUND=1 dart bench/prediction/run.dart editor 1 toolbar || exit 1
REUSE=1 dart bench/prediction/run.dart editor 1 history || exit 1
REUSE=1 dart bench/prediction/run.dart editor 5 html || exit 1
```

To repeat one edit against the same trusted local artifact, pass the number
of rounds and the edit name. Use `history` for a complete upstream commit.
`ROUND` sets the first order index. Odd rounds reverse the order.
`REUSE=1` requires a trusted manifest from training. A missing or stale
payload under that manifest keeps the static plan.

```sh
for edit in predicate 'missing await' passing; do
  REUSE=1 ROUND=1 dart bench/prediction/run.dart streams 4 "$edit" || exit 1
done
REUSE=1 ROUND=1 dart bench/prediction/run.dart editor 4 'next path' || exit 1
for project in cancel http chunked bloc-selector bloc-docs bloc-listener editor; do
  REUSE=1 ROUND=1 dart bench/prediction/run.dart "$project" 1 history || exit 1
done
dart bench/prediction/report.dart
```

To reproduce the separate refresh measurement, run the existing trainer
on the restored streams parent. The paired difference uses the fourth
column, which includes extraction. Compare the last output with #94
when the original is available.

```sh
dart bench/ordering/train.dart stream_transform > build/107/refresh.txt
shasum -a 256 build/ordering/streams.json build/107/maps/streams.json
```

To verify the whole imported editor map independently, use the restored
parent after all edits. The trainer checks each isolated result against
the clean suite. Compare positive hit sets per test and source, ignoring
only order and duplicate line numbers.

```sh
/usr/bin/time -l dart bench/ordering/train.dart appflowy_editor \
  > build/107/refresh-editor.txt 2> build/107/refresh-editor.time
jq -ne --slurpfile old build/107/maps/editor.json \
  --slurpfile fresh build/ordering/editor.json '
  def normalize: with_entries(.value |= with_entries(.value |= unique));
  ($old[0] | normalize) == ($fresh[0] | normalize)'
```

## Read the evidence

- `*.training.json` records clean outcomes, training or probe time and peak
  resident memory. `*.manifest.json` records the parent, environment, digest,
  active inventory, serialization, local copies and invalid map checks.
  Keep the manifest in a trusted location. A digest does not authenticate
  a manifest supplied by the same untrusted producer.
- `*.jsonl` records the files, failures, load diagnostics and timing of each
  distinct plan. Each row uses the same changed checkout for every arm.
  The driver compares test names, source locations, outcomes and counts
  for all executed files against the full suite. The first error is the first
  [reporter error](https://github.com/dart-lang/test/blob/test-v1.34.0/pkgs/test/doc/json_reporter.md#error-event)
  received by the parent, including a compilation error.
- `observations.tsv` expands aliases and validation policies. The pinned
  Dart runner emits one visible synthetic test per failed suite load.
  The raw JSONL counts those events. The table excludes them from
  `tests` and `failed` and reports them under `loads`. Count one
  change per project and edit, regardless of repetition count. A false pass
  has no useful time. `rest` contains only the second batch of tests, with
  cumulative timing from the start of prediction. The driver checks that
  both batches reproduce the static failures and inventory together.
  A shared static plan includes the measured lookup cost in the table.
  Other aliases reuse the timing of the equivalent subset.
  `start_ms` measures elapsed time to the first reporter start event.
  A dash marks rounds before we recorded it. `lookup_us` measures the
  map check and Git diff for a prediction, including fallback decisions.
- The per-file diff parser covers these tracked Git patches only. It uses
  old-side line ranges from zero-context hunks. Edited test files stay
  selected. No hits or unrelated inputs retain the static plan.
  The guarded policy also retains it if any source hunk lacks an owner.
  Missing, obsolete or incomplete artifacts never justify an empty selection.
