import 'dart:io';

({bool exports, Set<String> children}) rules(
  String root,
  Set<String> inventory,
  String diff,
) {
  final exportChange = RegExp(r'^[+-][ \t]*export\b', multiLine: true);
  final launch = RegExp(r'\bProcess\s*\.\s*(?:run|runSync|start)\s*\(');
  return (
    exports: exportChange.hasMatch(diff),
    children: {
      for (final path in inventory)
        if (launch.hasMatch(File('$root/$path').readAsStringSync())) path,
    },
  );
}
