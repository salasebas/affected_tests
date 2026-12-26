import 'dart:io';

import 'package:glob/glob.dart';

class GitChanges {
  GitChanges(this.repository, this.base, this.head, this.paths);
  final String repository;
  final String base;
  final String head;
  final List<String> paths;

  Set<String> matching(List<Glob> patterns) => {
    for (final path in paths)
      if (patterns.any((glob) => glob.matches(path))) path,
  };

  String? fullReason(List<Glob> fullOn) {
    for (final path in paths) {
      for (final glob in fullOn) {
        if (glob.matches(path)) return "$path matches --full-on '$glob'.";
      }
    }
    return null;
  }

  String selectedReason(
    Set<String> ignored,
    Set<String> selected,
    String directory,
  ) {
    if (paths.isEmpty) return 'No changed files; no tests to run.';
    if (paths.length == ignored.length) {
      return 'Every changed file is ignored; no tests to run.';
    }
    if (selected.isEmpty) {
      return 'Only tests outside $directory/ depend on the changed Dart sources; no tests to run.';
    }
    return 'Tests transitively depend on the changed Dart sources.';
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
    final base = (await _git(root, ['merge-base', ref, head])).trim();
    final paths = {
      for (final output in await _gitAll(repository, [
        ['diff', '--name-only', '--no-renames', '-z', base, '--'],
        ['ls-files', '--others', '--exclude-standard', '-z'],
      ]))
        ...output.split('\x00'),
    }..remove('');
    return GitChanges(repository, base, head, paths.toList()..sort());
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
