# One Flutter run matched the isolated map in all five rounds

Use the [single-run collector](README.md) to repeat this experiment on the
pinned AppFlowy revision. Keep it out of general CI. We chose the file order
using the same reference we checked against. Without that reference, CI
cannot tell that an otherwise successful run attributed lines to the wrong
file. Starting in alphabetical order added 135 hits across three files.

## Time and memory

Each of 15 runs loaded 196 files and passed the same 948 tests with no
failures or skips. The median time to run, check and write the per-file
map was **82.84 s**, 7.59 s more than merged coverage and 28.36 s more
than a plain suite.

| Mode | Median seconds | Range in seconds | Median peak RSS in MiB |
| --- | ---: | ---: | ---: |
| Plain | 54.479 | 52.761 to 54.805 | 1,378 |
| Merged coverage | 75.249 | 74.833 to 76.194 | 1,383 |
| Per file, including checks and gzip | 82.840 | 81.887 to 82.971 | 1,379 |

The [earlier isolated rebuild](../ordering/samples.md#cost-of-coverage)
took 676.4 s, about 8.2 times the median above. One local rebuild took
782.4 s while other experiments ran. Each rebuild launched Flutter 195
times and reused its compiler cache between files. These are single
observations under different conditions. We did not measure a paired
speedup against 195 launches.

We ran on an 18-core Apple silicon Mac with Flutter 3.50.4, Dart 3.14.4,
four workers and [AppFlowy 01eccc6](https://github.com/AppFlowy-IO/appflowy-editor/tree/01eccc6ee36bd07698bd80915289fe7070478cd2).
Setup took 1.19 s with the repository and dependencies cached. The table
excludes setup, cache removal, copying the hook, saving diagnostic logs
and comparing against the isolated map. It includes compilation from an
empty test cache. RSS is the maximum for a single process reported by
macOS `/usr/bin/time -l`. It excludes the sum across concurrent workers.
The Dart driver's separate high-water mark was 270 MiB across all rounds.

## Raw samples

Times are in milliseconds. The suite column for per-file coverage includes
the VM request and reporting each row. Checking includes parsing the JSON
report, validating outcomes and assembling the map. Writing includes JSON
encoding, gzip, disk write and rename.

| Round | Order | Plain | Merged | Per-file suite | Check | Write |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 1 | Plain, merged, per file | 54,805 | 76,194 | 82,655 | 54 | 21 |
| 2 | Merged, per file, plain | 54,756 | 75,109 | 82,771 | 51 | 18 |
| 3 | Per file, plain, merged | 53,250 | 75,249 | 82,845 | 52 | 17 |
| 4 | Plain, merged, per file | 54,479 | 75,555 | 82,902 | 52 | 17 |
| 5 | Merged, per file, plain | 52,761 | 74,833 | 81,818 | 51 | 18 |

The median interval from the reporter's teardown start to the capture
message was 600 to 615 ms per file across rounds. Four workers overlap
this work. The main cost is collecting the hits during the suite.
Writing the entire compressed map took at most 21 ms.

## Attribution and incomplete runs

All five gzip files were byte-identical. Each contained 2,247,695 bytes of
JSON in 116,984 compressed bytes. We decompressed each and checked all
235,539 test, source and line combinations against the isolated runs.
Each had zero missing and zero extra hits, plus an empty row for the file
without tests. Both `diff_test.dart` and `path_test.dart` in
`test/core/document/` kept [line 75](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/document/path.dart#L75).
The adjacent `attributes_test.dart` did not.

An earlier in-process run under load added four lines in the
[undo timer callback](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor_state.dart#L727-L733).
We kept those differences in the comparison. Timing and compilation order
both limit where these results apply.

We also changed `Path.next` in a disposable copy using the
[benchmark edit](../project.dart). Flutter returned 1 and the driver
rejected the report despite receiving hits. Interrupting Flutter with
SIGINT after the first capture returned 0 with a failed teardown. The
report check rejected that run too. Replaying a truncated report, removing
a capture, duplicating one or changing its lines also failed validation.
