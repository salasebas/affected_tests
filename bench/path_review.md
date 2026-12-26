# Which tests read `PathExtensions.next`?

[The review](path_review.tsv) covers the 181 files with a route to
[the getter](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/document/path.dart#L67-L77)
at the [pinned AppFlowy Editor revision](https://github.com/AppFlowy-IO/appflowy-editor/tree/01eccc6ee36bd07698bd80915289fe7070478cd2).
[The other 15](path_unrelated.txt) have no import or export route.

| Independent `classification` | Files | Evidence for these fixtures |
| --- | ---: | --- |
| `required` | 10 | Changing `last + 1` to `last + 2` caused [15 failures](path_failures.json). |
| `reaches` | 10 | These tests reach the getter and pass the increment change. |
| `uncertain` | 1 | Shift+Down can read the getter when layout finds no new caret position. |
| `unrelated` | 160 | The operations, arguments and callbacks avoid the getter. |

* `throw` records a separate check with `throw StateError('next');` as the
  getter body. The 21 files marked `yes` include Shift+Down and account
  for 47 failures. A dash means no observed failure. Passing alone cannot
  establish independence.
* `selected` fixes the [benchmark](run.dart) expectation for this implementation
  with `--check-extensions`. For both edits the exact set is the 104 files
  marked `yes`. It includes 83 classified as unrelated. A dash means omit.

## Why 75 files dropped out

The [filter at f62fa2b](https://github.com/salasebas/affected_tests/blob/f62fa2b5c738ce3552f3dd42d05134832f159381/lib/src/extension_impact.dart#L132-L202)
kept 179 of 181 files. Of the 75 with a match and `selected = -`, 14 have
no resolved reference path to a production file that reads the getter.
The rest cover codecs (27), state or commands (21), data or callbacks (11)
and widgets (2). The selector now follows resolved extension members.

* In `test/legacy/flowy_editor_test.dart`, the old match `<@73` opens `<int>`.
  `PathExtensions.equals` compares lists without calling `next`.
* The [attribute test](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/editor/command/text_commands_test.dart#L9-L11)
  calls `TextTransforms.getDeltaAttributesInSelectionStart`. Only
  [`insertNewLine`](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor/command/text_commands.dart#L13-L33)
  in that extension reads the getter. A real call between members still
  counts. [`replaceTexts`](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/core/transform/transaction.dart#L435-L441)
  calls `replaceTextsWithLessNodes`, which advances the path at line 631.
* [`EditorState` declares an empty list](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor_state.dart#L239-L240).
  For 37 exclusions, grouping methods of an extension would link unrelated
  calls to a reader. Counting the variable's type argument would also link
  `EditorState` to the `SelectionMenuItem` insertion callback. Declaring an
  empty list never runs that callback.

## Why 83 extras remain

The 83 unrelated files marked `yes` cover 61 widget fixtures, 21 files
whose inputs avoid a branch and one logging test. Count the first applicable
row per file. All 19 with `dart:io` also have a route through declarations.

| Files | Retention rule or first unnecessary step |
| ---: | --- |
| 19 | A direct `dart:io` import keeps the file. `copy_command_test.dart:2` imports it for platform keys. Deletion stays in one paragraph. |
| 13 | Constructing `AppFlowyEditor` brings in [the default shortcuts](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor/editor_component/service/editor.dart#L53). Registering `insertNewLineAfterHeading` does not dispatch Enter. |
| 1 | `slash_handler_test.dart:30` reads `item.name`. Grouping the class members also reaches the [insertion callback](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor/selection_menu/selection_menu_widget.dart#L81-L97). The test taps outside. |
| 9 | [`MockIMEInput.typeText` and `insertText`](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/new/infra/testable_editor.dart#L321-L365) share a class with `replaceText`. When replacement calls `deleteSelection`, the flat paragraphs have no children to transfer. |
| 38 | Grouping [`TestableEditor` members](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/test/new/infra/testable_editor.dart#L31-L46) connects setup to `_ime`, `replaceText` and `deleteSelection`. `log_test.dart:16` only configures logging. |
| 3 | `insertNewLineInType` returns before splitting an empty item. `onDelete` returns before Backspace. The [nested deletion](https://github.com/AppFlowy-IO/appflowy-editor/blob/01eccc6ee36bd07698bd80915289fe7070478cd2/lib/src/editor/command/selection_commands.dart#L142-L151) uses a child path. |

## Recheck the sets

In a disposable checkout of the pinned editor, apply one edit at a time.
Set `BASELINE` and `CURRENT` to absolute paths to the CLI built at
`f62fa2b` and this revision respectively. Set `REVIEW` to the absolute
path of the TSV. Run in Bash from the editor root.

```bash
"$BASELINE" select --base HEAD --explain
"$BASELINE" select --base HEAD --explain --check-extensions
"$CURRENT" select --base HEAD --explain --check-extensions |
  jq -er 'select(.mode == "selected") | .packages[0].tests[]' |
  LC_ALL=C sort |
  diff -u <(awk -F '\t' '$8 == "yes" {print $1}' "$REVIEW") -
```

Read the [plain chain](https://github.com/salasebas/affected_tests/blob/f62fa2b5c738ce3552f3dd42d05134832f159381/lib/src/plan.dart#L71-L87)
backwards. `first_edge` locates the directive closest to the getter. For an
unrelated file, inferring a getter call from that import or export is the
first unnecessary step. The CLI prints file chains only. `filter_match`
records the first baseline `token@line`, a `dart:io` import or a dash for
a dropped file.

Follow the calls in `evidence` to check the `reason`. In either location
field, `test:13,24` means lines 13 and 24 of `file`. Paths beginning with
`test/` point to helpers. Other paths start at `lib/src/`.
