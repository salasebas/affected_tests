import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../run.dart' hide main;

const thunder = Project(
  name: 'thunder',
  repository: 'https://github.com/thunder-app/thunder.git',
  revision: '6618c0433f6a5fe5eb7364d4ad7f857625960a19',
  package: '.',
  runner: 'flutter',
  source: 'lib/src/core/networking/instance_uri.dart',
  before: "return uri!.hasPort ? '\$host:\${uri.port}' : host;",
  after: 'return host;',
  test: 'test/src/core/networking/instance_uri_test.dart',
);

const lichess = Project(
  name: 'lichess',
  repository: 'https://github.com/lichess-org/mobile.git',
  revision: '272c59a58284cb3646a6259669f8724af4ec3f67',
  package: '.',
  runner: 'flutter',
  source: 'lib/src/widgets/clock.dart',
  before: 'active ? 1.0 : 0.5',
  after: 'active ? 1.0 : 1.0',
  test: 'test/widgets/clock_test.dart',
);

Future<void> main(List<String> args) async {
  final app = switch (args) {
    ['thunder'] => thunder,
    ['lichess'] => lichess,
    _ => throw ArgumentError('Choose thunder or lichess.'),
  };
  await fetch(app);
  await git(app, ['checkout', '--quiet', '--detach', app.revision]);
  Future<void> checkClean() async {
    final status = await git(app, ['status', '--porcelain']);
    if (status.isNotEmpty) throw StateError(status);
  }

  await checkClean();
  await run('flutter', [
    'pub',
    'get',
    '--enforce-lockfile',
    '--no-example',
  ], app.root);
  if (app == lichess) {
    await run('dart', ['run', 'build_runner', 'build'], app.root);
  } else {
    await git(app, ['restore', '--', 'lib/l10n/generated']);
  }
  await checkClean();
  final files = Directory(p.join(app.root, 'test'))
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('_test.dart'))
      .length;
  final baseline = await runTests(
    app.root,
    'flutter',
    [],
    files: files,
    passes: true,
  );
  stderr.writeln('${app.name}: $files files passed');
  Future<Map<String, Object?>> defect(
    String path,
    String before,
    String after,
    String test,
  ) async {
    stderr.writeln('Comparing $path');
    final result = await compare(
      app,
      path,
      path,
      (s) => s.replaceFirst(before, after),
      pairs: 1,
      passes: false,
      expected: null,
    );
    final failures = result['failures'] as List<String>;
    if (result['total'] != files ||
        !failures.any((name) => name.startsWith('$test: '))) {
      throw StateError(
        'Expected $test to fail in a suite of $files files: $result',
      );
    }
    await checkClean();
    return result;
  }

  final results = [
    await defect(app.source, app.before, app.after, app.test),
    if (app == thunder)
      await defect(
        'lib/src/features/feed/presentation/widgets/feed_scroll_body.dart',
        'FeedStatus.initial => FeedBodyPhase.loading',
        'FeedStatus.initial => FeedBodyPhase.content',
        'test/src/features/feed/presentation/widgets/feed_scroll_body_test.dart',
      )
    else
      await defect(
        'lib/src/service/notification_service.dart',
        "@pragma('vm:entry-point')\nclass NotificationService",
        'class NotificationService',
        'test/service/notification_service_test.dart',
      ),
  ];
  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert({
      'revision': app.revision,
      'baseline_files': files,
      'baseline_ms': baseline.ms.round(),
      'cases': results,
    }),
  );
}
