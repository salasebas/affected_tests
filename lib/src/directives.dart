import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

const _maxWorkers = 4;
const _minBytesPerWorker = 128 * 1024;

/// Adds to [directives] the URIs in the directives of each of [paths] that it
/// lacks, with every conditional branch. A null means that the rest could not be
/// read.
///
/// Reads on several isolates when there is enough source to gain from it.
/// Saves the byte lengths used to balance the batches in [lengths].
Future<void> readDirectives(
  Map<String, List<String?>> directives,
  Iterable<String> paths, {
  Map<String, int>? lengths,
}) async {
  final sizes = {
    for (final path in paths)
      if (!directives.containsKey(path)) path: File(path).lengthSync(),
  };
  lengths?.addAll(sizes);
  final workers = min(
    min(Platform.numberOfProcessors, _maxWorkers),
    sizes.values.fold(0, (total, size) => total + size) ~/ _minBytesPerWorker,
  );
  if (workers < 2) return directives.addAll(_parseAll(sizes.keys));
  final largestFirst = sizes.keys.toList()
    ..sort((a, b) => sizes[b]!.compareTo(sizes[a]!));
  final loads = List.filled(workers, 0);
  final batches = List.generate(workers, (_) => <String>[]);
  for (final path in largestFirst) {
    final worker = loads.indexOf(loads.reduce(min));
    loads[worker] += sizes[path]!;
    batches[worker].add(path);
  }
  (await Future.wait(batches.map(_parseBatch))).forEach(directives.addAll);
}

Future<Map<String, List<String?>>> _parseBatch(List<String> paths) =>
    Isolate.run(() => _parseAll(paths));

Map<String, List<String?>> _parseAll(Iterable<String> paths) {
  late final buffer = Uint8List(32 * 1024);
  return {for (final path in paths) path: _parse(path, buffer)};
}

List<String?> _parse(String path, Uint8List buffer) {
  final input = File(path).openSync();
  try {
    final count = input.readIntoSync(buffer);
    if (count < buffer.length && count == input.lengthSync()) {
      return _DirectiveReader(utf8.decoder.convert(buffer, 0, count)).read();
    }

    final source = StringBuffer();
    final decoder = utf8.decoder.startChunkedConversion(
      StringConversionSink.fromStringSink(source),
    );
    decoder.addSlice(buffer, 0, count, false);
    final prefix = _DirectiveReader(source.toString()).readPrefix();
    while (true) {
      final size = input.readIntoSync(buffer);
      if (size == 0) break;
      if (prefix != null) source.clear();
      decoder.addSlice(buffer, 0, size, false);
    }
    decoder.close();
    return prefix ?? _DirectiveReader(source.toString()).read();
  } on FormatException {
    throw FileSystemException(
      "Failed to decode data using encoding 'utf-8'",
      path,
    );
  } finally {
    input.closeSync();
  }
}

/// Reads directives up to the first declaration, because Dart allows none after
/// it.
class _DirectiveReader {
  _DirectiveReader(this._source);

  static const _comment = r'//[^\r\n]*|/\*';
  static const _quote = '(?:\\br)?(?:\'\'\'|"""|\'|")';
  static final _trivia = RegExp('[ \\t\\r\\n]+|$_comment');
  static final _string = RegExp(_quote);
  static final _plainString = RegExp(r"""(['"])[^'"\\$\r\n]+\1""");
  static final _word = RegExp(r'[\w$]+');
  static final _escape = RegExp(
    r'\\(?:x([\da-fA-F]{2})|u([\da-fA-F]{4})|u\{([\da-fA-F]{1,6})\}|([^xu]))|[\\$]',
  );

  /// For each opening token, the tokens that matter up to its closing one.
  static final _spans = {
    '/*': (RegExp(r'/\*|\*/'), '*/'),
    '<': (RegExp('$_comment|$_quote|[()\\[\\]{}<>]'), '>'),
    for (final (open, close) in [
      ('(', ')'),
      ('[', ']'),
      ('{', '}'),
      (r'${', '}'),
    ])
      open: (RegExp('$_comment|$_quote|[()\\[\\]{}]'), close),
    for (final quote in ["'", '"']) ...{
      quote: (RegExp('\\\\[^]|\\\$\\{|[$quote\\r\\n]'), quote),
      'r$quote': (RegExp('[$quote\\r\\n]'), quote),
      quote * 3: (RegExp('\\\\[^]|\\\$\\{|${quote * 3}'), quote * 3),
      'r${quote * 3}': (RegExp(quote * 3), quote * 3),
    },
  };

