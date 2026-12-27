import 'dart:convert';
import 'dart:io';

import '../project.dart';
import '../replay.dart';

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

Future<void> prepare(Project app) async {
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
}

List<Edit> appEdits(Project app) {
  final reference =
      jsonDecode(File('bench/apps/${app.name}.json').readAsStringSync())
          as Map<String, dynamic>;
  if (reference['revision'] != app.revision) {
    throw StateError(
      'Expected failure data for ${app.name} at ${app.revision}',
    );
  }
  final cases = (reference['cases'] as List).cast<Map<String, dynamic>>();

  Edit defect(String path, String before, String after) {
    final expected = cases.singleWhere((row) => row['case'] == path);
    return Edit(
      path,
      path,
      before,
      after,
      failures: (expected['failures'] as List).cast<String>(),
    );
  }

  return [
    defect(app.source, app.before, app.after),
    if (app == thunder)
      defect(
        'lib/src/features/feed/presentation/widgets/feed_scroll_body.dart',
        'FeedStatus.initial => FeedBodyPhase.loading',
        'FeedStatus.initial => FeedBodyPhase.content',
      )
    else
      defect(
        'lib/src/service/notification_service.dart',
        "@pragma('vm:entry-point')\nclass NotificationService",
        'class NotificationService',
      ),
  ];
}
