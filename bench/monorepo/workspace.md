# When a workspace sample changes

We compared [seven consecutive changes to the archived Gemini Dart samples](https://github.com/google-gemini/deprecated-generative-ai-dart/compare/0af0d5339c27dc64a55b20a008a20d7fa6791eb6...5494cd50f0091e977136c90efeaef9f8e773bf19)
with their first parents. All three packages resolved separately. Only
`pkgs/google_generative_ai` had a `test/` directory. With `--isolated-packages`,
five Dart-only changes skipped its 36 tests. The [text generation](https://github.com/google-gemini/deprecated-generative-ai-dart/commit/6d2a0020506ba1452db7a659cae6c70b335e83ce)
and [chat](https://github.com/google-gemini/deprecated-generative-ai-dart/commit/9d2f9ea352943b4479a8c2e48f18567ec206329c)
changes included four JPEGs. Both still ran all four test files.

| Options | Full runs | `select` (ms) | `run` (ms) | Paired `run` change (ms) |
| --- | ---: | ---: | ---: | ---: |
| Workspace | 7 → 7 | 438 → 441 | 4,191 → 4,112 | −79.554 |
| Exact ignore | 5 → 5 | 435 → 436 | 3,167 → 3,015 | −138.669 |
| Isolation | 7 → 2 | 442 → 441 | 4,235 → 1,484 | −2,735.591 |
| Both | 5 → 2 | 443 → 445 | 3,112 → 1,496 | −1,631.751 |

Each arrow compares `f62fa2b` with `89079f9`. Every command used
`--workspace`. We chose `--ignore samples/dart/bin/count_tokens.dart`
after seeing that file change twice. Neither option excluded the JPEGs.

Times are medians of five rounds. Each round sums seven wall times per
command, measured in microseconds. `run` includes planning. We subtracted
each baseline total from its paired result, then rounded the totals to
milliseconds. The last column shows the median of the five differences.
With isolation, the paired change in `select` ranged from −13.981 to
+12.890 ms, with a median of +5.072 ms. At `89079f9`, the 25 empty plans
had medians of 61.808 ms for `select` and 62.799 ms for `run`. For the ten
full plans, the medians were 62.321 ms and 582.676 ms, respectively.

In a multi-package workspace, isolation checks for the requested test
directory in each package, just as a full run does. An empty directory
still counts. The timings compare whole binaries, so they cannot isolate
the cost of that check. Only one package could run tests here.

All 84 plans matched the paths and reasons in the [results](workspace.json).
Read each commit's `before`, `parent` and `after` arrays in `variants`
order. The 28 plans at `22d0858`, the parent of `41e6d8e`, matched
`f62fa2b` exactly. We timed only `before` and `after`. All 280 timed
`select` and `run` pairs matched their plans. The [result reader](../test_results.dart)
matched all 36 cases by file, name, location and outcome in each of
200 full runs. The other 80 emitted no test events.

## Why these samples can be isolated

The [Dart](https://github.com/google-gemini/deprecated-generative-ai-dart/blob/5494cd50f0091e977136c90efeaef9f8e773bf19/samples/dart/pubspec.yaml#L20-L22)
and [Flutter](https://github.com/google-gemini/deprecated-generative-ai-dart/blob/5494cd50f0091e977136c90efeaef9f8e773bf19/samples/flutter_app/pubspec.yaml#L30-L32)
samples point to the library. Its own resolution contains neither sample.
The library's Git tree stayed identical across the whole range.
The [library workflow](https://github.com/google-gemini/deprecated-generative-ai-dart/blob/5494cd50f0091e977136c90efeaef9f8e773bf19/.github/workflows/google_generative_ai.yml)
tests the library separately. Its sources and tests import only
`dart:async`, `dart:collection`, `dart:convert` and `dart:typed_data`
from the SDK. The tests use [stubbed responses](https://github.com/google-gemini/deprecated-generative-ai-dart/blob/5494cd50f0091e977136c90efeaef9f8e773bf19/pkgs/google_generative_ai/test/utils/stub_client.dart)
and [mock HTTP clients](https://github.com/google-gemini/deprecated-generative-ai-dart/blob/5494cd50f0091e977136c90efeaef9f8e773bf19/pkgs/google_generative_ai/test/http_api_client_test.dart).
We copied just the resolved library outside the checkout. With both
samples absent and a minimal environment, `dart test -r json` passed
the same 36 cases. Keep isolation off if tests, generators or subprocesses
can read files from either sample.

At `5494cd5` we changed [the streaming request](https://github.com/google-gemini/deprecated-generative-ai-dart/blob/5494cd50f0091e977136c90efeaef9f8e773bf19/pkgs/google_generative_ai/lib/src/client.dart#L71)
from `POST` to `PUT` alongside the sample edit. In both binaries, the
default, isolation alone and isolation with the exact ignore each kept
all four files, passed 33 tests and exited 1 with the same three
`HttpApiClient` failures. Even the `selected` plans ran all four files.
This control shows that the failure survives a sample edit. It cannot
measure savings within the library. On the clean commit, `--full-on`
for the ignored path forced all four files in all three binaries.

## Replay

Use Dart 3.14.0 from Flutter 3.50.0 with `FLUTTER_ROOT` set.
[Fetch the PR history](../README.md#replay-the-measured-revision) and
build the CLI in separate clean copies of `f62fa2b` and
`89079f912f272a0f3c4b09834f52b35407bf828d`. Check the second revision's
source IDs against `builds.after` in the results.
To test the current CLI, use your own `HEAD` for the second build.
Include `22d0858` for `select` only if that local revision is available.

```sh
dart pub get --no-example
sed '/^    dependency: /d' pubspec.lock | shasum -a 256
dart compile exe bin/affected_tests.dart -o selector
```

We reused the baseline lock with `dart pub get --offline --no-example`.
The digest above (`versionsSha256`) excludes direct versus transitive
labels. All 49 dependency versions matched. Set `cli` to an absolute
selector path. Compare the three sample repository locks against
`packages` before timing. Fresh resolutions can differ.

```sh
set -e
gh repo clone google-gemini/deprecated-generative-ai-dart samples-replay
cd samples-replay
git checkout -q --detach 5494cd50f0091e977136c90efeaef9f8e773bf19
for dir in pkgs/google_generative_ai samples/dart samples/flutter_app; do
  (cd "$dir" && dart pub get --no-example)
  shasum -a 256 "$dir/pubspec.lock"
done
for head in $(git rev-list --reverse --first-parent HEAD~7..HEAD); do
  git checkout -q --detach "$head"
  test -z "$(git status --porcelain)"
  "$cli" select --base 'HEAD^' --workspace --isolated-packages
  "$cli" run --base 'HEAD^' --workspace --isolated-packages -- dart test -r json
done
```

The loop shows isolation alone. For five measured rounds, use the four
options in table order, baseline then candidate for each. Warm up once
at `5494cd5` with the baseline workspace `run`.
For each commit, time all eight `select` calls first, then the eight
`run` calls in the same order. Reverse the order whenever the sum of
the round and commit numbers is odd. Exclude builds, resolution, Git
and the controls below from the timers.

At the final commit, run `dart test -r json` in a copy of the resolved
library outside the checkout with neither sample present. In the
disposable checkout, check the override first, then inject the fault.

```sh
file=samples/dart/bin/count_tokens.dart
"$cli" select --workspace --base 'HEAD^' --isolated-packages --ignore "$file" --full-on "$file"
perl -pi -e 's/POST/PUT/ if $. == 71' pkgs/google_generative_ai/lib/src/client.dart
code=0
"$cli" run --workspace --base 'HEAD^' --isolated-packages --ignore "$file" \
  -- dart test -r json || code=$?
test "$code" -eq 1
```

Repeat the `run` check with isolation alone and with neither option.
Check that each `run` exits 1 with the names in `controls.mutation`.
