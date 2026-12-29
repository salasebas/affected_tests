import 'dart:io';

import 'package:path/path.dart' as p;

import '../apps/edits.dart' as apps;
import '../project.dart';
import '../replay.dart';
import '../run.dart' show editorEdits;
import '../streams/edits.dart';
import '../workspace/edits.dart' as workspace;
import 'measure.dart';

const heldOut = {
  'provided': '4663f19e9d8a4960545c307c11c3bfb244ad77f6',
  'mounted': '7efd54b722684d263fc0f6af989ac6ddc534d6e7',
  'entries': '0fd17728db7ef30e7b633f35667592aef8271203',
};

const history = {
  'editor': '51d7c469d8558a5705c898138ba1f18d46e47e73',
  'cancel': '2c278fd254bf3dab5c3191223cfc4fe003682d39',
  'http': '55c39c9432b79705d865aa8157311bcb0a0d1438',
  'chunked': 'ab986adc5825c2118a1241d145a231f4db640426',
  'bloc-selector': '1f04aa86d339f8af55e4f3946eae84be717c278a',
  'bloc-docs': '8f911ce3fc79043dcf846068d0b89b7bf4683e40',
  'bloc-listener': '8404a447c4d1bdec7e780e22f8b749583e0a6360',
};

({String checkout, String repository, String package, String runner}) source(
  String name,
) {
  final folder = p.absolute('build/bench/.cache', name);
  final (checkout, repository, package, runner) = switch (name) {
    'editor' => (
      editor.checkout,
      editor.repository,
      editor.package,
      editor.runner,
    ),
    'streams' || 'cancel' => (
      name == 'streams' ? streams.checkout : folder,
      streams.repository,
      streams.package,
      streams.runner,
    ),
    'http' || 'chunked' || 'entries' => (
      folder,
      'https://github.com/dart-lang/http.git',
      'pkgs/http_parser',
      'dart',
    ),
    'bloc-selector' ||
    'bloc-docs' ||
    'bloc-listener' ||
    'mounted' ||
    'provided' => (
      folder,
      'https://github.com/felangel/bloc.git',
      'packages/flutter_bloc',
      'flutter',
    ),
    _ => throw ArgumentError(name),
  };
  return (
    checkout: checkout,
    repository: repository,
    package: package,
    runner: runner,
  );
}

Future<Replay> checkoutCase(String name) async {
  if (name == 'build') {
    await workspace.prepare();
    return Replay(
      workspace.root,
      workspace.revision,
      'dart',
      members: workspace.packages,
    );
  }
  if (name == 'thunder') {
    await apps.prepare(apps.thunder);
    return Replay(apps.thunder.root, apps.thunder.revision, 'flutter');
  }
  if (name == 'conditional') {
    final dir = output.createTempSync('conditional-');
    const fixture = {
      '.gitignore': '.dart_tool/\npubspec.lock\n',
      'pubspec.yaml':
          'name: fixture\nenvironment:\n  sdk: ^3.8.0\ndev_dependencies:\n  test: 1.34.0\n',
      'lib/width.dart':
          'extension DefaultWidth on Object { int get width => 1; }\n'
          'extension IntWidth on int { int get width => 1; }\n',
      'lib/stub.dart': 'int value() => 0;',
      'lib/native.dart': "String value() => 'x';",
      'test/direct_test.dart':
          "import 'package:test/test.dart';\n"
          "import 'package:fixture/width.dart';\n"
          "void main() => test('direct', () => expect(DefaultWidth(Object()).width, isPositive));",
      'test/indirect_test.dart':
          "import 'package:test/test.dart';\n"
          "import 'package:fixture/width.dart';\n"
          "import 'package:fixture/stub.dart' if (dart.library.ffi) 'package:fixture/native.dart';\n"
          "void main() => test('indirect', () => expect(value().width, 1));",
    };
    for (final entry in fixture.entries) {
      File(p.join(dir.path, entry.key))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(entry.value);
    }
    await run('git', ['init', '-q'], dir.path);
    await run('git', ['add', '.'], dir.path);
    await run('git', ['commit', '-qm', 'Fixture for #85'], dir.path);
    await run('dart', ['pub', 'get', '--offline'], dir.path);
    final base = await run('git', ['rev-parse', 'HEAD'], dir.path);
    return Replay(dir.path, base.trim(), 'dart');
  }
  final (:checkout, :package, :runner, repository: _) = source(name);
  final root = p.normalize(p.join(checkout, package));
  final tip = history[name] ?? heldOut[name];
  final base = name == 'streams'
      ? streams.revision
      : (await run('git', ['rev-parse', '$tip^'], root)).trim();
  return Replay(root, base, runner);
}

