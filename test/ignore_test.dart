import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  Future<ProcessResult> select(List<String> patterns) => repo.call([
    'select',
    '--base',
    'baseline',
    for (final pattern in patterns) ...['--ignore', pattern],
  ]);
  Future<Map<String, dynamic>> plan(List<String> patterns) async {
    final result = await select(patterns);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  }

  test('ignored documents leave the Dart selection in place', () async {
    await repo.write('lib/leaf.dart', 'int value = 2;');
    await repo.write('README.md', 'changed');
    await repo.write('docs/guide.md', 'changed');
    await repo.write('apps/api/main.go', 'package main');
    final full = await repo.plan();
    expect(full['mode'], 'full');
    expect(full['ignored_files'], isEmpty);
    expect((await plan(['**.md']))['mode'], 'full');
    for (final pattern in ['{README,docs/*}.md', '**/*.md']) {
      expect((await plan([pattern]))['ignored_files'], [
        'README.md',
        'docs/guide.md',
      ], reason: pattern);
    }

    final selected = await plan(['**.md', 'apps/{api,web}/**']);
    expect(selected['mode'], 'selected');
    expect(selected['tests'], ['test/leaf_test.dart']);
    expect(selected['changed_files'], [
      'README.md',
      'apps/api/main.go',
      'docs/guide.md',
      'lib/leaf.dart',
    ]);
    expect(selected['ignored_files'], [
      'README.md',
      'apps/api/main.go',
      'docs/guide.md',
    ]);
  });

  test('--full-on wins when a path matches both options', () async {
    await repo.write('docs/guide.md', 'changed');
    final result = await repo.call([
      'select',
      '--base',
      'baseline',
      '--ignore',
      '**.md',
      '--full-on',
      'docs/**',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final full = jsonDecode(result.stdout as String) as Map;
    expect(full['mode'], 'full');
    expect(full['reason'], "docs/guide.md matches --full-on 'docs/**'.");
    expect(full['ignored_files'], ['docs/guide.md']);
  });

  test('a run with only ignored changes launches nothing', () async {
    await repo.write('README.md', 'changed');
    final result = await repo.call([
      'run',
      '--base',
      'baseline',
      '--ignore',
      '**.md',
      '--',
      Platform.resolvedExecutable,
      '--version',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, isEmpty);
    final selected = jsonDecode(result.stderr as String) as Map;
    expect(selected['mode'], 'selected');
    expect(selected['tests'], isEmpty);
    expect(selected['reason'], contains('Every changed file is ignored'));
  });

  test(
    'deletions and renames are ignored only when every side matches',
    () async {
      await repo.write('docs/old.md', 'a document long enough to be a rename');
      await repo.write('docs/gone.md', 'removed');
      await repo.commit();
      await repo.git(['tag', '-f', 'baseline']);
      await repo.git(['rm', '-q', 'docs/gone.md']);
      expect((await plan([]))['mode'], 'full');
      expect((await plan(['docs/**']))['mode'], 'selected');

      await repo.git(['reset', '-q', '--hard', 'baseline']);
      await repo.git(['mv', 'docs/old.md', 'docs/new.md']);
      for (final pattern in ['docs/old.md', 'docs/new.md']) {
        final oneSide = await plan([pattern]);
        expect(oneSide['mode'], 'full', reason: pattern);
        expect(oneSide['ignored_files'], [pattern]);
      }
      final both = await plan(['docs/**']);
      expect(both['mode'], 'selected');
      expect(both['ignored_files'], ['docs/new.md', 'docs/old.md']);
    },
  );

  test('patterns match repository paths, not the checkout location', () async {
    await repo.write('README.md', 'changed');
    final checkout = p.basename(repo.path);
    expect((await plan(['**/$checkout/**']))['mode'], 'full');
  });

  test('--ignore skips every file it names, even sources', () async {
    await repo.write('lib/leaf.dart', 'int value = 2;');
    await repo.write('pubspec.yaml', 'name: fixture # changed\n');
    final skipped = await plan(['lib/**', 'pubspec.yaml']);
    expect(skipped['mode'], 'selected');
    expect(skipped['tests'], isEmpty);
    expect(skipped['ignored_files'], ['lib/leaf.dart', 'pubspec.yaml']);
  });
}
