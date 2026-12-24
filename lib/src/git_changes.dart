import 'dart:io';

import 'package:glob/glob.dart';

class GitChanges {
  GitChanges(
    this.repository,
    this.base,
    this.head,
    this.paths,
    this.links,
    this._fullChanges,
  );
  final String repository;
  final String base;
  final String head;
  final List<String> paths;
  final Set<String> links;
  final List<({String kind, List<String> paths})> _fullChanges;

  String? fullReason(List<Glob> fullOn, Set<String> ignored) {
    for (final path in paths) {
      for (final glob in fullOn) {
        if (glob.matches(path)) return "$path matches --full-on '$glob'.";
      }
    }
    for (final change in _fullChanges) {
      final canIgnore = const ['deletion', 'rename'].contains(change.kind);
      if (!canIgnore || !ignored.containsAll(change.paths)) {
        return 'File ${change.kind} requires the full suite.';
      }
    }
    return null;
  }

  Future<({Set<String> paths, Set<String> links})> trackedFiles() async {
    final paths = <String>{};
    final links = <String>{};
    final entries = await _git(repository, ['ls-files', '--stage', '-z']);
    for (final entry in entries.split('\x00').where((e) => e.isNotEmpty)) {
      final path = entry.substring(entry.indexOf('\t') + 1);
      paths.add(path);
      if (entry.startsWith('120000 ')) links.add(path);
    }
    return (paths: paths, links: links);
  }

  static Future<GitChanges> read(String root, String requestedBase) async {
    Future<String> git(List<String> args, {String? cwd}) =>
        _git(cwd ?? root, args);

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
    final links = <String>{};
    final fullChanges = <({String kind, List<String> paths})>[];
    for (final args in [
      ['diff', '--raw', '-z', '--find-renames', base, head, '--'],
      ['diff', '--cached', '--raw', '-z', '--find-renames', '--'],
      ['diff', '--raw', '-z', '--find-renames', '--'],
    ]) {
      final fields = (await git(args, cwd: repository)).split('\x00');
      for (var i = 0; i < fields.length - 1;) {
        final metadata = fields[i++].split(' ');
        final status = metadata.last;
        final changed = [
          fields[i++],
          if (status.startsWith('R') || status.startsWith('C')) fields[i++],
        ];
        paths.addAll(changed);
        if (metadata[0] == ':120000' || metadata[1] == '120000') {
          links.addAll(changed);
        }
        final kind = switch (status[0]) {
          'D' => 'deletion',
          'R' => 'rename',
          'T' => 'type change',
          'U' => 'unmerged path',
          _ => null,
        };
        if (kind != null) {
          fullChanges.add((kind: kind, paths: changed));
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
    for (final path in paths) {
      if (await FileSystemEntity.isLink('$repository/$path')) links.add(path);
    }
    return GitChanges(
      repository,
      base,
      head,
      paths.toList()..sort(),
      links,
      fullChanges,
    );
  }
}

Future<String> _git(String workingDirectory, List<String> args) async {
  final result = await Process.run(
    'git',
    args,
    workingDirectory: workingDirectory,
  );
  if (result.exitCode != 0) {
    throw FormatException(
      'Git ${args.first}: ${result.stderr.toString().trim()}',
    );
  }
  return result.stdout as String;
}
