# Test ordering results

We [ran five rounds](README.md) with four workers, measuring time to the first
failure and total runtime. Each cell shows both medians in milliseconds.
A dash means all tests passed.

| Edit | Current order | Previous failures first | Coverage first |
| --- | ---: | ---: | ---: |
| Dart, late failure | 1205 / 1255 | 1185 / 1234 | 595 / 1255 |
| Dart, same failure on a new line | 1217 / 1270 | 594 / 1234 | 1179 / 1228 |
| Dart, indirect failure | 646 / 1208 | 656 / 1259 | 639 / 1249 |
| Dart, passing edit | - / 1346 | - / 1316 | - / 1217 |
| AppFlowy, toolbar retry | 3640 / 4030 | 2623 / 4423 | 2533 / 4343 |

The failing Dart file started 19th in the current order and first with
coverage. Only failure history helped on the new line. The indirect failure
already ran in the first four files. On the toolbar retry, both rules
prioritized the same file and took longer to finish in every round.

## Cost of coverage

| Project | Extra refresh time | Map size | Read and reorder | Time saved to first failure |
| --- | ---: | ---: | ---: | ---: |
| Dart | 614 ms | 4.3 KB | 155 µs | 588 ms |
| AppFlowy | 626 s | 2.25 MB | 8.93 ms | 1.15 s |

Savings compare the late Dart failure and toolbar retry with the current
order. We took the median of the five paired differences.
The AppFlowy refresh estimate comes from one rebuild. Running 195 files
separately took 676.4 s, compared with 50.9 s for a clean suite.
[One file had no tests](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/service/toolbar_service_test.dart).

<details>
<summary>Paired measurements in milliseconds</summary>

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

Dart refresh pairs, clean run / run with saved map, were
1733/2218, 1537/2358, 1729/2332, 1304/2262, and 1271/1885.

[Selector 69e80fc](https://github.com/salasebas/affected_tests/tree/69e80fce0240465336b62265a3d80c3ccc41910b)
selected 21 of 22 Dart files and 9 of 196 AppFlowy files. The toolbar
edit included a shared test helper to give ordering room to help.
Dart runs overlapped AppFlowy training on the same Mac with
Flutter 3.50.4 and Dart 3.14.4.

</details>
