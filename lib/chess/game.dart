import 'move.dart';
import 'position.dart';
import 'san.dart';
import 'types.dart';

enum GameEnding {
  ongoing,
  checkmate,
  stalemate,
  insufficientMaterial,
  fiftyMoveRule,
  threefoldRepetition,
  resignation,
  illegalMove,
  providerError,
  aborted,
  moveLimit,
}

class GameResult {
  const GameResult(this.ending, {this.winner, this.detail = ''});

  static const GameResult ongoing = GameResult(GameEnding.ongoing);

  final GameEnding ending;

  /// Null for a draw, or when the game is still running.
  final PieceColor? winner;
  final String detail;

  bool get isOver => ending != GameEnding.ongoing;
  bool get isDraw => isOver && winner == null;

  /// PGN result token.
  String get score {
    if (!isOver) return '*';
    if (winner == PieceColor.white) return '1-0';
    if (winner == PieceColor.black) return '0-1';
    return '1/2-1/2';
  }

  String get label {
    switch (ending) {
      case GameEnding.ongoing:
        return 'Партия идёт';
      case GameEnding.checkmate:
        return 'Мат — победа: ${winner!.labelRu.toLowerCase()}';
      case GameEnding.stalemate:
        return 'Пат — ничья';
      case GameEnding.insufficientMaterial:
        return 'Ничья: недостаточно материала';
      case GameEnding.fiftyMoveRule:
        return 'Ничья: правило 50 ходов';
      case GameEnding.threefoldRepetition:
        return 'Ничья: троекратное повторение';
      case GameEnding.resignation:
        return 'Сдача — победа: ${winner!.labelRu.toLowerCase()}';
      case GameEnding.illegalMove:
        return 'Невозможный ход — поражение: '
            '${winner!.opposite.labelRu.toLowerCase()}';
      case GameEnding.providerError:
        return 'Ошибка провайдера';
      case GameEnding.aborted:
        return 'Партия прервана';
      case GameEnding.moveLimit:
        return 'Ничья: достигнут лимит ходов';
    }
  }
}

/// One played move plus whatever the engine behind it reported.
class PlayedMove {
  PlayedMove({
    required this.move,
    required this.san,
    required this.by,
    required this.fenAfter,
    this.reasoning,
    this.model,
    this.elapsed,
    this.retries = 0,
    this.wasFallback = false,
    this.inputTokens,
    this.outputTokens,
  });

  final Move move;
  final String san;
  final PieceColor by;
  final String fenAfter;
  final String? reasoning;
  final String? model;
  final Duration? elapsed;
  final int retries;
  final bool wasFallback;
  final int? inputTokens;
  final int? outputTokens;
}

/// A game in progress: position, history and result bookkeeping.
class Game {
  Game({Position? start})
      : _start = start ?? Position.initial(),
        _current = start ?? Position.initial() {
    _repetitions[_current.repetitionKey] = 1;
  }

  final Position _start;
  Position _current;
  final List<PlayedMove> _history = [];
  final Map<String, int> _repetitions = {};
  GameResult _result = GameResult.ongoing;

  Position get position => _current;
  Position get startPosition => _start;
  List<PlayedMove> get history => List.unmodifiable(_history);
  GameResult get result => _result;
  bool get isOver => _result.isOver;

  /// Ply count — two plies make a full move.
  int get ply => _history.length;

  PlayedMove? get lastMove => _history.isEmpty ? null : _history.last;

  /// Plays [move], which must be legal, and re-evaluates the result.
  PlayedMove play(
    Move move, {
    String? reasoning,
    String? model,
    Duration? elapsed,
    int retries = 0,
    bool wasFallback = false,
    int? inputTokens,
    int? outputTokens,
  }) {
    if (_result.isOver) {
      throw StateError('Game already finished: ${_result.label}');
    }
    final matched = _current.matchLegalMove(move);
    if (matched == null) {
      throw ArgumentError('Illegal move ${move.uci} in ${_current.toFen()}');
    }

    final san = toSan(_current, matched);
    final mover = _current.turn;
    _current = _current.applyMove(matched);

    final played = PlayedMove(
      move: matched,
      san: san,
      by: mover,
      fenAfter: _current.toFen(),
      reasoning: reasoning,
      model: model,
      elapsed: elapsed,
      retries: retries,
      wasFallback: wasFallback,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
    );
    _history.add(played);

    final key = _current.repetitionKey;
    _repetitions[key] = (_repetitions[key] ?? 0) + 1;
    _result = _evaluate(_repetitions[key]!);
    return played;
  }

