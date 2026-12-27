# Keep the current test order

Coverage needed two late Dart failures or about 540 AppFlowy toolbar
failures to repay one map refresh. On retries, it had no clear advantage
over running previous failures first. [All 75 runs](samples.md) kept
every selected file and matched the full suite's failures.

[Build the selector](../README.md#on-demand), then run from the repo root.

```sh
for project in stream_transform appflowy_editor; do
	dart run bench/ordering/train.dart "$project" || exit 1
	dart run bench/ordering/run.dart "$project" || exit 1
done
```
