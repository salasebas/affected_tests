import 'package:test/test.dart';

import 'harness.dart';

void main() {
  final currentRepo = useFixture();
  late Repo repo;
  setUp(() => repo = currentRepo());

  Future<void> baseline(Map<String, String> files) async {
    for (final entry in files.entries) {
      await repo.write(entry.key, entry.value);
    }
    await repo.commit();
    await repo.git(['tag', '-f', 'baseline']);
  }

  Future<Object?> explanations() async =>
      singlePackage((await repo.plan(['--explain'])))['explanations'];

  test(
    'chains follow direct imports and exports without changing the plan',
    () async {
      await baseline({
        'test/direct_test.dart':
            "import 'package:fixture/barrel.dart'; import 'package:fixture/leaf.dart'; void main() {}",
      });
      await repo.write('lib/leaf.dart', 'int value = 2;');
      final explained = await repo.plan(['--explain']);
      expect(singlePackage(explained).remove('explanations'), {
        'test/direct_test.dart': ['test/direct_test.dart', 'lib/leaf.dart'],
        'test/leaf_test.dart': [
          'test/leaf_test.dart',
          'test/helper.dart',
          'lib/barrel.dart',
          'lib/leaf.dart',
        ],
      });
      expect(singlePackage(explained)['tests'], [
        'test/direct_test.dart',
        'test/leaf_test.dart',
      ]);
      expect(await repo.plan(), explained);
    },
  );

  test('chains cross part files and import cycles', () async {
    await baseline({
      'lib/owner.dart': "part 'piece.dart';",
      'lib/piece.dart': "part of 'owner.dart'; int piece = 1;",
      'lib/first.dart': "import 'second.dart';",
      'lib/second.dart': "import 'first.dart'; import 'owner.dart';",
      'test/cycle_test.dart':
          "import 'package:fixture/first.dart'; void main() {}",
    });
    await repo.write('lib/piece.dart', "part of 'owner.dart'; int piece = 2;");
    expect(await explanations(), {
      'test/cycle_test.dart': [
        'test/cycle_test.dart',
        'lib/first.dart',
        'lib/second.dart',
        'lib/owner.dart',
        'lib/piece.dart',
      ],
    });
  });

  test(
    'chains stop at the nearest change, including the test itself',
    () async {
      await repo.write('lib/leaf.dart', 'int value = 2;');
      await repo.write('lib/barrel.dart', "export 'leaf.dart'; int extra = 1;");
      expect(await explanations(), {
        'test/leaf_test.dart': [
          'test/leaf_test.dart',
          'test/helper.dart',
          'lib/barrel.dart',
        ],
      });
      await repo.write(
        'test/leaf_test.dart',
        "import 'helper.dart'; void main() { print(1); }",
      );
      expect(await explanations(), {
        'test/leaf_test.dart': ['test/leaf_test.dart'],
      });
    },
  );

  test('equal chains compare paths from the test, not from the change', () async {
    await baseline({
      'lib/a_change.dart': 'int a = 1;',
      'lib/z_change.dart': 'int z = 1;',
      'lib/left.dart': "import 'z_change.dart';",
      'lib/right.dart': "import 'a_change.dart';",
      'test/tie_test.dart':
          "import 'package:fixture/right.dart'; import 'package:fixture/left.dart'; void main() {}",
    });
    await repo.write('lib/a_change.dart', 'int a = 2;');
    await repo.write('lib/z_change.dart', 'int z = 2;');
    expect(await explanations(), {
      'test/tie_test.dart': [
        'test/tie_test.dart',
        'lib/left.dart',
        'lib/z_change.dart',
      ],
    });
  });

  test('chains include the nearest Flutter test configuration', () async {
    await baseline({
      'lib/setup.dart': 'int setup = 1;',
      'flutter_test_config.dart': "import 'package:fixture/setup.dart';",
      'test/nested/flutter_test_config.dart':
          "import 'package:fixture/setup.dart';",
      'test/nested/configured_test.dart': 'void main() {}',
    });
    await repo.write('lib/setup.dart', 'int setup = 2;');
    expect(await explanations(), {
      'test/leaf_test.dart': [
        'test/leaf_test.dart',
        'flutter_test_config.dart',
        'lib/setup.dart',
      ],
      'test/nested/configured_test.dart': [
        'test/nested/configured_test.dart',
        'test/nested/flutter_test_config.dart',
        'lib/setup.dart',
      ],
      'test/other_test.dart': [
        'test/other_test.dart',
        'flutter_test_config.dart',
        'lib/setup.dart',
      ],
    });
  });

  test(
    'empty plans explain nothing and full plans omit explanations',
    () async {
      expect(await explanations(), <String, dynamic>{});
      await repo.write('assets/data', 'changed');
      final full = await repo.plan(['--explain']);
      expect(full['mode'], 'full');
      expect(full, await repo.plan());
    },
  );
}
