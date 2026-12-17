import '../chess/game.dart';
import '../chess/position.dart';
import '../chess/san.dart';
import '../chess/types.dart';
import 'player_config.dart';

/// System prompt for one side.
String buildSystemPrompt(PieceColor color, PlayerConfig config) {
  final buffer = StringBuffer()
    ..writeln(
      'You are a strong chess engine. You are playing the ${color.label} '
      'pieces in a serious game against another engine.',
    )
    ..writeln()
    ..writeln('Rules of this interface:')
    ..writeln('1. Reply with a single JSON object and nothing else.')
    ..writeln(
      '2. The object has the key "move" — your chosen move in standard '
      'algebraic notation (for example "Nf3", "exd5", "O-O", "a8=Q") or in '
      'long algebraic form ("g1f3", "e7e8q").',
    );

  if (config.thinkAloud) {
    buffer.writeln(
      '3. It also has the key "reasoning" — at most one short sentence '
      'explaining the idea. Keep it under 25 words.',
    );
  } else {
    buffer.writeln('3. Do not add any other keys.');
  }

  buffer
    ..writeln(
      '4. The move must be one of the legal moves for the current position. '
      'Never invent a move, never pass, never resign, never explain outside '
      'the JSON.',
    )
    ..writeln()
    ..writeln('Example of a valid reply:')
    ..writeln(
      config.thinkAloud
          ? '{"move": "Nf3", "reasoning": "Develops the knight and fights for e5."}'
          : '{"move": "Nf3"}',
    )
    ..writeln()
    ..writeln(
      'Play to win: calculate concretely, watch for hanging pieces, forks and '
      'back-rank problems, and prefer moves that improve your worst piece.',
    );

  if (config.extraInstructions.trim().isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('Additional instructions from the operator:')
      ..writeln(config.extraInstructions.trim());
  }

  return buffer.toString().trim();
}

/// The per-move user message.
String buildMovePrompt(Game game, PlayerConfig config) {
  final position = game.position;
  final buffer = StringBuffer()
    ..writeln('Position (FEN): ${position.toFen()}')
    ..writeln('You are: ${position.turn.label}')
    ..writeln('Full move number: ${position.fullmoveNumber}')
    ..writeln('In check: ${position.inCheck ? 'yes' : 'no'}')
    ..writeln(
      'Halfmove clock (50-move rule): ${position.halfmoveClock}',
    );

  final last = game.lastMove;
  if (last != null) {
    buffer.writeln('Opponent just played: ${last.san}');
  }

  if (config.includeHistory && game.history.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('Moves so far:')
      ..writeln(_movesLine(game));
  }

  buffer
    ..writeln()
    ..writeln('Material count: ${_material(position)}');

  if (config.includeLegalMoves) {
    final legal = position.legalMoves()
      ..sort((a, b) => a.uci.compareTo(b.uci));
    final sans = legal.map((m) => toSan(position, m)).toList()..sort();
    buffer
      ..writeln()
      ..writeln('Legal moves (${sans.length}), pick exactly one:')
      ..writeln(sans.join(', '));
  }

  buffer
    ..writeln()
    ..writeln('Reply with the JSON object only.');

  return buffer.toString().trim();
}

/// Follow-up message after an unusable answer.
String buildRetryPrompt(Game game, String attempted, String problem) {
  final position = game.position;
  final legal = position.legalMoves().map((m) => toSan(position, m)).toList()
    ..sort();
  return '''
Your previous answer could not be used: $problem${attempted.isEmpty ? '' : ' (you answered "$attempted")'}.

The position is unchanged — FEN: ${position.toFen()}
You are ${position.turn.label} and these are the only legal moves:
${legal.join(', ')}

Reply again with a single JSON object, for example {"move": "${legal.first}"}. Choose one move from the list above.''';
}

String _movesLine(Game game) {
  final buffer = StringBuffer();
  var number = game.startPosition.fullmoveNumber;
  for (final played in game.history) {
    if (played.by == PieceColor.white) buffer.write('$number. ');
    buffer.write('${played.san} ');
    if (played.by == PieceColor.black) number++;
  }
  return buffer.toString().trim();
}

String _material(Position position) {
  var white = 0;
  var black = 0;
  for (final piece in position.squares) {
    if (piece == null) continue;
    if (piece.color == PieceColor.white) {
      white += piece.kind.value;
    } else {
      black += piece.kind.value;
    }
  }
  return 'White $white, Black $black';
}