  GameResult _evaluate(int repetitionCount) {
    if (_current.isCheckmate) {
      return GameResult(GameEnding.checkmate, winner: _current.turn.opposite);
    }
    if (_current.isStalemate) return const GameResult(GameEnding.stalemate);
    if (_current.isInsufficientMaterial) {
      return const GameResult(GameEnding.insufficientMaterial);
    }
    if (_current.halfmoveClock >= 100) {
      return const GameResult(GameEnding.fiftyMoveRule);
    }
    if (repetitionCount >= 3) {
      return const GameResult(GameEnding.threefoldRepetition);
    }
    return GameResult.ongoing;
  }

  /// Ends the game without a move (resignation, error, abort, move limit).
  void finish(GameResult result) => _result = result;

  /// Takes back the last [plies] moves by replaying the game from the start.
  ///
  /// Replaying keeps the repetition counts and the result honest, which a
  /// naive pop of the history would not.
  void takeBack([int plies = 1]) {
    if (_history.isEmpty || plies < 1) return;
    final keep = (_history.length - plies).clamp(0, _history.length);
    final kept = _history.sublist(0, keep);

    _current = _start;
    _history.clear();
    _repetitions
      ..clear()
      ..[_start.repetitionKey] = 1;
    _result = GameResult.ongoing;

    for (final played in kept) {
      play(
        played.move,
        reasoning: played.reasoning,
        model: played.model,
        elapsed: played.elapsed,
        retries: played.retries,
        wasFallback: played.wasFallback,
        inputTokens: played.inputTokens,
        outputTokens: played.outputTokens,
      );
    }
  }

  /// How many times the current position has occurred.
  int get repetitionCount => _repetitions[_current.repetitionKey] ?? 1;

  String toPgn({
    required String whiteName,
    required String blackName,
    String event = 'AI vs AI',
    String site = 'AI Chess Arena',
    DateTime? date,
    String round = '1',
    bool includeComments = true,
  }) {
    final d = date ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');

    final buffer = StringBuffer()
      ..writeln('[Event "${_escape(event)}"]')
      ..writeln('[Site "${_escape(site)}"]')
      ..writeln('[Date "${d.year}.${two(d.month)}.${two(d.day)}"]')
      ..writeln('[Round "${_escape(round)}"]')
      ..writeln('[White "${_escape(whiteName)}"]')
      ..writeln('[Black "${_escape(blackName)}"]')
      ..writeln('[Result "${_result.score}"]');

    if (_start.toFen() != Position.startFen) {
      buffer
        ..writeln('[SetUp "1"]')
        ..writeln('[FEN "${_start.toFen()}"]');
    }
    if (_result.isOver) {
      buffer.writeln('[Termination "${_escape(_result.label)}"]');
    }
    buffer.writeln();

    final body = StringBuffer();
    var moveNumber = _start.fullmoveNumber;
    var expectWhite = _start.turn == PieceColor.white;
    if (!expectWhite && _history.isNotEmpty) {
      body.write('$moveNumber... ');
    }
    for (final played in _history) {
      if (played.by == PieceColor.white) {
        body.write('$moveNumber. ');
      }
      body.write(played.san);
      if (includeComments && (played.reasoning?.trim().isNotEmpty ?? false)) {
        body.write(' {${_escapeComment(played.reasoning!)}}');
      }
      body.write(' ');
      if (played.by == PieceColor.black) moveNumber++;
    }
    body.write(_result.score);

    buffer.writeln(_wrap(body.toString(), 80));
    return buffer.toString();
  }

  static String _escape(String s) => s.replaceAll('"', "'");

  static String _escapeComment(String s) => s
      .replaceAll('{', '(')
      .replaceAll('}', ')')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _wrap(String text, int width) {
    final words = text.split(' ').where((w) => w.isNotEmpty);
    final lines = <String>[];
    var line = '';
    for (final word in words) {
      if (line.isEmpty) {
        line = word;
      } else if (line.length + 1 + word.length <= width) {
        line = '$line $word';
      } else {
        lines.add(line);
        line = word;
      }
    }
    if (line.isNotEmpty) lines.add(line);
    return lines.join('\n');
  }
}
