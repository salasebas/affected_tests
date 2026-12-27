import 'package:affected_tests/src/extension_impact.dart';

import 'github_action.dart' as action;

Future<void> main() => action.main(checkExtensions: narrowExtensionTests);
