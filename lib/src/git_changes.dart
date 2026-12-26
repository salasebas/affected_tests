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

  /// Calls [select] while Git still reads the changes. A failure to read them
  /// wins over any failure of [select].
  static Future<T> readDuring<T>(
    String root,
    String requestedBase,
    Future<T> Function(String repository, Future<GitChanges> changes) select,
  ) async {
    final [repository, head, ref] = [
      for (final output in await _gitAll(root, [
        ['rev-parse', '--show-toplevel'],
        ['rev-parse', '--verify', 'HEAD^{commit}'],
        [
          'rev-parse',
          '--verify',
          '--end-of-options',
          '$requestedBase^{commit}',
        ],
      ]))
        output.trim(),
    ];
    final changes = _compare(root, repository, head, ref)..ignore();
    try {
      return await select(repository, changes);
    } catch (_) {
      await changes;
      rethrow;
    }
  }

  static Future<GitChanges> _compare(
    String root,
    String repository,
    String head,
    String ref,
  ) async {
    final bases = (await _git(root, [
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
    final [...diffs, untracked] = await _gitAll(repository, [
      ['diff', '--raw', '-z', '--find-renames', base, head, '--'],
      ['diff', '--cached', '--raw', '-z', '--find-renames', '--'],
      ['diff', '--raw', '-z', '--find-renames', '--'],
      ['ls-files', '--others', '--exclude-standard', '-z'],
    ]);
    for (final diff in diffs) {
      final fields = diff.split('\x00');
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
    paths.addAll(untracked.split('\x00').where((path) => path.isNotEmpty));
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

/// Runs [commands] concurrently and throws the first failure in list order.
Future<List<String>> _gitAll(
  String workingDirectory,
  List<List<String>> commands,
) async {
  final reads = [
    for (final args in commands) _git(workingDirectory, args)..ignore(),
  ];
  return [for (final read in reads) await read];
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
