#!/bin/bash
set -eu
out=build/cache79
mkdir -p "$out"/{.dart_tool,lib/src}
cp .dart_tool/package_config.json "$out/.dart_tool/"
cp lib/src/*.dart "$out/lib/src/"
cp bin/affected_tests.dart "$out/"
sed -i '' 's/final graphs = await _buildGraphs(packages);/final clock = Stopwatch()..start(); final graphs = await _buildGraphs(packages); stderr.writeln("graph ${clock.elapsedMicroseconds} ${ProcessInfo.maxRss}");/' "$out/lib/src/plan.dart"
dart compile exe "$out/affected_tests.dart" -o "$out/fresh"
sed -i '' 's/_buildGraphs(List<LocalPackage> packages)/_buildGraphs(List<LocalPackage> packages, Map<String, List<String?>> directives)/; /final directives = <String, List<String?>>{};/d' "$out/lib/src/plan.dart"
sed -i '' 's/final graphs = await _buildGraphs(packages);/final graphs = await cached(packages.single, (parsed) => _buildGraphs(packages, parsed));/' "$out/lib/src/plan.dart"
cat bench/cache/imports.inc "$out/lib/src/source_graph.dart" bench/cache/cache.inc > "$out/source_graph.dart"
mv "$out/source_graph.dart" "$out/lib/src/"
dart compile exe "$out/affected_tests.dart" -o "$out/reuse"
