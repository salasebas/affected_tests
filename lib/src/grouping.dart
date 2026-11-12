import 'dart:math' as math;

List<List<String>> balanceTests(
  List<String> tests,
  Map<String, double> timings,
  int shards,
) {
  if (shards < 1) throw ArgumentError.value(shards, 'shards');
  if (tests.isEmpty) return [];
  final known = [
    for (final file in tests)
      if (timings.containsKey(file)) timings[file]!,
  ]..sort();
  final middle = known.length ~/ 2;
  final fallback = known.isEmpty
      ? 1.0
      : math.max(
          1.0,
          known.length.isOdd
              ? known[middle]
              : (known[middle - 1] + known[middle]) / 2,
        );
  double cost(String file) => timings[file] ?? fallback;
  final ordered = tests.toList()
    ..sort((a, b) {
      final order = cost(b).compareTo(cost(a));
      return order == 0 ? a.compareTo(b) : order;
    });
  final groups = List.generate(
    math.min(shards, tests.length),
    (_) => <String>[],
  );
  final loads = List.filled(groups.length, 0.0);
  for (final file in ordered) {
    var lightest = 0;
    for (var i = 1; i < groups.length; i++) {
      if (loads[i] < loads[lightest] ||
          (loads[i] == loads[lightest] &&
              groups[i].length < groups[lightest].length)) {
        lightest = i;
      }
    }
    groups[lightest].add(file);
    loads[lightest] += cost(file);
  }
  return groups;
}
