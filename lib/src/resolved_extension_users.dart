import 'dart:io' show Process;

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/session.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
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
  final paths = {file, ...libraries, ...tests};
  final graph = _Uses(paths, (file, offset));
  AnalysisContextCollection? collection;
  try {
    collection = AnalysisContextCollection(
      includedPaths: [p.normalize(repository)],
      sdkPath: cli.sdkPath,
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
  final conditional = <Element>{};
  final stableAncestors = <InterfaceElement>{};
  final conditionalRoots = <_Symbol>{};
  bool usesConditionalSymbol = false;

  Future<Set<String>?> resolve(
    AnalysisSession session,
    Set<String> tests,
  ) async {
    final retained = <String>{};
    final libraries = <LibraryElement>[];
    final declarations = <Declaration>[];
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
      libraries.add(result.libraryElement);
      declarations.addAll(result.unit.declarations);
    }
    if (!collectConditionalSymbols(session, libraries)) return null;
    for (final declaration in declarations) {
      if (!add(declaration)) return null;
    }
    return reachableTests(tests)?..addAll(retained);
  }

  bool collectConditionalSymbols(
    AnalysisSession session,
    List<LibraryElement> pending,
  ) {
    final seen = <LibraryElement>{};
    while (pending.isNotEmpty) {
      final library = pending.removeLast();
      if (!seen.add(library) || library.isInSdk) continue;
      pending.addAll(library.exportedLibraries);
      for (final fragment in library.fragments) {
        pending.addAll(fragment.importedLibraries);
        final path = fragment.source.fullName;
        if (paths.contains(path)) continue;
        final parsed = session.getParsedUnit(path);
        if (parsed is! ParsedUnitResult) return false;
        for (final d
            in parsed.unit.directives.whereType<NamespaceDirective>()) {
          if (d.configurations.isEmpty) continue;
          final branch = switch (d) {
            ImportDirective() =>
              fragment.libraryImports
                  .where((e) => e.importKeywordOffset == d.importKeyword.offset)
                  .singleOrNull
                  ?.importedLibrary,
            ExportDirective() =>
              fragment.libraryExports
                  .where((e) => e.exportKeywordOffset == d.exportKeyword.offset)
                  .singleOrNull
                  ?.exportedLibrary,
          };
          if (branch == null) return false;
          for (final item in branch.exportNamespace.definedNames2.values) {
            conditional.add(item.baseElement.nonSynthetic);
          }
        }
      }
    }
    return true;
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
    final outerConditional = usesConditionalSymbol;
    usesConditionalSymbol = false;
    declaration.visitChildren(this);
    if (unsupported) return false;
    for (final owner in owners) {
      if (owner == null) return false;
      final key = (
        owner.library!.firstFragment.source.fullName,
        owner.firstFragment.offset,
      );
      if (usesConditionalSymbol) {
        if (owner is ExtensionElement) return false;
        conditionalRoots.add(key);
      }
      declared.add(key);
      for (final ref in references) {
        callers.putIfAbsent(ref, () => {}).add(key);
      }
    }
    references = outer;
    usesConditionalSymbol = outerConditional;
    return true;
  }

  Set<String>? reachableTests(Set<String> tests) {
    if (!declared.contains(edited) || !declared.containsAll(callers.keys)) {
      return null;
    }
    final seen = <_Symbol>{};
    void follow(List<_Symbol> pending) {
      while (pending.isNotEmpty) {
        final current = pending.removeLast();
        if (seen.add(current)) pending.addAll(callers[current] ?? const {});
      }
    }

    follow([edited]);
    if (!seen.any((key) => tests.contains(key.$1))) return null;
    follow(conditionalRoots.toList());
    return {
      for (final (path, _) in seen)
        if (tests.contains(path)) path,
    };
  }

  void reference(Element? use) {
    if (use == null) return;
    final element = use.baseElement.nonSynthetic;
    final parent = element.enclosingElement;
    if (conditional.contains(element) ||
        conditional.contains(parent) ||
        parent is ExtensionElement &&
            dependsOnConfiguration(parent.extendedType)) {
      usesConditionalSymbol = true;
    }
    final path = element.library?.firstFragment.source.fullName;
    if (path == null || !paths.contains(path)) return;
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

  bool dependsOnConfiguration(DartType root) {
    final pending = [root];
    final expanded = <Element>{};
    while (pending.isNotEmpty) {
      final type = pending.removeLast();
      if (conditional.contains(type.element)) return true;
      if (type.alias case final alias?) {
        if (conditional.contains(alias.element)) return true;
        pending.addAll(alias.typeArguments);
        if (expanded.add(alias.element)) pending.add(alias.element.aliasedType);
      }
      switch (type) {
        case InterfaceType():
          pending.addAll(type.typeArguments);
          if (!stableAncestors.contains(type.element) &&
              expanded.add(type.element)) {
            pending.addAll(type.element.allSupertypes);
          }
        case FunctionType():
          pending.add(type.returnType);
          for (final parameter in type.formalParameters) {
            pending.add(parameter.type);
          }
          for (final parameter in type.typeParameters) {
            if (parameter.bound case final bound?) pending.add(bound);
          }
        case RecordType():
          for (final field in type.namedFields) {
            pending.add(field.type);
          }
          for (final field in type.positionalFields) {
            pending.add(field.type);
          }
        case TypeParameterType():
          if (expanded.add(type.element)) pending.add(type.bound);
        case DynamicType() || NeverType() || VoidType():
          break;
        default:
          return true;
      }
    }
    stableAncestors.addAll(expanded.whereType<InterfaceElement>());
    return false;
  }

  @override
  void visitNode(AstNode node) {
    final type = switch (node) {
      Expression() => node.staticType,
      TypeAnnotation() => node.type,
      _ => null,
    };
    if (!usesConditionalSymbol &&
        type != null &&
        dependsOnConfiguration(type)) {
      usesConditionalSymbol = true;
    }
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