List<Edit> edits(String name, Replay project) {
  const example = 'test/example_test.dart: validate example';
  const date = 'lib/src/http_date.dart';
  const html = 'lib/src/plugins/html/html_document_decoder.dart';
  return switch (name) {
    'streams' => [
      ...streamEdits().where((e) => e.failures != null),
      Edit(
        'reverse cancellation fix',
        'lib/src/combine_latest.dart',
        RegExp(
          r'final resume = Completer<void>\(\);.*?\n        \}\);',
          dotAll: true,
        ),
        '''sourceSubscription!.pause();
        otherSubscription!.pause();
        result
            .then(controller.add, onError: controller.addError)
            .whenComplete(() {
          sourceSubscription!.resume();
          otherSubscription!.resume();
        });''',
        failures: [
          'test/combine_latest_test.dart: combineLatest handles combined results after stream is canceled',
        ],
      ),
      Edit(
        'passing',
        streams.source,
        streams.before,
        'if ((await test(element)))',
        failures: null,
      ),
      Edit(
        'export and passing predicate',
        'lib/stream_transform.dart',
        "export 'src/async_expand.dart';",
        '',
        failures: [
          'test/async_expand_test.dart: loading test/async_expand_test.dart',
        ],
        loadErrors: true,
      ),
    ],
    'http' => [
      Edit(
        'weekday',
        date,
        "'Tue'",
        "'Txx'",
        failures: [
          example,
          'test/http_date_test.dart: format many values with 9',
        ],
      ),
      Edit(
        'stdout',
        date,
        'date = date.toUtc();',
        "date = date.toUtc(); print('Formatting HTTP date: \$date');",
        failures: [example],
      ),
    ],
    'conditional' => [
      Edit(
        'ffi',
        'lib/width.dart',
        '=> 1',
        '=> 2',
        failures: ['test/indirect_test.dart: indirect'],
      ),
    ],
    'editor' => [
      ...editorEdits(project.files).where((e) => e.failures != null),
      Edit(
        'html',
        html,
        r"""else if (child is dom.Text) {
        delta.insert(child.text.replaceAll(RegExp(r'\n+$'), ''));""",
        r"""else {
        delta.insert(child.text?.replaceAll(RegExp(r'\n+$'), '') ?? '');""",
        failures: [
          'test/customer/html_document_test.dart: customer html document test paste text with an inline HTML comment does not leak comment text',
        ],
      ),
    ],
    'build' => [workspace.workspaceEdits(project.files).first],
    'thunder' => apps.appEdits(apps.thunder),
    _ => [],
  };
}

void applyEdit(
  String root,
  Edit edit,
  List<Edit> pinned,
  Map<File, String> originals,
) {
  for (final change in [
    edit,
    if (edit.name == 'export and passing predicate')
      pinned.singleWhere((e) => e.name == 'passing'),
  ]) {
    final file = File(p.join(root, change.path));
    final original = file.readAsStringSync();
    originals[file] = original;
    final after = original.replaceFirst(change.before, change.after);
    if (after == original) throw StateError(change.name);
    file.writeAsStringSync(after);
  }
}
