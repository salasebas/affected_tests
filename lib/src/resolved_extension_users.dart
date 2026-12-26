import 'dart:io' show Process;

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/session.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/file_system/file_system.dart' show FileSystemException;
import 'package:cli_util/cli_util.dart' as cli;
import 'package:path/path.dart' as p;

typedef _Symbol = (String, int);

/// Returns tests that can reach the edited extension member, or null when
/// resolution or project analysis cannot justify narrowing the importer set.
Future<Set<String>?> resolvedExtensionUsers(
  String repository,
  String file,
  int offset,
  Set<String> libraries,
  Set<String> tests,
) async {
  final sdk = cli.sdkPath;
  if (sdk == null) return null;
  final paths = {file, ...libraries, ...tests};
  final graph = _Uses(paths, (file, offset));
  AnalysisContextCollection? collection;
  try {
    collection = AnalysisContextCollection(
      includedPaths: [repository],
      sdkPath: sdk,
    );
    final context = collection.contexts
        .where((c) => paths.every(c.contextRoot.isAnalyzed))
        .singleOrNull;
    if (context == null ||
        paths.any((path) => p.basename(path) == 'flutter_test_config.dart')) {
      return null;
    }
    final analysis = Process.run('dart', [
      'analyze',
      '--format',
      'machine',
      file,
    ], workingDirectory: p.dirname(file));
    final resolution = Future(
      () => graph.resolve(context.currentSession, tests),
    );
    await Future.wait([analysis, resolution]);
    if ((await analysis).exitCode != 0) return null;
    return await resolution;
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  } on InconsistentAnalysisException {
    return null;
  } finally {
    await collection?.dispose();
  }
}

class _Uses extends GeneralizingAstVisitor<void> {
  _Uses(this.paths, this.edited);

  final Set<String> paths;
  final _Symbol edited;
  final declared = <_Symbol>{};
  final callers = <_Symbol, Set<_Symbol>>{};
  var references = <_Symbol>{};
  bool unsupported = false;

  Future<Set<String>?> resolve(
    AnalysisSession session,
    Set<String> tests,
  ) async {
    final retained = <String>{};
    for (final path in paths) {
      final result = await session.getResolvedUnit(path);
      if (result is! ResolvedUnitResult ||
          result.diagnostics.any((d) => d.severity == Severity.error)) {
        return null;
      }
      for (final d in result.unit.directives) {
        if (d is PartDirective ||
            d is PartOfDirective ||
            d is NamespaceDirective && d.configurations.isNotEmpty) {
          return null;
        }
        if (tests.contains(path) &&
            (d is ExportDirective ||
                d is ImportDirective && d.uri.stringValue == 'dart:io')) {
          retained.add(path);
        }
      }
      for (final declaration in result.unit.declarations) {
        if (!add(declaration)) return null;
      }
    }
    final reached = reachableTests(tests);
    if (reached == null || reached.isEmpty) return null;
    return reached..addAll(retained);
  }

  bool add(Declaration declaration) {
    final Iterable<Element?> owners = switch (declaration) {
      TopLevelVariableDeclaration(:final variables) ||
      FieldDeclaration(
        fields: final variables,
      ) => variables.variables.map((v) => v.declaredFragment?.element),
      _ => [declaration.declaredFragment?.element],
    };
    final outer = references;
    references = {};
    declaration.visitChildren(this);
    if (unsupported) return false;
    for (final owner in owners) {
      if (owner == null) return false;
      final key = (
        owner.library!.firstFragment.source.fullName,
        owner.firstFragment.offset,
      );
      declared.add(key);
      for (final ref in references) {
        callers.putIfAbsent(ref, () => {}).add(key);
      }
    }
    references = outer;
    return true;
  }

  Set<String>? reachableTests(Set<String> tests) {
    if (!declared.contains(edited) || !declared.containsAll(callers.keys)) {
      return null;
    }
    final pending = [edited];
    final seen = <_Symbol>{};
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      if (seen.add(current)) pending.addAll(callers[current] ?? const {});
    }
    return {
      for (final (path, _) in seen)
        if (tests.contains(path)) path,
    };
  }

  void reference(Element? use) {
    if (use == null) return;
    final element = use.baseElement.nonSynthetic;
    final path = element.library?.firstFragment.source.fullName;
    if (path == null || !paths.contains(path)) return;
    final parent = element.enclosingElement;
    if (parent is ExtensionElement &&
        (element is ExecutableElement || element is FieldElement)) {
      references.add((path, element.firstFragment.offset));
    } else if (parent is InstanceElement) {
      references.add((path, parent.firstFragment.offset));
    } else if (parent is LibraryElement) {
      references.add((path, element.firstFragment.offset));
    }
  }

  @override
  void visitClassMember(ClassMember node) {
    if (node.thisOrAncestorOfType<ExtensionDeclaration>() == null) {
      return super.visitClassMember(node);
    }
    if ((node is MethodDeclaration && node.name.lexeme == 'call') ||
        !add(node)) {
      unsupported = true;
    }
  }

  @override
  void visitNode(AstNode node) {
    if (node is Comment ||
        node is TypeAnnotation && node.parent is VariableDeclarationList) {
      return;
    }
    switch (node) {
      case SimpleIdentifier():
        reference(node.element);
      case NamedType():
        reference(node.element);
      case MethodReferenceExpression():
        reference(node.element);
      case ConstructorReferenceNode():
        reference(node.element);
      case FunctionExpressionInvocation():
        reference(node.element);
      case PatternField():
        reference(node.element);
      case RelationalPattern():
        reference(node.element);
      case ExtensionOverride():
        reference(node.element);
      case Annotation():
        reference(node.element);
    }
    if (node is CompoundAssignmentExpression) {
      reference(node.readElement);
      reference(node.writeElement);
    }
    super.visitNode(node);
  }
}