  final String _source;
  var _offset = 0;

  List<String?>? readPrefix() {
    final uris = read();
    return _offset == _source.length || uris.contains(null) ? null : uris;
  }

  List<String?> read() {
    final uris = <String?>[];
    try {
      if (_source.startsWith('#!')) _take(RegExp(r'[^\r\n]*'));
      while (_readDirective(uris)) {}
    } on FormatException {
      uris.add(null);
    }
    return uris;
  }

  /// Returns false at the first declaration or the end of the file.
  bool _readDirective(List<String?> uris) {
    while (_take('@') != null) {
      do {
        _take(_word);
        _skipSpan('<');
      } while (_take('.') != null);
      _skipSpan('(');
    }
    switch (_take(_word)) {
      // A declaration can start with a record type.
      case null when _offset == _source.length || _at('('):
        return false;
      // A function can have the name of a directive.
      case 'import' || 'export' || 'part' || 'library' when _at(RegExp('[(<]')):
        return false;
      case 'library':
        break;
      case 'part' when _take(RegExp(r'of\b')) != null:
        if (_at(_string)) _readString();
      case 'import' || 'export' || 'part':
        uris.add(_readString());
        while (_take(RegExp(r'if\b')) != null) {
          if (!_skipSpan('(')) throw const FormatException();
          uris.add(_readString());
        }
      case null:
        throw const FormatException();
      case _:
        return false;
    }
    while (_take(RegExp(r'[\w$.,]+')) != null) {}
    if (_take(';') == null) throw const FormatException();
    return true;
  }

  /// The value of adjacent string literals.
  String _readString() {
    final value = StringBuffer();
    do {
      if (_take(_plainString) case final literal?) {
        value.write(literal.substring(1, literal.length - 1));
        continue;
      }
      final open = _take(_string);
      if (open == null) throw const FormatException();
      final body = _offset;
      final close = _skipTo(open);
      var text = _source
          .substring(body, _offset - close.length)
          .replaceAll(RegExp(r'\r\n?'), '\n');
      if (close.length == 3) {
        text = text.replaceFirst(RegExp(r'^(?!.*\\\\)[\\ \t]*\n'), '');
      }
      value.write(
        open.startsWith('r') ? text : text.replaceAllMapped(_escape, _unescape),
      );
    } while (_at(_string));
    return value.toString();
  }

  static String _unescape(Match escape) {
    if (escape[1] ?? escape[2] ?? escape[3] case final digits?) {
      final code = int.parse(digits, radix: 16);
      if (code <= 0x10FFFF) return String.fromCharCode(code);
    }
    return switch (escape[4]) {
      null => throw const FormatException(),
      'n' => '\n',
      'r' => '\r',
      't' => '\t',
      'b' => '\b',
      'v' => '\v',
      'f' => '\f',
      final other => other,
    };
  }

  /// Skips the span that starts with [open], if it is next.
  bool _skipSpan(String open) {
    if (_take(open) == null) return false;
    _skipTo(open);
    return true;
  }

  /// Moves past the token that closes [open], and returns it.
  String _skipTo(String open) {
    final spans = [_spans[open]!];
    while (true) {
      final (tokens, close) = spans.last;
      final match = tokens.allMatches(_source, _offset).firstOrNull;
      if (match == null) throw const FormatException();
      _offset = match.end;
      final token = match[0]!;
      if (token == close) {
        spans.removeLast();
        if (spans.isEmpty) return close;
      } else if (_spans[token] case final span?) {
        spans.add(span);
      } else if (const {')', ']', '}', '\r', '\n'}.contains(token)) {
        throw const FormatException();
      }
    }
  }

  bool _at(Pattern token) {
    _skipTrivia();
    return _source.startsWith(token, _offset);
  }

  String? _take(Pattern token) {
    _skipTrivia();
    final match = token.matchAsPrefix(_source, _offset);
    if (match == null) return null;
    _offset = match.end;
    return match[0];
  }

  void _skipTrivia() {
    var match = _trivia.matchAsPrefix(_source, _offset);
    while (match != null) {
      _offset = match.end;
      if (match[0] == '/*') _skipTo('/*');
      match = _trivia.matchAsPrefix(_source, _offset);
    }
  }
}
