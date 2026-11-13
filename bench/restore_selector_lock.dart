import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  if (args.length > 1) {
    throw ArgumentError(
      'Usage: dart bench/restore_selector_lock.dart [experiment]',
    );
  }
  final snapshot =
      jsonDecode(File('bench/results.json').readAsStringSync())
          as Map<String, dynamic>;
  final experiment = args.isEmpty ? 'consumer_pilot' : args.single;
  final lock = snapshot[experiment]?['selector_lockfile'];
  if (lock is! String) throw ArgumentError('No selector lock for $experiment');
  File('pubspec.lock').writeAsStringSync(lock);
}
