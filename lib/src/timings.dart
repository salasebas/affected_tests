import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

Map<String, double>? readTimings(String report, String root) {
  final suites = <int, String>{};
  final active = <int, ({int suite, int time, bool loading})>{};
  final intervals = <int, List<(int, int)>>{};
  final visible = <int>{};
  var started = false;
  var completed = false;
  try {
    for (final line in const LineSplitter().convert(report)) {
      if (completed) return null;
      final event = jsonDecode(line);
      if (event is! Map<String, dynamic>) return null;
      switch (event['type']) {
        case 'start':
          if (started ||
              !(event['protocolVersion'] as String).startsWith('0.1.')) {
            return null;
          }
          started = true;
        case 'suite':
          final suite = event['suite'] as Map<String, dynamic>;
          final path = suite['path'];
          if (path is! String) return null;
          final uri = Uri.parse(path);
          final local = uri.scheme == 'file' ? uri.toFilePath() : path;
          final absolute = p.normalize(
            p.isAbsolute(local) ? local : p.join(root, local),
          );
          if (!p.isWithin(root, absolute)) return null;
          suites[suite['id'] as int] = p
              .relative(absolute, from: root)
              .split(p.separator)
              .join('/');
        case 'testStart':
          final test = event['test'] as Map<String, dynamic>;
          final id = test['id'] as int;
          if (active.containsKey(id)) return null;
          active[id] = (
            suite: test['suiteID'] as int,
            time: event['time'] as int,
            loading: (test['groupIDs'] as List).isEmpty,
          );
        case 'testDone':
          final test = active.remove(event['testID']);
          if (test == null ||
              !suites.containsKey(test.suite) ||
              event['result'] != 'success') {
            return null;
          }
          final end = event['time'] as int;
          if (end < test.time) return null;
          if (!test.loading && event['skipped'] == false) {
            (intervals[test.suite] ??= []).add((test.time, end));
            if (event['hidden'] == false) visible.add(test.suite);
          }
        case 'error':
          return null;
        case 'done':
          if (event['success'] != true || active.isNotEmpty) return null;
          completed = true;
      }
    }
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
  if (!started || !completed) return null;
  final result = <String, double>{};
  for (final suite in visible) {
    final spans = intervals[suite]!..sort((a, b) => a.$1.compareTo(b.$1));
    var end = 0;
    var duration = 0;
    for (final span in spans) {
      duration += math.max(0, span.$2 - math.max(end, span.$1));
      end = math.max(end, span.$2);
    }
    final file = suites[suite]!;
    result[file] = (result[file] ?? 0) + duration;
  }
  return result;
}

class TimingHistory {
  TimingHistory(this.file, this.environment);

  final File file;
  final String environment;
  final entries = <String, Object?>{};

  Future<Map<String, double>> load() async {
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is! Map ||
          data['version'] != 1 ||
          data['environment'] != environment ||
          data['files'] is! Map) {
        return {};
      }
      final now = DateTime.now().toUtc();
      final result = <String, double>{};
      for (final entry in (data['files'] as Map).entries) {
        if (entry.key is! String || entry.value is! Map) continue;
        final record = entry.value as Map;
        final date = DateTime.tryParse('${record['observed_at']}');
        final ms = record['duration_ms'];
        if (date == null ||
            date.isAfter(now) ||
            now.difference(date) > const Duration(days: 30) ||
            ms is! num ||
            !ms.isFinite ||
            ms < 0) {
          continue;
        }
        entries[entry.key as String] = record;
        result[entry.key as String] = ms.toDouble();
      }
      return result;
    } on FileSystemException {
      return {};
    } on FormatException {
      return {};
    }
  }

  Future<void> save(Map<String, double> timings) async {
    final now = DateTime.now().toUtc().toIso8601String();
    for (final entry in timings.entries) {
      entries[entry.key] = {'duration_ms': entry.value, 'observed_at': now};
    }
    await file.parent.create(recursive: true);
    final temp = await file.parent.createTemp('.affected_tests_timings_');
    try {
      final output = File(p.join(temp.path, 'timings.json'));
      await output.writeAsString(
        jsonEncode({
          'version': 1,
          'environment': environment,
          'files': entries,
        }),
        flush: true,
      );
      await output.rename(file.path);
    } finally {
      await temp.delete(recursive: true);
    }
  }
}
