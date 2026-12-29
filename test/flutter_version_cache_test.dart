@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

const _launcher = r'''
#!/bin/sh
root=$(cd "$(dirname "$0")/.." && pwd -P)
if [ "$1" = --version ]; then
  echo version >> "$root/bin/cache/log"
  if [ -f "$root/bin/cache/broken" ]; then echo 'version refused' >&2; exit 37; fi
  if [ -f "$root/bin/cache/refresh" ]; then
    mv "$root/bin/cache/refresh" "$root/bin/cache/flutter.version.json"
  fi
  printf '{"frameworkRevision":"%s","channel":"%s","devToolsVersion":"%s","flutterRoot":"%s"}' \
    "$(git -C "$root" rev-parse HEAD)" "$(cat "$root/bin/cache/channel")" "$(cat "$root/bin/cache/devtools")" "$root"
  exit
fi
tests=
for argument in "$@"; do
  case $argument in
    --file-reporter=json:*) report=${argument#--file-reporter=json:} ;;
    test/*) tests="$tests $argument" ;;
  esac
done
echo "test$tests" >> "$root/bin/cache/log"
if [ -f "$root/bin/cache/failing" ]; then exit 23; fi
cp "$root/bin/cache/report" "$report"
''';

const _report = '''
{"type":"start","protocolVersion":"0.1.1"}
{"type":"suite","suite":{"id":1,"path":"test/leaf_test.dart"}}
{"type":"suite","suite":{"id":2,"path":"test/other_test.dart"}}
{"type":"testStart","test":{"id":1,"suiteID":1,"groupIDs":[1]},"time":0}
{"type":"testDone","testID":1,"time":1,"result":"success","skipped":false,"hidden":false}
{"type":"testStart","test":{"id":2,"suiteID":2,"groupIDs":[2]},"time":1}
{"type":"testDone","testID":2,"time":100,"result":"success","skipped":false,"hidden":false}
{"type":"done","success":true}
''';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  late Repo sdk;
  late File history;

  Future<void> cache(String name, String content) =>
      sdk.write('bin/cache/$name', content);

  Future<void> writeLauncher(String path, String content) async {
    await File(path).writeAsString(content);
    final result = await Process.run('chmod', ['a+x', path]);
    expect(result.exitCode, 0);
  }

  setUp(() async {
    repo = currentRepo();
    await repo.write('test/leaf_test.dart', 'void main() { print(1); }');
    await repo.write('test/other_test.dart', 'void main() { print(1); }');
    history = File(p.join(repo.path, '.dart_tool/timings.json'));

    final directory = await Directory.systemTemp.createTemp('flutter sdk ');
    addTearDown(() => directory.delete(recursive: true));
    sdk = Repo(Directory(await directory.resolveSymbolicLinks()));
    await sdk.git(['init', '-q', '--template=']);
    await sdk.git(['config', 'user.email', 'fixture@example.invalid']);
    await sdk.git(['config', 'user.name', 'Fixture']);
    await sdk.write('.gitignore', '/bin/cache/\n/bin/internal/bootstrap.sh\n');
    await sdk.write('bin/internal/shared.sh', 'stock');
    await writeLauncher(p.join(sdk.path, 'bin/flutter'), _launcher);
    await sdk.commit();
    await cache('channel', 'stable');
    await cache('devtools', '1');
    await cache('flutter.version.json', 'private 1');
    await cache('report', _report);
  });

  Future<ProcessResult> run(
    List<Object> expected, {
    int status = 0,
    bool cached = true,
    String executable = 'flutter',
    String option = '--no-pub',
    String? pathPrefix,
  }) async {
    await cache('log', '');
    final result = await repo.call(
      [
        'run',
        '--base',
        'baseline',
        '--timings',
        '.dart_tool/timings.json',
        if (cached) '--experimental-version-cache',
        '--',
        executable,
        'test',
        option,
      ],
      environment: {
        'PATH': [
          ?pathPrefix,
          p.join(sdk.path, 'bin'),
          Platform.environment['PATH']!,
        ].join(':'),
      },
    );
    expect(result.exitCode, status, reason: '${result.stderr}');
    final log = File(p.join(sdk.path, 'bin/cache/log'));
    expect(await log.readAsLines(), expected);
    return result;
  }

  Future<Object?> environment() async =>
      (jsonDecode(await history.readAsString()) as Map)['environment'];

  const alphabetical = 'test test/leaf_test.dart test/other_test.dart';
  const slowestFirst = 'test test/other_test.dart test/leaf_test.dart';

  for (final absolute in [false, true]) {
    test('reuses the version of ${absolute ? 'an absolute' : 'a PATH'} '
        'launcher and keeps the same history', () async {
      final executable = absolute ? p.join(sdk.path, 'bin/flutter') : 'flutter';
      await run(['version', alphabetical], executable: executable);
      expect(await history.readAsString(), isNot(contains(sdk.path)));
      final fresh = await environment();
      await run([slowestFirst], executable: executable);
      expect(await environment(), fresh);
      await run([slowestFirst], executable: executable);
      await run(
        ['version', slowestFirst],
        cached: false,
        executable: executable,
      );
      expect(await environment(), fresh);
    });
  }

  test('asks again after each change to the SDK or the inputs', () async {
    await run(['version', alphabetical]);

    await cache('devtools', '2');
    await cache('flutter.version.json', 'private 2');
    await run(['version', alphabetical]);
    await run([slowestFirst]);

    await sdk.write('bin/internal/shared.sh', 'upgraded');
    await sdk.commit();
    await run(['version', alphabetical]);
    await run([slowestFirst]);

    await repo.write('.git/info/exclude', 'pubspec.lock\n');
    await repo.write('pubspec.lock', 'changed');
    await run(['version', alphabetical]);
    await run([slowestFirst]);

    await run(['version', alphabetical], option: '--coverage');
    await run([slowestFirst], option: '--coverage');
    final saved = await history.readAsString();
    expect(saved, isNot(contains('--coverage')));
    expect(saved, isNot(contains('changed')));

    await history.writeAsString('broken cache');
    await run(['version', alphabetical]);
    await run([slowestFirst]);
  });

  test('checks a wrapper added earlier on the same PATH every time', () async {
    final wrappers = await Directory(
      p.join(sdk.path, 'bin/cache/wrappers'),
    ).create();
    await run(['version', alphabetical], pathPrefix: wrappers.path);
    await run([slowestFirst], pathPrefix: wrappers.path);
    await writeLauncher(
      p.join(wrappers.path, 'flutter'),
      '#!/bin/sh\nexec "${sdk.path}/bin/flutter" "\$@"\n',
    );
    await run(['version', slowestFirst], pathPrefix: wrappers.path);
    await run(['version', slowestFirst], pathPrefix: wrappers.path);
  });

  test('never reuses a beta version', () async {
    await cache('channel', 'beta');
    await run(['version', alphabetical]);
    await run(['version', slowestFirst]);
  });

  test('checks an in-place launcher replacement every time', () async {
    await run(['version', alphabetical]);
    await run([slowestFirst]);
    await writeLauncher(p.join(sdk.path, 'bin/flutter'), '$_launcher\n');
    await run(['version', slowestFirst]);
    await run(['version', slowestFirst]);
  });

  test('checks again while an ignored SDK bootstrap script exists', () async {
    await run(['version', alphabetical]);
    await run([slowestFirst]);
    await sdk.write('bin/internal/bootstrap.sh', 'export FLUTTER_TOOL_ARGS=');
    await run(['version', slowestFirst]);
    await run(['version', slowestFirst]);
  });

  test('checks again if Flutter refreshes or loses its metadata', () async {
    await cache('refresh', 'updated');
    await run(['version', alphabetical]);
    await cache('flutter.version.json', 'private 1');
    await run(['version', slowestFirst]);
    await run([slowestFirst]);
    await File(p.join(sdk.path, 'bin/cache/flutter.version.json')).delete();
    await run(['version', slowestFirst]);
    await run(['version', slowestFirst]);
  });

  test('keeps failures and history of cached and repeated checks', () async {
    await run(['version', alphabetical]);
    final saved = await history.readAsString();

    await cache('failing', '');
    await run([slowestFirst], status: 23);
    expect(await history.readAsString(), saved);

    await cache('broken', '');
    await cache('flutter.version.json', 'corrupt');
    final refused = await run(['version'], status: 37);
    expect(refused.stderr, contains('version refused'));
    expect(await history.readAsString(), saved);
  });
}
