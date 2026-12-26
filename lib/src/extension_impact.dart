import 'dart:async';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:path/path.dart' as p;

import 'git_changes.dart';
import 'resolved_extension_users.dart';
import 'source_graph.dart';

Future<String?> narrowExtensionTests(
  GitChanges changes,
  Map<String, String> changed,
  List<SourceGraph> graphs,
  Set<String> selected,
) async {
  if (selected.length < 2 ||
      changed.length != 1 ||
      selected.contains(changed.values.single)) {
    return null;
  }
  final file = File(changed.values.single);
  final current = await file.readAsString();
  if (!current.contains('extension')) return null;
  final String before;
  try {
    before = await runGit(changes.repository, [
      'cat-file',
      'blob',
      '${changes.base}:${changed.keys.single}',
    ]);
  } on FormatException {
    return null;
  }
  try {
    final unit = parseString(content: current).unit;
    if (unit.directives.any(
      (d) => d is PartDirective || d is PartOfDirective,
    )) {
      return null;
    }
    final member = _changedMember(unit, current, before);
    if (member == null) return null;
    final libraries = {
      for (final graph in graphs) ...graph.importersOf(file.path),
    };
    // Analyzer 8.1.1 prints SDK metadata errors. Both CLI streams carry data.
    var analyzerPrinted = false;
    final users = await runZoned(
      () => resolvedExtensionUsers(
        changes.repository,
        file.path,
        member.name.offset,
        libraries,
        selected,
      ),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, _) => analyzerPrinted = true,
      ),
    );
    if (analyzerPrinted ||
        users == null ||
        users.isEmpty ||
        users.length == selected.length) {
      return null;
    }
    for (final graph in graphs) {
      users.addAll(
        graph.affected(
          graph.files.where(
            (path) =>
                p.isWithin(changes.repository, path) && _launchesCode(path),
          ),
        ),
      );
    }
    if (selected.every(users.contains)) return null;
    selected.retainAll(users);
    return member.name.lexeme;
  } on ProcessException {
    return null;
  } on ArgumentError {
    return null;
  }
}

final _launchNames = {
  'Process',
  'Isolate',
  'spawnHybridUri',
  'spawnHybridCode',
};

bool _launchesCode(String path) {
  final source = File(path).readAsStringSync();
  if (!_launchNames.any(source.contains)) return false;
  final unit = parseString(content: source).unit;
  for (var token = unit.beginToken; !token.isEof; token = token.next!) {
    if (_launchNames.contains(token.lexeme)) return true;
  }
  return false;
}

class _Methods extends RecursiveAstVisitor<void> {
  final methods = <int, MethodDeclaration>{};

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.thisOrAncestorOfType<ExtensionDeclaration>() != null) {
      methods[node.body.offset] = node;
    }
  }
}

MethodDeclaration? _changedMember(
  CompilationUnit unit,
  String current,
  String before,
) {
  final edited = _Methods();
  unit.accept(edited);
  if (edited.methods.isEmpty) return null;
  final original = _Methods();
  parseString(content: before).unit.accept(original);
  for (final method in edited.methods.values) {
    final name = method.name.lexeme;
    final body = method.body;
    final previous = original.methods[body.offset];
    if (previous == null ||
        method.isOperator ||
        method.returnType == null ||
        name == 'call' ||
        !before.startsWith(current.substring(0, body.offset)) ||
        before.substring(previous.body.end) != current.substring(body.end)) {
      continue;
    }
    for (var token = unit.beginToken; !token.isEof; token = token.next!) {
      if (token != method.name && token.lexeme == name) return null;
    }
    return method;
  }
  return null;
}
