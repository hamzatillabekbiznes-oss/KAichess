import 'dart:async';
import 'dart:math';

import '../chess/game.dart';
import '../chess/move.dart';
import '../chess/position.dart';
import '../chess/san.dart';
import '../chess/types.dart';
import 'llm_client.dart';
import 'move_extraction.dart';
import 'player_config.dart';
import 'prompt_builder.dart';
import 'provider_catalog.dart';
import 'providers/anthropic_client.dart';
import 'providers/gemini_client.dart';
import 'providers/openai_client.dart';

/// The move a player settled on, plus how it got there.
class MoveDecision {
  const MoveDecision({
    required this.move,
    this.reasoning,
    this.retries = 0,
    this.wasFallback = false,
    this.elapsed = Duration.zero,
    this.inputTokens,
    this.outputTokens,
  });

  final Move move;
  final String? reasoning;
  final int retries;

  /// True when the engine failed and a legal move was substituted.
  final bool wasFallback;
  final Duration elapsed;
  final int? inputTokens;
  final int? outputTokens;
}

/// Raised when a player cannot move and the policy says to end the game.
class PlayerFailure implements Exception {
  PlayerFailure(this.message, {this.forfeits = false});

  final String message;

  /// True when the side to move loses rather than the game being aborted.
  final bool forfeits;

  @override
  String toString() => message;
}

abstract class ChessPlayer {
  String get label;

  Future<MoveDecision> chooseMove(
    Game game, {
    void Function(String line)? log,
  });

  void dispose();
}

/// Builds the player for a configuration.
ChessPlayer createPlayer({
  required PlayerConfig config,
  required String apiKey,
  required PieceColor color,
  Random? random,
}) {
  switch (config.provider) {
    case ProviderKind.localRandom:
      return LocalPlayer(config: config, depth: 0, random: random);
    case ProviderKind.localGreedy:
      return LocalPlayer(config: config, depth: 2, random: random);
    case ProviderKind.anthropic:
      return LlmChessPlayer(
        config: config,
        color: color,
        random: random,
        client: AnthropicClient(apiKey: apiKey, baseUrl: config.effectiveBaseUrl),
      );
    case ProviderKind.google:
      return LlmChessPlayer(
        config: config,
        color: color,
        random: random,
        client: GeminiClient(apiKey: apiKey, baseUrl: config.effectiveBaseUrl),
      );
    case ProviderKind.openai:
    case ProviderKind.openrouter:
    case ProviderKind.customOpenAi:
      return LlmChessPlayer(
        config: config,
        color: color,
        random: random,
        client: OpenAiCompatibleClient(
          apiKey: apiKey,
          baseUrl: config.effectiveBaseUrl,
          extraHeaders: config.provider == ProviderKind.openrouter
              ? const {
                  'HTTP-Referer': 'https://github.com/',
                  'X-Title': 'AI Chess Arena',
                }
              : const {},
        ),
      );
  }
}

/// A player backed by a language model.
class LlmChessPlayer implements ChessPlayer {
  LlmChessPlayer({
    required this.config,
    required this.color,
    required LlmClient client,
    Random? random,
  })  : _client = client, // ignore: prefer_initializing_formals
        _random = random ?? Random();

  final PlayerConfig config;
  final PieceColor color;
  final LlmClient _client;
  final Random _random;

  @override
  String get label => config.displayName;

