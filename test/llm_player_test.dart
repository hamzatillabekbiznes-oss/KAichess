import 'package:ai_chess/ai/chess_player.dart';
import 'package:ai_chess/ai/llm_client.dart';
import 'package:ai_chess/ai/player_config.dart';
import 'package:ai_chess/ai/provider_catalog.dart';
import 'package:ai_chess/chess/game.dart';
import 'package:ai_chess/chess/position.dart';
import 'package:ai_chess/chess/types.dart';
import 'package:flutter_test/flutter_test.dart';

/// Replays a scripted list of answers, one per call.
class ScriptedClient implements LlmClient {
  ScriptedClient(this.answers);

  final List<Object> answers; // String reply, or LlmException to throw
  final List<LlmRequest> requests = [];
  int closed = 0;

  @override
  Future<LlmCompletion> complete(LlmRequest request) async {
    requests.add(request);
    final index = requests.length - 1;
    final answer =
        index < answers.length ? answers[index] : answers.last;
    if (answer is LlmException) throw answer;
    return LlmCompletion(
      text: answer as String,
      inputTokens: 10,
      outputTokens: 5,
    );
  }

  @override
  void close() => closed++;
}

LlmChessPlayer player(ScriptedClient client, {PlayerConfig? config}) =>
    LlmChessPlayer(
      config: config ??
          const PlayerConfig(provider: ProviderKind.anthropic, maxRetries: 2),
      color: PieceColor.white,
      client: client,
    );

void main() {
  test('accepts a valid first answer', () async {
    final client = ScriptedClient(['{"move": "e4", "reasoning": "Centre."}']);
    final decision = await player(client).chooseMove(Game());

    expect(decision.move.uci, 'e2e4');
    expect(decision.reasoning, 'Centre.');
    expect(decision.retries, 0);
    expect(decision.wasFallback, isFalse);
    expect(decision.inputTokens, 10);
    expect(client.requests.length, 1);
  });

  test('the prompt carries the FEN and the legal moves', () async {
    final client = ScriptedClient(['{"move": "d4"}']);
    await player(client).chooseMove(Game());

    final request = client.requests.single;
    expect(request.system, contains('White'));
    expect(request.messages.single.text, contains('rnbqkbnr/pppppppp'));
    expect(request.messages.single.text, contains('Legal moves (20)'));
  });

  test('re-asks after an illegal move and succeeds', () async {
    final client = ScriptedClient([
      '{"move": "e5"}', // not legal for White on move 1
      '{"move": "Nf3"}',
    ]);
    final logs = <String>[];
    final decision = await player(client).chooseMove(Game(), log: logs.add);

    expect(decision.move.uci, 'g1f3');
    expect(decision.retries, 1);
    expect(decision.wasFallback, isFalse);
    expect(client.requests.length, 2);
    // The retry message restates the position and the legal moves.
    expect(client.requests.last.messages.length, 3);
    expect(client.requests.last.messages.last.text, contains('only legal moves'));
    expect(logs.any((l) => l.contains('невозможен')), isTrue);
  });

  test('falls back to a random legal move when every retry fails', () async {
    final client = ScriptedClient(['nonsense without a move']);
    final decision = await player(client).chooseMove(Game());

    expect(decision.wasFallback, isTrue);
    expect(decision.retries, 2);
    expect(Game().position.matchLegalMove(decision.move), isNotNull);
    expect(client.requests.length, 3); // initial + 2 retries
  });

  test('forfeit policy throws instead of substituting', () async {
    final client = ScriptedClient(['no move here']);
    final forfeiting = player(
      client,
      config: const PlayerConfig(
        provider: ProviderKind.anthropic,
        maxRetries: 0,
        onFailure: FailurePolicy.forfeit,
      ),
    );

    await expectLater(
      forfeiting.chooseMove(Game()),
      throwsA(isA<PlayerFailure>()
          .having((e) => e.forfeits, 'forfeits', isTrue)),
    );
  });

  test('stops early on an auth error rather than burning retries', () async {
    final client = ScriptedClient([
      LlmException('invalid key', statusCode: 401),
    ]);
    final decision = await player(client).chooseMove(Game());

    expect(client.requests.length, 1);
    expect(decision.wasFallback, isTrue);
  });

  test('retries a 429 and then succeeds', () async {
    final client = ScriptedClient([
      LlmException('slow down', statusCode: 429, retryable: true),
      '{"move": "c4"}',
    ]);
    final decision = await player(client).chooseMove(Game());

    expect(decision.move.uci, 'c2c4');
    expect(client.requests.length, 2);
  });

  test('local players always produce a legal move', () async {
    for (final depth in [0, 2]) {
      final local = LocalPlayer(
        config: const PlayerConfig(provider: ProviderKind.localGreedy),
        depth: depth,
      );
      final game = Game();
      final decision = await local.chooseMove(game);
      expect(game.position.matchLegalMove(decision.move), isNotNull);
    }
  });

  test('greedy player takes a free queen', () async {
    final local = LocalPlayer(
      config: const PlayerConfig(provider: ProviderKind.localGreedy),
      depth: 2,
    );
    // White rook on a1 can capture an undefended black queen on a8.
    final game = Game(
      start: PositionHelper.fen('q6k/8/8/8/8/8/5PPP/R5K1 w - - 0 1'),
    );
    final decision = await local.chooseMove(game);
    expect(decision.move.uci, 'a1a8');
  });
}

/// Small helper so the test reads cleanly.
class PositionHelper {
  static Position fen(String value) => Position.fromFen(value);
}
