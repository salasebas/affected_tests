import 'dart:collection';

import '../project.dart';
import '../replay.dart';

Future<String> patchFor(Replay project) => run('git', [
  'diff',
  '--relative',
  '--no-renames',
  '--unified=0',
  project.revision,
  '--',
  '.',
], project.root);

({
  Set<String> line,
  Set<String> witnesses,
  Set<String> file,
  Set<String> block,
  Set<String> changed,
  bool uncovered,
  String? unsupported,
})
owners(Set<String> plan, Map<String, dynamic> hits, String diff) {
  final line = <String>{};
  final witnesses = <String>{};
  final file = <String>{};
  final neighbors = <String>{};
  final changed = <String>{};
  var uncovered = false;
  String? unsupported;
  final header = RegExp(r'^\+\+\+ b/(.+)$', multiLine: true);
  final hunk = RegExp(r'^@@ -(\d+)(?:,(\d+))? ', multiLine: true);
  for (final patch
      in diff.split(RegExp(r'^diff --git ', multiLine: true)).skip(1)) {
    final path = header.firstMatch(patch)?[1];
    if (path != null && plan.contains(path)) {
      changed.add(path);
      continue;
    }
    if (path == null || !path.startsWith('lib/') || !path.endsWith('.dart')) {
      unsupported = path == null ? 'deleted' : 'other input';
      continue;
    }

    final byLine = SplayTreeMap<int, Set<String>>();
    for (final test in plan) {
      final sources = hits[test] as Map<String, dynamic>?;
      final lines = sources?[path] as List<dynamic>?;
      if (lines == null || lines.isEmpty) continue;
      file.add(test);
      for (final n in lines.cast<int>()) {
        (byLine[n] ??= <String>{}).add(test);
      }
    }
    for (final match in hunk.allMatches(patch)) {
      final count = int.parse(match[2] ?? '1');
      final start = int.parse(match[1]!) + (count == 0 ? 1 : 0);
      final end = start + count;
      var covered = false;
      for (var n = start; n < end; n++) {
        if (byLine[n] case final tests?) {
          line.addAll(tests);
          witnesses.add(tests.first);
          covered = true;
        }
      }
      if (!covered) uncovered = true;
      neighbors.addAll(byLine[byLine.lastKeyBefore(start)] ?? const {});
      neighbors.addAll(byLine[byLine.firstKeyAfter(end - 1)] ?? const {});
    }
  }
  return (
    line: line,
    witnesses: witnesses,
    file: file,
    block: {...line, ...neighbors},
    changed: changed,
    uncovered: uncovered,
    unsupported: unsupported,
  );
}
