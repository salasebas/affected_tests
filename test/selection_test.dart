import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  test('separates extension callers from libraries that only load it', () async {
    const source = '''
extension Filter on Stream<int> {
  Stream<int> matching(Future<bool> Function(int) predicate) async* {
    await for (final value in this) {
      if (await predicate(value)) yield value;
    }
  }

  Stream<int> positive() => _above(0);
  Stream<int> _above(int limit) => where((n) => n > limit);
}
''';
    const barrel = "import 'package:fixture/barrel.dart';";
    await repo.baseline({
      'lib/leaf.dart': source,
      'test/helper.dart':
          '$barrel\nObject filter(Stream<int> s) => s.matching;',
      'test/leaf_test.dart':
          "import 'helper.dart'; void main() { filter(Stream<int>.empty()); }",
      'test/other_test.dart':
          '$barrel void main() { Stream<int>.empty().positive(); }',
      'test/launch.dart':
          "import 'dart:io'; Future<ProcessResult> launch() => Process.run('dart', ['server.dart']);",
      'test/launch_test.dart':
          "$barrel import 'launch.dart'; void main() { launch(); }",
      'test/direct_test.dart':
          '$barrel void main() { Stream<int>.empty().matching((_) async => true); }',
    });
    await repo.write(
      'lib/leaf.dart',
      source.replaceFirst('await predicate', '!await predicate'),
    );
    const callers = [
      'test/direct_test.dart',
      'test/launch_test.dart',
      'test/leaf_test.dart',
    ];
    expect(await repo.selected(), {
      '.': [...callers, 'test/other_test.dart'],
    });
    expect(await repo.selected(['--check-extensions']), {'.': callers});
    final plan = await repo.plan(['--explain', '--check-extensions']);
    final package = (plan['packages'] as List).single as Map;
    expect(package['tests'], callers);
    expect((package['explanations'] as Map).keys, unorderedEquals(callers));

    await repo.write(
      'lib/leaf.dart',
      source.replaceFirst('> limit', '>= limit'),
    );
    expect(await repo.selected(['--check-extensions']), {
      '.': ['test/launch_test.dart', 'test/other_test.dart'],
    });

    await repo.write(
      'lib/leaf.dart',
      source.replaceFirst('await predicate', 'predicate'),
    );
    expect(await repo.selected(['--check-extensions']), {
      '.': [...callers, 'test/other_test.dart'],
    });

    await repo.baseline({
      'lib/leaf.dart': source,
      'test/helper.dart':
          '$barrel class const Patch(final Stream<int> s) { Object get apply => s.matching; }',
      'test/leaf_test.dart':
          "import 'helper.dart'; void main() { Patch(Stream<int>.empty()).apply; }",
    });
    await repo.write(
      'lib/leaf.dart',
      source.replaceFirst('yield value;', 'yield value + 1;'),
    );
    expect(
      (await repo.selected(['--check-extensions']))['.'],
      contains('test/leaf_test.dart'),
    );

    await repo.baseline({
      'lib/leaf.dart': source,
      'test/leaf_test.dart':
          "import 'helper.dart'; void main() { filter(Stream<int>.empty()); }",
      'test/helper.dart': "$barrel part 'filter.dart';",
      'test/filter.dart':
          "part of 'helper.dart'; Object filter(Stream<int> s) => s.matching;",
    });
    await repo.write(
      'lib/leaf.dart',
      source.replaceFirst('await predicate', '!await predicate'),
    );
    expect(
      (await repo.selected(['--check-extensions']))['.'],
      contains('test/leaf_test.dart'),
    );
  });

  // https://github.com/OpenFlutter/fluwx/blob/c2eac94b6e4ca22e374cd5e6a0539be24e08b52c/packages/fluwx_no_pay/example/lib/main.dart
  test('keeps indirect extension callers through a file link', () async {
    const source =
        'extension View on List<int> { List<int> get reversedView => reversed.toList(); }';
    const barrel = "import 'package:fixture/barrel.dart';";
    await Link(p.join(repo.path, 'lib/list_view.dart')).create('leaf.dart');
    await repo.baseline({
      'lib/leaf.dart': source,
      'lib/barrel.dart': "export 'leaf.dart'; const items = [1, 2];",
      'test/helper.dart':
          "import 'package:fixture/list_view.dart'; "
          'int finalItem(List<int> xs) => xs.reversedView.first;',
      'test/alias_test.dart':
          "import 'helper.dart'; void main() { finalItem([1, 2]); }",
      'test/direct_test.dart': '$barrel void main() { [1].reversedView; }',
      'test/leaf_test.dart':
          "$barrel import 'helper.dart'; void main() { finalItem(items); }",
    });
    await repo.write(
      'lib/leaf.dart',
      source.replaceFirst('reversed.toList()', 'this'),
    );
    const callers = [
      'test/alias_test.dart',
      'test/direct_test.dart',
      'test/leaf_test.dart',
    ];
    for (final flags in [
      <String>[],
      ['--check-extensions'],
    ]) {
      expect(await repo.selected(flags), {'.': callers});
      final package = singlePackage(await repo.plan(['--explain', ...flags]));
      expect(package['tests'], callers);
      final explanations = package['explanations'] as Map;
      expect(explanations.keys, unorderedEquals(callers));
      expect(
        explanations['test/alias_test.dart'],
        contains('test/helper.dart'),
      );
    }
  }, testOn: '!windows');

  // https://github.com/vm75/universal_ffi/blob/7cf70575141a5e65067aaad9e2736efe0c45a97b/lib/ffi.dart#L6-L7
  // https://github.com/vm75/universal_ffi/blob/7cf70575141a5e65067aaad9e2736efe0c45a97b/lib/src/dart_ffi/_ffi.dart#L1-L9
  // https://github.com/vm75/wasm_ffi/blob/f1c6d169776ecb827e1943608730d3744fcc5083/lib/src/ffi/dynamic_library.dart#L63-L73
  // https://github.com/fzyzcjy/flutter_rust_bridge/blob/62b9330ed2f900535e34d8443ff82dc54070579a/frb_dart/lib/src/droppable/_io.dart#L1-L15
  test(
    'keeps extension callers when a conditional export changes the receiver',
    () async {
      const source = '''
import 'dart:ffi' as native;
export 'receiver.dart';
extension LibraryExtensions on native.DynamicLibrary {
  Object get allocator => 1;
}
''';
      const leaf = "import 'package:fixture/leaf.dart';";
      await repo.baseline({
        'lib/leaf.dart': source,
        'lib/receiver.dart':
            "import 'ffi.dart' as platform; "
            'typedef DynamicLibrary = platform.DynamicLibrary;',
        'lib/ffi.dart':
            "export 'web.dart' if (dart.library.ffi) 'dart:ffi' show DynamicLibrary;",
        'lib/web.dart':
            'class DynamicLibrary { DynamicLibrary.process(); Object get allocator => 1; }',
        'test/helper.dart':
            '$leaf Object readAllocator() => DynamicLibrary.process().allocator;',
        'test/implicit_test.dart':
            "import 'helper.dart'; "
            "void main() { if (readAllocator() != 1) throw StateError('wrong value'); }",
        'test/leaf_test.dart':
            "import 'dart:ffi' as native; $leaf "
            'void main() { LibraryExtensions(native.DynamicLibrary.process()).allocator; }',
        'test/other_test.dart':
            '$leaf void main() { DynamicLibrary.process(); }',
      });
      await repo.write('lib/leaf.dart', source.replaceFirst('=> 1', '=> 2'));
      expect(
        (await repo.selected(['--check-extensions']))['.'],
        containsAll(['test/implicit_test.dart', 'test/leaf_test.dart']),
      );
    },
  );

  // https://github.com/fzyzcjy/flutter_rust_bridge/blob/62b9330ed2f900535e34d8443ff82dc54070579a/frb_dart/lib/src/generalized_uint8list/rust_vec_u8.dart#L9-L16
  // https://github.com/vm75/universal_ffi/blob/7cf70575141a5e65067aaad9e2736efe0c45a97b/example/lib/native_example_bindings.dart#L9-L30
  test(
    'keeps callers when a conditional type is an argument of a supertype',
    () async {
      const source = '''
import 'dart:ffi';
import 'buffer.dart';
export 'buffer.dart';
extension DefaultSize on ByteList<Object> { int get byteLength => length; }
extension NativeSize on ByteList<Pointer<Uint8>> {
  int get byteLength => length * sizeOf<Uint8>();
}
''';
      const leaf = "import 'package:fixture/leaf.dart';";
      await repo.baseline({
        'lib/leaf.dart': source,
        'lib/buffer.dart': '''
import 'web.dart' if (dart.library.ffi) 'dart:ffi' as ffi;
class ByteList<P> { int get length => 0; }
class ByteVec implements ByteList<ffi.Pointer<ffi.Uint8>> {
  int get length => 4;
}
''',
        'lib/web.dart': 'class Pointer<T> {} class Uint8 {}',
        'test/leaf_test.dart':
            "import 'dart:ffi'; $leaf "
            'void main() { NativeSize(ByteList<Pointer<Uint8>>()).byteLength; }',
        'test/other_test.dart':
            "$leaf void main() { if (ByteVec().byteLength != 4) throw StateError('wrong size'); }",
      });
      await repo.write(
        'lib/leaf.dart',
        source.replaceFirst('sizeOf<Uint8>', 'sizeOf<Uint16>'),
      );
      expect(await repo.selected(['--check-extensions']), {
        '.': ['test/leaf_test.dart', 'test/other_test.dart'],
      });
    },
  );

  // https://github.com/fzyzcjy/flutter_rust_bridge/blob/62b9330ed2f900535e34d8443ff82dc54070579a/frb_dart/lib/src/platform_types/_web.dart#L21
  // https://github.com/fzyzcjy/flutter_rust_bridge/blob/62b9330ed2f900535e34d8443ff82dc54070579a/frb_dart/lib/src/platform_types/_io.dart#L15
  // https://github.com/fzyzcjy/flutter_rust_bridge/blob/62b9330ed2f900535e34d8443ff82dc54070579a/frb_dart/lib/src/droppable/_web.dart#L7-L13
  // https://github.com/halildurmus/win32/blob/83dc72fcac9211828a062b1c8726049f76523f97/packages/win32/lib/src/types.dart#L149-L187
  test('keeps callers when a competing extension changes type', () async {
    const source = 'extension DefaultWidth on Object { int get width => 1; }';
    const leaf = "import 'package:fixture/leaf.dart';";
    await repo.baseline({
      'lib/leaf.dart': source,
      'lib/web.dart': 'typedef PlatformPointer = int;',
      'lib/native.dart':
          "import 'dart:ffi' as ffi; typedef PlatformPointer = ffi.Pointer<ffi.Void>;",
      'lib/rival.dart':
          "import 'web.dart' if (dart.library.ffi) 'native.dart'; "
          'typedef BufferPointer = PlatformPointer; '
          'extension PlatformWidth on Finalizer<BufferPointer> { int get width => 1; }',
      'test/leaf_test.dart':
          '$leaf void main() { DefaultWidth(Object()).width; }',
      'test/other_test.dart':
          "$leaf import 'package:fixture/rival.dart'; "
          "void main() { if (Finalizer<int>((_) {}).width != 1) throw StateError('wrong width'); }",
    });
    await repo.write('lib/leaf.dart', source.replaceFirst('=> 1', '=> 2'));
    expect(await repo.selected(['--check-extensions']), {
      '.': ['test/leaf_test.dart', 'test/other_test.dart'],
    });
  });

  test('retains tests that export their entry point', () async {
    const source = 'extension Step on int { int increment() => this + 1; }';
    const barrel = "import 'package:fixture/barrel.dart';";
    await repo.baseline({
      'lib/leaf.dart': source,
      'test/leaf_test.dart': "export 'cases.dart';",
      'test/cases.dart': '$barrel void main() { 1.increment(); }',
      'test/other_test.dart': '$barrel void main() {}',
    });
    await repo.write('lib/leaf.dart', source.replaceFirst('+ 1', '+ 2'));
    expect(
      (await repo.selected(['--check-extensions']))['.'],
      contains('test/leaf_test.dart'),
    );
  });

  test(
    'keeps indirect callers through a barrel that the extension imports',
    () async {
      const source = '''
import 'barrel.dart';
extension Step on List<int> {
  List<int> get incremented {
    final lastValue = last;
    return toList()..add(lastValue + 1);
  }
  List<int> get twice => increment(this);
}
''';
      const barrel = "import 'package:fixture/barrel.dart';";
      await repo.baseline({
        'lib/leaf.dart': source,
        'lib/barrel.dart':
            "export 'leaf.dart'; export 'increment.dart'; export 'label.dart'; "
            "export 'attributes_extension.dart'; export 'divider.dart';",
        'lib/increment.dart':
            "import 'barrel.dart'; List<int> increment(List<int> x) => x.incremented;",
        'lib/label.dart': "String label() => 'label';",
        'lib/attributes_extension.dart':
            '$barrel extension Attributes on Map<String, String> { '
            'bool get hasLabel => containsKey(label()); }',
        'lib/divider.dart':
            '''
$barrel
class Editor {
  final List<MenuItem> menu = [];
}
extension Edits on Editor {
  void clearMenu() => menu.clear();
  List<int> insert(List<int> path) => path.twice;
}
class MenuItem {
  MenuItem(this.action);
  factory MenuItem.divider() => MenuItem((path) => Editor().insert(path));
  final List<int> Function(List<int>) action;
}
final insertDivider = MenuItem.divider().action;
''',
        'test/attributes_extension_test.dart':
            "$barrel void main() { final attrs = {'label': 'text'}; attrs.hasLabel; }",
        'test/divider_test.dart': '$barrel void main() { insertDivider([1]); }',
        'test/editor_test.dart':
            '$barrel void main() { Editor().clearMenu(); }',
        'test/leaf_test.dart': '$barrel void main() { [1].twice; }',
        'test/other_test.dart': '$barrel void main() { label(); }',
      });
      await repo.write('lib/leaf.dart', source.replaceFirst('+ 1', '+ 2'));
      expect(await repo.selected(['--check-extensions']), {
        '.': ['test/divider_test.dart', 'test/leaf_test.dart'],
      });
    },
  );

  test('selects tests through exports and helpers, and only reads', () async {
    await repo.write('lib/leaf.dart', 'int value = 2;\n');
    final before = await repo.git(['status', '--porcelain']);
    expect(await repo.plan(), {
      'mode': 'selected',
      'reason': isNotEmpty,
      'base': await repo.git(['rev-parse', 'baseline']),
      'head': await repo.git(['rev-parse', 'HEAD']),
      'changed_files': ['lib/leaf.dart'],
      'packages': [
        {
          'name': 'fixture',
          'root': '.',
          'tests': ['test/leaf_test.dart'],
          'total_tests': 2,
        },
      ],
    });
    expect(await repo.git(['status', '--porcelain']), before);
  });

  test('includes committed, staged, unstaged and untracked changes', () async {
    await repo.write('lib/leaf.dart', 'int value = 3;\n');
    await repo.commit();
    await repo.write('test/staged_test.dart', 'void main() {}');
    await repo.git(['add', 'test/staged_test.dart']);
    await repo.write('test/other_test.dart', 'void main() { print(1); }');
    await repo.write('test/new test_test.dart', 'void main() {}');
    await repo.write('ignored.dart', 'ignored by Git');
    expect((await repo.plan())['changed_files'], [
      'lib/leaf.dart',
      'test/new test_test.dart',
      'test/other_test.dart',
      'test/staged_test.dart',
    ]);
    expect(await repo.selected(), {
      '.': [
        'test/leaf_test.dart',
        'test/new test_test.dart',
        'test/other_test.dart',
        'test/staged_test.dart',
      ],
    });
  });

  test(
    'follows parts, conditional branches, deferred imports and cycles',
    () async {
      await repo.baseline({
        'lib/owner.dart': "library owner;\npart 'piece.dart';\n",
        'lib/piece.dart': 'part of owner;\nint piece = 1;',
        'lib/io.dart': "import 'cycle.dart';",
        'lib/cycle.dart': "import 'io.dart';",
        'lib/web.dart': 'int web = 1;',
        'lib/conditional.dart':
            "export 'leaf.dart' if (dart.library.io) 'io.dart' if (dart.library.html) 'web.dart';",
        'test/parts_test.dart':
            "import 'package:fixture/owner.dart'; void main() {}",
        'test/condition_test.dart':
            "import 'package:fixture/conditional.dart' deferred as c; void main() {}",
      });
      for (final MapEntry(key: path, value: test) in {
        'lib/owner.dart': 'test/parts_test.dart',
        'lib/piece.dart': 'test/parts_test.dart',
        'lib/io.dart': 'test/condition_test.dart',
        'lib/cycle.dart': 'test/condition_test.dart',
        'lib/web.dart': 'test/condition_test.dart',
      }.entries) {
        final source = await File(p.join(repo.path, path)).readAsString();
        await repo.write(path, '$source\n');
        expect(await repo.selected(), {
          '.': [test],
        }, reason: path);
        await repo.reset();
      }
    },
  );

  test('a file that no test imports needs the full suite', () async {
    await repo.baseline({
      'tool/setup.dart': 'int setup = 1;',
      'test/tool_test.dart': "import '../tool/setup.dart'; void main() {}",
    });
    for (final path in [
      'pubspec.lock',
      'assets/icon.png',
      'test/goldens/image.png',
      'lib/unmapped.dart',
      'tool/setup.dart',
    ]) {
      await repo.write(path, '');
      await repo.expectFull(path);
      await repo.reset();
    }
  });

  // package:coverage tests this way:
  // https://github.com/dart-lang/tools/blob/main/pkgs/coverage/test/test_with_coverage_test.dart
  test(
    'a package that tests can run as a process needs the full suite',
    () async {
      await repo.baseline({
        'test/nested/pubspec.yaml': 'name: nested\n',
        'test/nested/lib/run.dart': 'int run = 1;',
        'test/nested/test/run_test.dart':
            "import '../lib/run.dart'; void main() {}",
      });
      await repo.resolve({'fixture': '.', 'nested': 'test/nested'});
      await repo.write('test/nested/lib/run.dart', 'int run = 2;');
      await repo.expectFull('test/nested/lib/run.dart');
      await repo.expectFull('test/nested/lib/run.dart', ['--workspace']);
    },
  );

  test('deletions and renames need the full suite', () async {
    await repo.git(['mv', 'lib/leaf.dart', 'lib/renamed.dart']);
    expect((await repo.plan())['changed_files'], [
      'lib/leaf.dart',
      'lib/renamed.dart',
    ]);
    await repo.expectFull('');
    await repo.reset();
    await repo.git(['rm', '-q', 'test/other_test.dart']);
    await repo.expectFull('test/other_test.dart');
  });

  test('an unresolved import needs the full suite', () async {
    for (final uri in ['missing.dart', 'package:unknown/file.dart']) {
      await repo.write('lib/leaf.dart', "import '$uri';");
      await repo.expectFull('Unresolved import');
    }
  });

  test('any valid header leads to the imports after it', () async {
    const leaf = "import 'package:fixture/leaf.dart';";
    final sources = [
      "\uFEFF#!/usr/bin/env dart it's\u2028\nlibrary a.b; $leaf",
      "// it's\u2028\u2029 {\r/* /* ' */ ; */ $leaf",
      "@A<Map<int, ({void Function<T>(T) f})>>.named('>') $leaf",
      "@A('\${{')': \"}\"}}', r'\\', #[], 1 < 2, [1 >> 2]) @b.c library; $leaf",
      "import 'dart:io' if (a.b == ')') 'dart:io' deferred as r hide part, of; $leaf",
      r"import r'package:fixture/' 'le\u{61}\x66.\u0064art';",
      "import ''' \\\r\npackage:fixture/leaf.dart''';",
      '$leaf import(part) => library(part); library(import) {}',
    ];
    await repo.baseline({
      for (final (index, source) in sources.indexed)
        'test/header${index}_test.dart': '$source\nvoid main() {}',
    });
    await repo.write('lib/leaf.dart', 'int value = 2;');
    expect(await repo.selected(), {
      '.': [
        for (var i = 0; i < sources.length; i++) 'test/header${i}_test.dart',
        'test/leaf_test.dart',
      ],
    });
  });

  test('a header that cannot be read needs the full suite', () async {
    for (final header in [
      r"import '\u{110000}';",
      "import 'leaf.dart' import 'missing.dart';",
      '@A(${'(' * 100000}',
    ]) {
      await repo.write('lib/barrel.dart', header);
      await repo.expectFull('Unresolved import');
    }
  });

  test('syntax errors do not hide the imports of a file', () async {
    await repo.write('lib/barrel.dart', "export 'leaf.dart';\nint value = ;");
    expect(await repo.selected(), {
      '.': ['test/leaf_test.dart'],
    });
  });

  test('flutter_test_config.dart reaches the tests below it', () async {
    await repo.baseline({
      'lib/setup.dart': 'int setup = 1;',
      'lib/nested.dart': 'int nested = 1;',
      'test/flutter_test_config.dart': "import 'package:fixture/setup.dart';",
      'test/nested/flutter_test_config.dart':
          "import 'package:fixture/nested.dart';",
      'test/nested/isolated_test.dart': 'void main() {}',
    });
    await repo.write('lib/setup.dart', 'int setup = 2;');
    expect(await repo.selected(), {
      '.': ['test/leaf_test.dart', 'test/other_test.dart'],
    });
    await repo.reset();
    await repo.write('lib/nested.dart', 'int nested = 2;');
    expect(await repo.selected(), {
      '.': ['test/nested/isolated_test.dart'],
    });
  });

  // https://github.com/singerdmx/flutter-quill/blob/197c6162bef62761b54f62e592fa756ffb34e7f9/lib/src/document/nodes/block.dart
  test('a relative import in lib/ cannot climb above lib/', () async {
    await repo.baseline({
      'lib/src/deep.dart': "export '../../../leaf.dart';",
      'test/deep_test.dart':
          "import 'package:fixture/src/deep.dart'; void main() {}",
    });
    await repo.write('lib/leaf.dart', 'int value = 2;');
    expect(await repo.selected(), {
      '.': ['test/deep_test.dart', 'test/leaf_test.dart'],
    });
  });

  group('a dependency in the pub cache', () {
    late String cache;
    setUp(() async {
      final directory = await Directory.systemTemp.createTemp('hosted ');
      addTearDown(() => directory.delete(recursive: true));
      cache = await directory.resolveSymbolicLinks();
      for (final name in ['direct', 'indirect']) {
        await Directory(p.join(cache, name, 'lib')).create(recursive: true);
      }
      await File(
        p.join(cache, 'direct/lib/direct.dart'),
      ).writeAsString("export 'package:indirect/indirect.dart';");
      await File(
        p.join(cache, 'indirect/lib/indirect.dart'),
      ).writeAsString("export 'package:fixture/leaf.dart';");
      await repo.baseline({
        'pubspec.lock':
            'packages:\n'
            '  direct:\n    source: hosted\n'
            '  indirect:\n    source: hosted\n',
        'test/other_test.dart':
            "import 'package:direct/direct.dart'; void main() {}",
      });
      await repo.write('lib/leaf.dart', 'int value = 2;');
    });

    Future<void> resolve(Map<String, List<String>> dependencies) =>
        repo.resolve({
          'fixture': '.',
          'direct': p.join(cache, 'direct'),
          'indirect': p.join(cache, 'indirect'),
        }, dependencies: dependencies);

    // package:test imports package:async, which its own tests change.
    test('leads back to the package if it depends on it', () async {
      await resolve({
        'direct': ['indirect'],
        'indirect': ['fixture'],
      });
      expect(await repo.selected(), {
        '.': ['test/leaf_test.dart', 'test/other_test.dart'],
      });
    });

    test('is read if nothing lists what it depends on', () async {
      await resolve({});
      await File(p.join(repo.path, '.dart_tool/package_graph.json')).delete();
      expect(await repo.selected(), {
        '.': ['test/leaf_test.dart', 'test/other_test.dart'],
      });
    });

    test('is not read otherwise', () async {
      await resolve({
        'direct': ['indirect'],
      });
      expect(await repo.selected(), {
        '.': ['test/leaf_test.dart'],
      });
    });
  });

  test('sources large enough to parse in parallel keep their plans', () async {
    final padding = '// ${'x' * 60 * 1024}\n';
    await repo.baseline({
      for (var i = 0; i < 12; i++) ...{
        'lib/large$i.dart': '${padding}int value$i = 1;\n',
        'test/large${i}_test.dart':
            "${padding}import 'package:fixture/large$i.dart';\nvoid main() {}\n",
      },
    });
    await repo.write('lib/large7.dart', 'int value7 = 2;\n');
    expect(await repo.selected(), {
      '.': ['test/large7_test.dart'],
    });
  });

  test('compares with the merge base of the requested ref', () async {
    final branch = await repo.git(['branch', '--show-current']);
    await repo.git(['checkout', '-qb', 'target']);
    await repo.write('lib/leaf.dart', 'int value = 5;');
    await repo.commit();
    await repo.git(['checkout', '-q', branch]);
    final result = await repo.call(['select', '--base', 'target']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('"changed_files":[]'));
  });

  test('missing history or packages exit 65 without a plan', () async {
    Future<void> expectFailure(String base, String message) async {
      final result = await repo.call(['select', '--base', base]);
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains(message));
    }

    await repo.resolve({'another': 'packages/another'});
    await expectFailure('baseline', 'Run pub get');
    await File(p.join(repo.path, '.dart_tool/package_config.json')).delete();
    await expectFailure('baseline', 'Run pub get');
    // Git reads the changes at the same time, and its failure explains more.
    await expectFailure('missing-ref', 'Git rev-parse');
    final tree = await repo.git(['rev-parse', 'HEAD^{tree}']);
    final orphan = await repo.git(['commit-tree', tree, '-m', 'orphan']);
    await expectFailure(orphan, 'Git merge-base');
  });
}
