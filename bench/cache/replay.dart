import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../run.dart' show editor, streams, start, run;

Future<void> main() async {
  final out = p.absolute('build/cache79');
  final results = File('$out/runs.csv').openWrite()
    ..writeln(
      'project,round,step,side,us,graph_us,rss_bytes,hit,read_us,validate_us,build_us,write_us,disk_bytes,mode,tests',
    );
  for (final project in [streams, editor]) {
    final repo = '$out/build/bench/.cache/${project.name}';
    final root = p.normalize(p.join(repo, project.package));
    final cache = File('$root/.dart_tool/graph79');
    final config = File('$root/.dart_tool/package_config.json');
    final saved = config.readAsStringSync();
    final test = File('$root/${project.test}');
    final source = File('$root/${project.source}');
    final helper = File('$root/lib/cache79.dart');
    final renamed = File('$root/test/renamed79_test.dart');
    Future<String> git(List<String> args) => run('git', args, repo);
    if ((await git(['rev-parse', 'HEAD'])).trim() != project.revision ||
        (await git(['status', '--porcelain'])).isNotEmpty) {
      throw StateError('Prepare a clean checkout of ${project.name}');
    }
    for (var round = 1; round <= 7; round++) {
      Future<void> measure(String step) async {
        String? expected;
        final order = ['fresh', 'reuse'];
        for (final side in round.isOdd ? order : order.reversed) {
          final clock = Stopwatch()..start();
          final result = await start('$out/$side', [
            'select',
            '--base',
            project.revision,
          ], root);
          final us = clock.elapsedMicroseconds;
          if (result.exitCode != 0) throw StateError('${result.stderr}');
          final output = result.stdout as String;
          expected ??= output;
          if (expected != output) {
            throw StateError('$step differs\n$expected\n$output');
          }
          final plan = jsonDecode(output) as Map<String, dynamic>;
          final lines = (result.stderr as String).trim().split('\n');
          final graph = lines.last.split(' ').skip(1);
          final metrics = side == 'fresh'
              ? ['', '', '', '', '', 0]
              : [...lines.first.split(' ').skip(1), cache.lengthSync()];
          results.writeln(
            [
              project.name,
              round,
              step,
              side,
              us,
              ...graph,
              ...metrics,
              plan['mode'],
              plan['packages'].single['tests'].length,
            ].join(','),
          );
        }
      }

      try {
        if (cache.existsSync()) cache.deleteSync();
        await measure('missing');
        await measure('unchanged');
        source.writeAsStringSync(
          source.readAsStringSync().replaceFirst(project.before, project.after),
        );
        await measure('body');
        await git(['restore', '--', p.relative(source.path, from: repo)]);
        test.writeAsStringSync('\n', mode: FileMode.append);
        await measure('leaf');
        helper.writeAsStringSync('const value = 1;\n');
        await measure('add');
        test.writeAsStringSync(
          "import 'package:${project.name}/cache79.dart';\n${test.readAsStringSync()}",
        );
        await measure('import');
        final changed = jsonDecode(saved) as Map<String, dynamic>;
        final package = (changed['packages'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .singleWhere((e) => e['name'] == project.name);
        package['packageUri'] = 'lib/src/';
        config.writeAsStringSync(jsonEncode(changed));
        await measure('resolution');
        config.writeAsStringSync(saved);
        await measure('restored');
        test.renameSync(renamed.path);
        await measure('rename');
        renamed.deleteSync();
        await measure('delete');
        helper.deleteSync();
        await git(['restore', '--', p.relative(test.path, from: repo)]);
        await git(['switch', '-C', 'previous', '${project.revision}~1']);
        await measure('switch');
        await git(['switch', '--detach', project.revision]);
        await measure('return');
        final bytes = cache.readAsBytesSync();
        bytes.last ^= 1;
        cache.writeAsBytesSync(bytes);
        await measure('corrupt');
        await measure('recovered');
      } finally {
        config.writeAsStringSync(saved);
        for (final file in [helper, renamed]) {
          if (file.existsSync()) file.deleteSync();
        }
        await git([
          'restore',
          '--',
          for (final file in [test, source]) p.relative(file.path, from: repo),
        ]);
        await git(['switch', '--detach', project.revision]);
      }
      stdout.writeln('${project.name} round $round matched');
    }
  }
  await results.close();
}
