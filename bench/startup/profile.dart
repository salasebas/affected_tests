import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

Iterable<AstNode> _nodes(AstNode node) sync* {
  yield node;
  for (final child in node.childEntities.whereType<AstNode>()) {
    yield* _nodes(child);
  }
}

void instrument(String root) {
  final bin = File('$root/bin/affected_tests.dart');
  final lib = '$root/lib/src';
  final cli = File('$lib/cli.dart');
  final writer = cli.existsSync() ? cli : bin;
  final git = File('$lib/git_changes.dart');
  final plan = File('$lib/plan.dart');
  File('$lib/probe.dart').writeAsStringSync('''
final clock = Stopwatch();
final marks = <String, int>{};
late final int entry;
void mark(String name) => marks[name] = clock.elapsedMicroseconds;
''');
  for (final file in {bin, writer, git, plan}) {
    var source = file.readAsStringSync();
    final unit = parseString(content: source).unit;
    final nodes = _nodes(unit).toList();
    final edits = <(int, int, String)>[];
    void insert(int offset, String code) => edits.add((offset, offset, code));
    void replace(AstNode node, String code) =>
        edits.add((node.offset, node.end, code));
    Statement statement(String prefix) =>
        nodes.whereType<Statement>().singleWhere(
          (node) => node.toSource().startsWith(prefix),
          orElse: () => throw StateError('Missing "$prefix" in ${file.path}'),
        );
    if (file == bin) {
      final main = unit.declarations
          .whereType<FunctionDeclaration>()
          .singleWhere((fn) => fn.name.lexeme == 'main');
      const start =
          'probe.entry = DateTime.now().microsecondsSinceEpoch; probe.clock.start();';
      final body = main.functionExpression.body;
      if (body is BlockFunctionBody) {
        insert(body.block.leftBracket.end, start);
      } else {
        final arrow = (body as ExpressionFunctionBody).functionDefinition;
        edits.add((arrow.offset, arrow.end, '{$start return '));
        insert(body.end, '}');
      }
    }
    if (file == writer) {
      final output = statement('stdout.writeln(jsonEncode(plan))');
      insert(output.offset, "probe.mark('plan');");
      insert(output.end, '''
await stdout.flush();
probe.mark('json');
stderr.writeln(jsonEncode({'entry': probe.entry, ...probe.marks}));
''');
    }
    if (file == git) {
      final compare = nodes.whereType<MethodDeclaration>().singleWhere(
        (method) => method.name.lexeme == '_compare',
      );
      final body = compare.body as BlockFunctionBody;
      insert(body.block.leftBracket.end, "probe.mark('refs');");
      final constructor = nodes.whereType<ConstructorDeclaration>().single;
      replace(
        constructor.body as EmptyFunctionBody,
        "{probe.mark('gitDone');}",
      );
    }
    if (file == plan) {
      void before(String prefix, String phase) =>
          insert(statement(prefix).offset, "probe.mark('$phase');");
      before('return GitChanges.readDuring(', 'git');
      before('final packages = await readPackages(', 'packages');
      final pending = statement('final changes = await pending;');
      insert(pending.offset, "probe.mark('built');");
      insert(pending.end, "probe.mark('joined');");
      insert(statement('final selected =').end, "probe.mark('selected');");
      final read = nodes.whereType<MethodInvocation>().singleWhere(
        (call) => call.methodName.name == 'readDirectives',
      );
      final sources = read.argumentList.arguments.last;
      final parse = statement('await readDirectives(');
      insert(
        parse.offset,
        "probe.mark('scan'); final inputs = ${sources.toSource()}; probe.mark('parse');",
      );
      replace(sources, 'inputs');
      insert(parse.end, "probe.mark('walk');");
    }
    edits.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (start, end, code) in edits) {
      source = source.replaceRange(start, end, code);
    }
    file.writeAsStringSync(
      "import 'package:affected_tests/src/probe.dart' as probe;\n$source",
    );
  }
}
