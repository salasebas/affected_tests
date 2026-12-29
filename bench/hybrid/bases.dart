import 'dart:io';

import 'package:path/path.dart' as p;

import '../prediction/cases.dart';
import '../prediction/measure.dart';
import '../prediction/prepare.dart';
import '../prediction/train.dart';

final studyDir = Directory(Platform.environment['HYBRID_OUT'] ?? 'build/123');

Future<void> main(List<String> args) async {
  output.createSync(recursive: true);
  for (final name in args.skip(1)) {
    if (args.first == 'prepare') {
      await prepare(name);
    } else if (args.first == 'train') {
      final project = await checkoutCase(name);
      await train(name, project, p.basename(project.root));
    } else {
      throw ArgumentError(args);
    }
  }
}