  @override
  Future<MoveDecision> chooseMove(
    Game game, {
    void Function(String line)? log,
  }) async {
    final stopwatch = Stopwatch()..start();
    final system = buildSystemPrompt(color, config);
    final messages = <ChatMessage>[
      ChatMessage.user(buildMovePrompt(game, config)),
    ];

    var inputTokens = 0;
    var outputTokens = 0;
    String? lastProblem;
    var attemptedText = '';

    for (var attempt = 0; attempt <= config.maxRetries; attempt++) {
      if (attempt > 0) {
        log?.call('Повтор $attempt/${config.maxRetries}: $lastProblem');
        messages
          ..add(ChatMessage.assistant(attemptedText.isEmpty
              ? '(пустой ответ)'
              : attemptedText))
          ..add(ChatMessage.user(
            buildRetryPrompt(game, attemptedText, lastProblem ?? 'неизвестно'),
          ));
      }

      LlmCompletion completion;
      try {
        completion = await _client.complete(
          LlmRequest(
            model: config.model,
            system: system,
            messages: messages,
            maxTokens: config.maxTokens,
            effort: config.effort,
            temperature: config.temperature,
          ),
        );
      } on LlmException catch (e) {
        lastProblem = e.toString();
        attemptedText = '';
        log?.call('Ошибка запроса: $lastProblem');
        if (!e.retryable && e.statusCode != null && e.statusCode! < 500) {
          // 401/403/404 will not fix themselves — stop early.
          break;
        }
        if (attempt < config.maxRetries) {
          await Future<void>.delayed(
            Duration(milliseconds: 400 * (attempt + 1)),
          );
        }
        continue;
      }

      inputTokens += completion.inputTokens ?? 0;
      outputTokens += completion.outputTokens ?? 0;
      attemptedText = completion.text.trim();

      if (attemptedText.isEmpty) {
        lastProblem = 'пустой ответ модели';
        log?.call(lastProblem);
        continue;
      }

      final extracted = extractMove(attemptedText);
      if (extracted == null) {
        lastProblem = 'в ответе нет хода';
        log?.call('$lastProblem: ${_short(attemptedText)}');
        continue;
      }

      final move = parseMove(game.position, extracted.moveText);
      if (move == null) {
        lastProblem = 'ход "${extracted.moveText}" невозможен в этой позиции';
        log?.call(lastProblem);
        attemptedText = extracted.moveText;
        continue;
      }

      stopwatch.stop();
      log?.call(
        'Ход ${toSan(game.position, move)}'
        '${extracted.reasoning == null ? '' : ' — ${_short(extracted.reasoning!, 160)}'}',
      );
      return MoveDecision(
        move: move,
        reasoning: extracted.reasoning,
        retries: attempt,
        elapsed: stopwatch.elapsed,
        inputTokens: inputTokens == 0 ? null : inputTokens,
        outputTokens: outputTokens == 0 ? null : outputTokens,
      );
    }

    stopwatch.stop();
    return _fallback(
      game,
      stopwatch.elapsed,
      lastProblem ?? 'модель не дала легальный ход',
      inputTokens,
      outputTokens,
      log,
    );
  }

  MoveDecision _fallback(
    Game game,
    Duration elapsed,
    String problem,
    int inputTokens,
    int outputTokens,
    void Function(String)? log,
  ) {
    switch (config.onFailure) {
      case FailurePolicy.randomMove:
        final legal = game.position.legalMoves();
        final move = legal[_random.nextInt(legal.length)];
        log?.call('Подстановка случайного хода ${toSan(game.position, move)} '
            '(причина: $problem)');
        return MoveDecision(
          move: move,
          reasoning: 'Случайный ход вместо ответа модели: $problem',
          retries: config.maxRetries,
          wasFallback: true,
          elapsed: elapsed,
          inputTokens: inputTokens == 0 ? null : inputTokens,
          outputTokens: outputTokens == 0 ? null : outputTokens,
        );
      case FailurePolicy.forfeit:
        throw PlayerFailure(problem, forfeits: true);
      case FailurePolicy.abortGame:
        throw PlayerFailure(problem);
    }
  }

  static String _short(String s, [int limit = 120]) {
    final flat = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= limit ? flat : '${flat.substring(0, limit)}…';
  }

  @override
  void dispose() => _client.close();
}

/// An offline opponent: random moves at depth 0, material search above that.
class LocalPlayer implements ChessPlayer {
  LocalPlayer({required this.config, this.depth = 2, Random? random})
      : _random = random ?? Random();

  final PlayerConfig config;
  final int depth;
  final Random _random;

  @override
  String get label => config.info.title;

  @override
  Future<MoveDecision> chooseMove(
    Game game, {
    void Function(String line)? log,
  }) async {
    final stopwatch = Stopwatch()..start();
    final legal = game.position.legalMoves();
    Move chosen;

    if (depth <= 0) {
      chosen = legal[_random.nextInt(legal.length)];
    } else {
      var bestScore = -1 << 30;
      final best = <Move>[];
      for (final move in legal) {
        final score = -_negamax(game.position.applyMove(move), depth - 1);
        if (score > bestScore) {
          bestScore = score;
          best
            ..clear()
            ..add(move);
        } else if (score == bestScore) {
          best.add(move);
        }
      }
      chosen = best[_random.nextInt(best.length)];
    }

    stopwatch.stop();
    log?.call('Локальный выбор: ${toSan(game.position, chosen)}');
    return MoveDecision(
      move: chosen,
      reasoning: depth <= 0 ? 'Случайный легальный ход' : 'Материальный перебор',
      elapsed: stopwatch.elapsed,
    );
  }

