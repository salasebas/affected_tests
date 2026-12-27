import 'package:affected_tests/src/cli.dart';
import 'package:affected_tests/src/extension_impact.dart';

Future<void> main(List<String> arguments) =>
    runCli(arguments, checkExtensions: narrowExtensionTests);
