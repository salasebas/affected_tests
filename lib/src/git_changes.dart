import 'dart:io';

class GitChanges {
  GitChanges(this.repository, this.base, this.head, this.paths);
  final String repository;
  final String base;
  final String head;
  final List<String> paths;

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
    final untracked = runGit(repository, [
      'ls-files',
      '--others',
      '--exclude-standard',
      '-z',
    ])..ignore();
    final base = ref == head
        ? head
        : (await runGit(root, ['merge-base', ref, head])).trim();
    final tracked = await runGit(repository, [
      'diff',
      '--name-only',
      '--no-renames',
      '-z',
      base,
      '--',
    ]);
    final paths = {...tracked.split('\x00'), ...(await untracked).split('\x00')}
      ..remove('');
    return GitChanges(repository, base, head, paths.toList()..sort());
  }
}

/// Runs [commands] concurrently and throws the first failure in list order.
Future<List<String>> _gitAll(
  String workingDirectory,
  List<List<String>> commands,
) async {
  final reads = [
    for (final args in commands) runGit(workingDirectory, args)..ignore(),
  ];
  return [for (final read in reads) await read];
}

Future<String> runGit(String workingDirectory, List<String> args) async {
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