  int _negamax(Position position, int depth) {
    final legal = position.legalMoves();
    if (legal.isEmpty) {
      if (position.inCheck) return -100000; // mated
      return 0; // stalemate
    }
    if (depth == 0) return _evaluate(position);
    var best = -1 << 30;
    for (final move in legal) {
      final score = -_negamax(position.applyMove(move), depth - 1);
      if (score > best) best = score;
    }
    return best;
  }

  /// Material from the point of view of the side to move, plus a nudge
  /// towards having more options.
  int _evaluate(Position position) {
    var score = 0;
    for (final piece in position.squares) {
      if (piece == null) continue;
      final value = piece.kind.value * 100;
      score += piece.color == position.turn ? value : -value;
    }
    return score + position.legalMoves().length;
  }

  @override
  void dispose() {}
}

/// A seat played by a person on this device.
///
/// [chooseMove] waits until the UI calls [submit], so the engine-vs-engine
/// loop in the controller works unchanged for human players.
class HumanPlayer implements ChessPlayer {
  HumanPlayer({this.name = 'Игрок'});

  final String name;
  Completer<Move>? _pending;

  @override
  String get label => name;

  /// True while a move is expected from the interface.
  bool get isWaiting => _pending != null && !_pending!.isCompleted;

  @override
  Future<MoveDecision> chooseMove(
    Game game, {
    void Function(String line)? log,
  }) async {
    final stopwatch = Stopwatch()..start();
    final completer = Completer<Move>();
    _pending = completer;
    try {
      final move = await completer.future;
      stopwatch.stop();
      return MoveDecision(move: move, elapsed: stopwatch.elapsed);
    } finally {
      if (identical(_pending, completer)) _pending = null;
    }
  }

  /// Hands the chosen move to the waiting turn. Returns false if nothing waits.
  bool submit(Move move) {
    final pending = _pending;
    if (pending == null || pending.isCompleted) return false;
    pending.complete(move);
    return true;
  }

  /// Aborts the wait, e.g. when the player resigns or leaves the screen.
  void cancel([String reason = 'ход отменён']) {
    final pending = _pending;
    if (pending == null || pending.isCompleted) return;
    pending.completeError(PlayerFailure(reason));
  }

  @override
  void dispose() => cancel('партия закрыта');
}

/// A seat played by the opponent on the other device.
///
/// It simply waits for a `move` frame to arrive on the link.
class RemotePlayer implements ChessPlayer {
  RemotePlayer({required this.incoming, this.name = 'Соперник'});

  /// Frames from [PeerLink.messages], already filtered to `move` frames by
  /// the caller or filtered here by type.
  final Stream<Move> incoming;
  final String name;

  Completer<Move>? _pending;

  @override
  String get label => name;

  bool get isWaiting => _pending != null && !_pending!.isCompleted;

  @override
  Future<MoveDecision> chooseMove(
    Game game, {
    void Function(String line)? log,
  }) async {
    final stopwatch = Stopwatch()..start();
    final completer = Completer<Move>();
    _pending = completer;

    final subscription = incoming.listen((move) {
      if (completer.isCompleted) return;
      if (game.position.matchLegalMove(move) == null) {
        log?.call('Соперник прислал невозможный ход ${move.uci}');
        return;
      }
      completer.complete(move);
    });

    try {
      final move = await completer.future;
      stopwatch.stop();
      log?.call('Получен ход ${move.uci}');
      return MoveDecision(move: move, elapsed: stopwatch.elapsed);
    } finally {
      await subscription.cancel();
      if (identical(_pending, completer)) _pending = null;
    }
  }

  /// Ends the wait with an error, e.g. when the link drops.
  void fail(String reason) {
    final pending = _pending;
    if (pending == null || pending.isCompleted) return;
    pending.completeError(PlayerFailure(reason));
  }

  @override
  void dispose() => fail('соединение закрыто');
}
