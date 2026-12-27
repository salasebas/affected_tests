import 'dart:io';

typedef _Revisions = ({String repository, String head, String ref});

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
    Future<T> Function(Future<String> repo, Future<GitChanges> changes) select,
  ) async {
    final revisions = _resolve(root, requestedBase);
    final changes = revisions.then((refs) => _compare(root, refs))..ignore();
    final repository = revisions.then((refs) => refs.repository)..ignore();
    try {
      return await select(repository, changes);
    } catch (_) {
      await changes;
      rethrow;
    }
  }

  static Future<_Revisions> _resolve(String root, String requestedBase) async {
    final requested = runGit(root, [
      'rev-parse',
      '--verify',
      '--end-of-options',
      '$requestedBase^{commit}',
    ])..ignore();
    final topAndHead = (await runGit(root, [
      'rev-parse',
      '--show-toplevel',
      '--verify',
      'HEAD^{commit}',
    ])).trimRight();
    final separator = topAndHead.lastIndexOf('\n');
    final repository = topAndHead.substring(0, separator).trim();
    final head = topAndHead.substring(separator + 1);
    final ref = (await requested).trim();
    return (repository: repository, head: head, ref: ref);
  }

  static Future<GitChanges> _compare(String root, _Revisions revisions) async {
    final (:repository, :head, :ref) = revisions;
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
