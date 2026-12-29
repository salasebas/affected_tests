import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

typedef FlutterSdk = ({String root, String revision, String digest});

extension FlutterSdkVersion on FlutterSdk {
  bool matches(Object? root, Map<String, dynamic> version) =>
      root == this.root &&
      version['channel'] == 'stable' &&
      version['frameworkRevision'] == revision;
}

Future<FlutterSdk?> probeFlutterSdk(String executable) async {
  if (!Platform.isLinux && !Platform.isMacOS) return null;
  try {
    final launcher = _launcher(executable);
    if (launcher == null) return null;
    final mode = (await launcher.stat()).mode;
    const executeBits = 0x49;
    if (mode & executeBits != executeBits) return null;
    final resolved = await launcher.resolveSymbolicLinks();
    final root = p.dirname(p.dirname(resolved));
    if (resolved != p.join(root, 'bin', 'flutter')) return null;
    final metadata = await File(
      p.join(root, 'bin/cache/flutter.version.json'),
    ).readAsBytes();
    final git = await Process.run('git', [
      '--no-optional-locks',
      'status',
      '--porcelain=v2',
      '--branch',
      '--no-ahead-behind',
      '--untracked-files=all',
      '--ignored',
      '--',
      'bin/flutter',
      'bin/internal',
    ], workingDirectory: root);
    if (git.exitCode != 0) return null;
    final status = const LineSplitter().convert(git.stdout as String);
    const prefix = '# branch.oid ';
    if (status.isEmpty ||
        !status.first.startsWith(prefix) ||
        status.any((line) => !line.startsWith('# '))) {
      return null;
    }
    final inputs = jsonEncode([
      root,
      Platform.environment['PATH'],
      status,
      base64Encode(metadata),
    ]);
    return (
      root: root,
      revision: status.first.substring(prefix.length),
      digest: sha256.convert(utf8.encode(inputs)).toString(),
    );
  } on IOException {
    return null;
  } on FormatException {
    return null;
  }
}

File? _launcher(String executable) {
  if (p.isAbsolute(executable)) return File(executable);
  if (executable != 'flutter') return null;
  for (final directory in (Platform.environment['PATH'] ?? '').split(':')) {
    if (!p.isAbsolute(directory)) return null;
    final file = File(p.join(directory, executable));
    if (file.existsSync()) return file;
  }
  return null;
}
