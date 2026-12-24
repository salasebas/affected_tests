import 'dart:io';

import 'package:glob/glob.dart';

class GitChanges {
  GitChanges(
    this.repository,
    this.base,
    this.head,
    this.paths,
    this._statusReason,
  );
  final String repository;
  final String base;
  final String head;
  final List<String> paths;
  final String? _statusReason;

  String? fullReason(List<Glob> fullOn) {
    for (final path in paths) {
      for (final glob in fullOn) {
        if (glob.matches(path)) return "$path matches --full-on '$glob'.";
      }
    }
    return _statusReason;
  }

  static Future<GitChanges> read(String root, String requestedBase) async {
    Future<String> git(List<String> args, {String? cwd}) async {
      final result = await Process.run(
        'git',
        args,
        workingDirectory: cwd ?? root,
      );
      if (result.exitCode != 0) {
        throw FormatException(
          'Git ${args.first}: ${result.stderr.toString().trim()}',
        );
      }
      return result.stdout as String;
    }

    final repository = (await git(['rev-parse', '--show-toplevel'])).trim();
    final head = (await git(['rev-parse', '--verify', 'HEAD^{commit}'])).trim();
    final ref = (await git([
      'rev-parse',
      '--verify',
      '--end-of-options',
      '$requestedBase^{commit}',
    ])).trim();
    final bases = (await git([
      'merge-base',
      '--all',
      ref,
      head,
    ])).trim().split('\n');
    if (bases.length != 1 || bases.single.isEmpty) {
      throw const FormatException('Expected exactly one merge base.');
    }
    final base = bases.single;
    final paths = <String>{};
    String? fullReason;
    for (final args in [
      ['diff', '--name-status', '-z', '--find-renames', base, head, '--'],
      ['diff', '--cached', '--name-status', '-z', '--find-renames', '--'],
      ['diff', '--name-status', '-z', '--find-renames', '--'],
    ]) {
      final fields = (await git(args, cwd: repository)).split('\x00');
      for (var i = 0; i < fields.length - 1;) {
        final status = fields[i++];
        paths.add(fields[i++]);
        if (status.startsWith('R') || status.startsWith('C')) {
          paths.add(fields[i++]);
        }
        final kind = switch (status[0]) {
          'D' => 'deletion',
          'R' => 'rename',
          'T' => 'type change',
          'U' => 'unmerged path',
          _ => null,
        };
        if (kind != null) {
          fullReason ??= 'File $kind requires the full suite.';
        }
      }
    }
    paths.addAll(
      (await git([
        'ls-files',
        '--others',
        '--exclude-standard',
        '-z',
      ], cwd: repository)).split('\x00').where((path) => path.isNotEmpty),
    );
    return GitChanges(
      repository,
      base,
      head,
      paths.toList()..sort(),
      fullReason,
    );
  }
}
