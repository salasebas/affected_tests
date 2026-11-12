import 'dart:convert';
import 'dart:io';

void main() {
  final snapshot =
      jsonDecode(File('bench/results.json').readAsStringSync())
          as Map<String, dynamic>;
  File('pubspec.lock').writeAsStringSync(
    snapshot['consumer_pilot']['selector_lockfile'] as String,
  );
}
