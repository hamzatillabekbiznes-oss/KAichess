import 'dart:convert';

/// A move token plus optional commentary pulled out of a model's reply.
class ExtractedMove {
  const ExtractedMove(this.moveText, {this.reasoning});

  final String moveText;
  final String? reasoning;
}

/// Pulls a move out of free-form model output.
///
/// Models are asked for JSON, but they also wrap it in prose, in code fences,
/// or answer with a bare move. Each strategy is tried in turn.
ExtractedMove? extractMove(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  // 1. Any balanced JSON object that carries a "move" key.
  for (final candidate in _jsonObjects(text)) {
    try {
      final decoded = jsonDecode(candidate);
      if (decoded is! Map) continue;
      final move = _lookup(decoded, const ['move', 'Move', 'san', 'uci']);
      if (move == null || move.trim().isEmpty) continue;
      final reasoning = _lookup(
        decoded,
        const ['reasoning', 'reason', 'comment', 'explanation', 'thought'],
      );
      return ExtractedMove(move.trim(), reasoning: reasoning?.trim());
    } catch (_) {
      continue;
    }
  }

  // 2. A "move": "..." pair inside malformed JSON.
  final pair = RegExp(
    r'"(?:move|san|uci)"\s*:\s*"([^"\n]{1,12})"',
    caseSensitive: false,
  ).firstMatch(text);
  if (pair != null) {
    final reasoning = RegExp(
      r'"(?:reasoning|reason|comment|explanation)"\s*:\s*"([^"]{0,500})"',
      caseSensitive: false,
    ).firstMatch(text);
    return ExtractedMove(pair.group(1)!.trim(),
        reasoning: reasoning?.group(1)?.trim());
  }

  // 3. A labelled line such as `Move: Nf3` or `Ход: e4`.
  final labelled = RegExp(
    r'(?:^|\n)\s*(?:move|final move|answer|ход)\s*[:=\-]\s*([^\s,.;\n]{2,8})',
    caseSensitive: false,
  ).firstMatch(text);
  if (labelled != null) {
    return ExtractedMove(_strip(labelled.group(1)!), reasoning: null);
  }

  // 4. A bare move: the reply is (almost) just the token.
  final onlyToken = RegExp(
    r'^[`"*\s]*([a-hKQRBNOo0][a-h1-8xKQRBNOo=\-+#]{1,7})[`"*.\s]*$',
  ).firstMatch(text);
  if (onlyToken != null) {
    return ExtractedMove(_strip(onlyToken.group(1)!), reasoning: null);
  }

  // 5. Last resort: the final move-shaped token in the reply.
  final tokens = RegExp(
    r'\b(O-O-O|O-O|[KQRBN]?[a-h]?[1-8]?x?[a-h][1-8](?:=[QRBN])?[+#]?|[a-h][1-8][a-h][1-8][qrbn]?)\b',
  ).allMatches(text).toList();
  if (tokens.isNotEmpty) {
    final last = tokens.last.group(1)!;
    final head = text.length > 300 ? '${text.substring(0, 300)}…' : text;
    return ExtractedMove(_strip(last), reasoning: head);
  }

  return null;
}

String _strip(String s) =>
    s.trim().replaceAll(RegExp(r'^[`"*\s]+|[`"*,.;\s]+$'), '');

String? _lookup(Map<dynamic, dynamic> map, List<String> keys) {
  for (final key in keys) {
    for (final entry in map.entries) {
      if (entry.key.toString().toLowerCase() == key.toLowerCase()) {
        final value = entry.value;
        if (value is String) return value;
        if (value != null) return value.toString();
      }
    }
  }
  return null;
}

/// Yields every balanced `{...}` slice, longest first.
Iterable<String> _jsonObjects(String text) sync* {
  final found = <String>[];
  for (var i = 0; i < text.length; i++) {
    if (text[i] != '{') continue;
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var j = i; j < text.length; j++) {
      final ch = text[j];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) {
          found.add(text.substring(i, j + 1));
          break;
        }
      }
    }
  }
  found.sort((a, b) => b.length.compareTo(a.length));
  yield* found;
}
