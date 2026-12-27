import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:path/path.dart' as p;

import 'git_changes.dart';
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
    final name = _changedMember(unit, current, before);
    if (name == null) return null;
    final libraries = {
      for (final graph in graphs) ...graph.importersOf(file.path),
    };
    final users = _extensionUsers(name, libraries, selected);
    if (users == null || users.isEmpty || users.length == selected.length) {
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
    final result = await Process.run('dart', [
      'analyze',
      '--format',
      'machine',
      file.path,
    ], workingDirectory: file.parent.path);
    if (result.exitCode != 0) return null;
    selected.retainAll(users);
    return name;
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

String? _changedMember(CompilationUnit unit, String current, String before) {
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
    return name;
  }
  return null;
}

Set<String>? _extensionUsers(
  String name,
  Iterable<String> libraries,
  Set<String> tests,
) {
  final api = _PublicNames()..names.add(name);
  for (final path in libraries) {
    if (p.basename(path) == 'flutter_test_config.dart') return null;
    final unit = parseString(content: File(path).readAsStringSync()).unit;
    if (unit.directives.any((d) => d is PartDirective)) return null;
    for (final declaration in unit.declarations) {
      switch (declaration) {
        case ClassDeclaration():
          final token = declaration.classKeyword.next!;
          api.names.add(
            token.lexeme == 'const' ? token.next!.lexeme : token.lexeme,
          );
        case MixinDeclaration():
          api.names.add(declaration.mixinKeyword.next!.lexeme);
        case EnumDeclaration():
          api.names.add(declaration.enumKeyword.next!.lexeme);
        case FunctionDeclaration():
          api.names.add(declaration.name.lexeme);
        case TopLevelVariableDeclaration():
          for (final variable in declaration.variables.variables) {
            api.names.add(variable.name.lexeme);
          }
        case TypeAlias():
          api.names.add(declaration.name.lexeme);
        case ExtensionDeclaration():
          if (declaration.name case final name?) api.names.add(name.lexeme);
          declaration.accept(api);
        default:
          return null;
      }
    }
  }
  if (api.names.contains('call')) return null;
  final selected = <String>{};
  for (final test in tests) {
    final unit = parseString(content: File(test).readAsStringSync()).unit;
    if (unit.directives.any(
      (d) =>
          d is PartDirective ||
          d is ExportDirective ||
          d is ImportDirective && d.uri.stringValue == 'dart:io',
    )) {
      selected.add(test);
      continue;
    }
    for (var token = unit.beginToken; !token.isEof; token = token.next!) {
      if (api.names.contains(token.lexeme) ||
          (token.lexeme.isNotEmpty &&
              api.operators.contains(token.lexeme[0]))) {
        selected.add(test);
        break;
      }
    }
  }
  return selected;
}

class _PublicNames extends RecursiveAstVisitor<void> {
  final names = <String>{};
  final operators = <String>{};

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.isOperator) operators.add(node.name.lexeme[0]);
    names.add(node.name.lexeme);
  }
}
