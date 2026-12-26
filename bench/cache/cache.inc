Future<List<SourceGraph>> cached(
  LocalPackage package,
  Future<List<SourceGraph>> Function(Map<String, List<String?>> parsed) rebuild,
) async {
  final directory = '${package.root}/.dart_tool';
  final cache = File('$directory/graph79');
  final clock = Stopwatch()..start();
  Map? data;
  if (cache.existsSync()) {
    final bytes = cache.readAsBytesSync();
    if (bytes.length >= 32 &&
        sha256.convert(bytes.sublist(32)).toString() ==
            Digest(bytes.sublist(0, 32)).toString()) {
      data = jsonDecode(utf8.decode(bytes.sublist(32))) as Map;
    }
  }
  final read = clock.elapsedMicroseconds;
  final config = [
    for (final name in ['package_config.json', 'package_graph.json'])
      sha256.convert(File('$directory/$name').readAsBytesSync()).toString(),
  ].join();
  final stamps = {
    for (final path in package.sources)
      path: stamp(path),
  };
  final old = data?['stamps'] as Map?;
  final edited = <String, List<String?>>{};
  var hit = data?['config'] == config &&
      old!.length == stamps.length &&
      stamps.keys.every(old.containsKey);
  if (hit) {
    await readDirectives(edited, [
      for (final path in stamps.keys)
        if (old![path] != stamps[path]) path,
    ]);
    hit = edited.entries.every(
      (e) => jsonEncode(e.value) == jsonEncode(data!['imports'][e.key]),
    );
  }
  final validate = clock.elapsedMicroseconds - read;
  late final SourceGraph graph;
  final parsed = <String, List<String?>>{};
  if (hit) {
    graph = SourceGraph().._tests.addAll(package.tests);
    final paths = (data!['paths'] as List).cast<String>();
    final edges = data['edges'] as List;
    for (final (i, path) in paths.indexed) {
      graph._dependents[path] = {
        for (final index in edges[i] as List) paths[index as int],
      };
    }
  } else {
    graph = (await rebuild(parsed)).single;
  }
  final build = clock.elapsedMicroseconds - read - validate;
  if (!hit && graph.problem == null) {
    final paths = graph._dependents.keys.toList();
    final ids = {for (final (i, path) in paths.indexed) path: i};
    data = {
      'config': config,
      'paths': paths,
      'edges': [
        for (final edge in graph._dependents.values)
          [for (final dependent in edge) ids[dependent]!],
      ],
      'imports': parsed,
    };
  }
  if ((!hit || edited.isNotEmpty) && graph.problem == null) {
    data!['stamps'] = stamps;
    final bytes = utf8.encode(jsonEncode(data));
    File('${cache.path}.tmp')
      ..writeAsBytesSync([...sha256.convert(bytes).bytes, ...bytes], flush: true)
      ..renameSync(cache.path);
  }
  final write = clock.elapsedMicroseconds - read - validate - build;
  stderr.writeln('cache $hit $read $validate $build $write');
  return [graph];
}

String stamp(String path) {
  final info = FileStat.statSync(path);
  return '${info.size}:${info.modified.microsecondsSinceEpoch}:${info.changed.microsecondsSinceEpoch}';
}
