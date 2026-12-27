# Paired test ordering samples

[Decision and replay commands](README.md). The run used
[selector 69e80fc](https://github.com/salasebas/affected_tests/tree/69e80fce0240465336b62265a3d80c3ccc41910b),
[the pinned projects](../project.dart) and [their locks](../locks),
Flutter 3.50.4, Dart 3.14.4 and macOS 26.7.3 on arm64 with 18 logical CPUs.
The one-minute load average was 2.24 before setup and reached 12.10
during the experiment. The Dart comparisons overlapped editor training.
Treat small differences within the spread as inconclusive.

## What ran

Each Dart edit selected 21 of 22 files. Starting with empty history,
each edit used the previous edit's failing files. Each edit started from
the clean source. The first two dropped the string `a` in `whereNotNull`,
first on line 69, then on a new line. Both failed the same two tests.
Discarding the aggregate failed 14 tests. Adding braces to line 69
passed with stale aggregate failures in the history.

The clean editor run loaded all 196 files. Only 195 had test outcomes.
[The remaining file](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/service/toolbar_service_test.dart)
has every test commented out. Flutter exited 79 when asked to run it
alone. A second clean run confirmed that the 195 completed reports
covered every file with outcomes. Training now uses that set. Selection
still sees all 196 files.

The toolbar defect alone selects one file. To give ordering room to
help, the same edit also changed `pump()` to `pump(Duration.zero)` in
the shared test helper. The resulting plan had nine files. A prior
selected run supplied the failing file for the retry. Only the toolbar
widget test hit the changed icon line in training. Both priority rules
therefore requested the same order.

The JSON reporter put the late Dart failure at file 19 by first
non-loading test start, or first with priority. The indirect failure
started second or first. The toolbar failure started eighth in the
current order, third or fourth with history and fourth with coverage.
The two priority orders took longer to finish in every editor round.

## Times in milliseconds

Each row gives the median [minimum, maximum]. First means time to
the first failure. A dash means all tests passed.

| Edit | Order | First | Total |
| --- | --- | ---: | ---: |
| late | current | 1205 [1172, 1301] | 1255 [1205, 1351] |
| late | previous | 1185 [1149, 1273] | 1234 [1195, 1328] |
| late | coverage | 595 [589, 642] | 1255 [1210, 1342] |
| insert | current | 1217 [1155, 1295] | 1270 [1206, 1342] |
| insert | previous | 594 [587, 654] | 1234 [1196, 1290] |
| insert | coverage | 1179 [1161, 1248] | 1228 [1211, 1300] |
| discard_aggregate | current | 646 [638, 752] | 1208 [1165, 1363] |
| discard_aggregate | previous | 656 [644, 827] | 1259 [1197, 1434] |
| discard_aggregate | coverage | 639 [630, 669] | 1249 [1198, 1325] |
| pass | current | - | 1346 [1186, 1816] |
| pass | previous | - | 1316 [1166, 2211] |
| pass | coverage | - | 1217 [1184, 1830] |
| toolbar | current | 3640 [3537, 3911] | 4030 [3880, 4254] |
| toolbar | previous | 2623 [2441, 2715] | 4423 [4285, 4652] |
| toolbar | coverage | 2533 [2478, 2613] | 4343 [4204, 4433] |

Each pair gives first and total in the same round. The first order
rotates through current, previous and coverage. Savings are the median
of within-round differences. They can differ from subtracting medians.

| Edit | Order | 1 | 2 | 3 | 4 | 5 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| late | current | 1300/1336 | 1301/1351 | 1205/1255 | 1183/1230 | 1172/1205 |
| late | previous | 1187/1234 | 1273/1328 | 1185/1237 | 1149/1195 | 1182/1233 |
| late | coverage | 589/1231 | 613/1255 | 642/1342 | 595/1287 | 595/1210 |
| insert | current | 1204/1251 | 1217/1270 | 1245/1291 | 1155/1206 | 1295/1342 |
| insert | previous | 594/1234 | 587/1246 | 603/1196 | 654/1290 | 593/1205 |
| insert | coverage | 1161/1211 | 1248/1300 | 1172/1213 | 1179/1228 | 1183/1236 |
| discard_aggregate | current | 711/1352 | 752/1363 | 643/1208 | 646/1198 | 638/1165 |
| discard_aggregate | previous | 827/1434 | 697/1306 | 649/1248 | 644/1259 | 656/1197 |
| discard_aggregate | coverage | 643/1280 | 639/1249 | 669/1325 | 636/1235 | 630/1198 |
| pass | current | -/1186 | -/1199 | -/1392 | -/1346 | -/1816 |
| pass | previous | -/1184 | -/1166 | -/1409 | -/1316 | -/2211 |
| pass | coverage | -/1188 | -/1184 | -/1217 | -/1522 | -/1830 |
| toolbar | current | 3697/4123 | 3911/4254 | 3622/3880 | 3537/4030 | 3640/3925 |
| toolbar | previous | 2623/4652 | 2670/4491 | 2441/4285 | 2483/4419 | 2715/4423 |
| toolbar | coverage | 2543/4433 | 2533/4320 | 2517/4204 | 2613/4343 | 2478/4390 |

## What it costs to refresh

The Dart map took 4,341 bytes, down from 128,942 bytes of raw reports.
Rebuilding it as part of an existing full run added a paired median
of 614 ms [485, 958]. The five pairs below alternate which ran first.
Times include test execution. The last column adds parsing and the JSON write.

| Round | Clean ms | With coverage ms | With saved map ms |
| --- | ---: | ---: | ---: |
| 1 | 1733 | 2210 | 2218 |
| 2 | 1537 | 2354 | 2358 |
| 3 | 1729 | 2329 | 2332 |
| 4 | 1304 | 2259 | 2262 |
| 5 | 1271 | 1883 | 1885 |

The medians were 1,537 ms [1,271, 1,733] without coverage and
2,262 ms [1,885, 2,358] with the saved map. One earlier training
attempt stopped on a load error in `async_map_sample_test.dart`.
Five diagnostic repeats passed. The table uses a new complete run.

Reading the map, decoding it and ordering the plan took a median of 155
microseconds [126, 1259] across 20 Dart coverage runs. That is less
than 0.02% of the median total for any Dart row. In a separate profile
the Dart VM reached 226% CPU and the runner took 1.80 s wall time.
The four workers can only advance work that was waiting to start.

### Editor

One clean run took 50,944 ms. The 195 isolated invocations took
676,419 ms including LCOV parsing, a median of 3,343 ms per file
[1,733, 6,977]. The sum excludes the empty file attempt and the
second clean run. This is a single rebuild on a shared machine.
It measures repeated Flutter launches with isolated outputs.

The 32,874,838 raw bytes became 2,247,651 bytes of JSON. After the
empty file stopped the first attempt, I rebuilt the map from the
verified outputs. Reading and parsing them took 305 ms. Encoding and
writing the map took 16 ms. The collection time above already includes
the first parse. A refresh in place of a clean run would cost about
626 s extra under these conditions.

Reading the map and ordering the nine files took a median of
8.926 ms [8.592, 9.774], about 0.2% of the median coverage run.
The repeated process starts dominate collection. One separate
single-file profile spent 6.04 s loading the suite in a 9.08 s cold
invocation. The paired runs used warm build outputs.
