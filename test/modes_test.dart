import 'dart:async';

import 'package:ai_chess/ai/player_config.dart';
import 'package:ai_chess/ai/provider_catalog.dart';
import 'package:ai_chess/chess/game.dart';
import 'package:ai_chess/chess/move.dart';
import 'package:ai_chess/chess/san.dart';
import 'package:ai_chess/chess/types.dart';
import 'package:ai_chess/net/peer_link.dart';
import 'package:ai_chess/state/match_controller.dart';
import 'package:ai_chess/state/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Future<SettingsStore> freshStore() async {
  final store = SettingsStore();
  await store.load();
  await store.setPlayerA(
      const PlayerConfig(provider: ProviderKind.localGreedy, model: ''));
  await store.setPlayerB(
      const PlayerConfig(provider: ProviderKind.localRandom, model: ''));
  await store.setMatchSettings(const MatchSettings(moveDelayMs: 0));
  return store;
}

Future<void> waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
  String what = 'condition',
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Timed out waiting for $what');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Plays [san] for whichever human seat is waiting.
Future<void> humanPlays(MatchController controller, String san) async {
  await waitUntil(() => controller.awaitsHumanMove, what: 'human turn ($san)');
  final move = parseMove(controller.game.position, san);
  expect(move, isNotNull, reason: san);
  expect(controller.submitHumanMove(move!), isTrue, reason: san);
}

void main() {
  setUp(installFakeStorage);
  tearDown(removeFakeStorage);

  group('two players on one device', () {
    test('needs nothing to start and accepts moves from the board', () async {
      final controller = MatchController(await freshStore())
        ..setupLocal(GameMode.humanVsHuman);

      expect(controller.isReady, isTrue);
      expect(controller.seatKindFor(PieceColor.white), SeatKind.human);
      expect(controller.seatKindFor(PieceColor.black), SeatKind.human);
      expect(controller.nameFor(PieceColor.white), 'Игрок 1');

      final running = controller.start();
      for (final san in ['f3', 'e5', 'g4', 'Qh4']) {
        await humanPlays(controller, san);
      }
      await running;

      expect(controller.game.result.ending, GameEnding.checkmate);
      expect(controller.game.result.winner, PieceColor.black);
      expect(controller.records, hasLength(1));
      controller.dispose();
    });

    test('rejects an illegal move from the board', () async {
      final controller = MatchController(await freshStore())
        ..setupLocal(GameMode.humanVsHuman);
      unawaited(controller.start());
      await waitUntil(() => controller.awaitsHumanMove);

      expect(controller.submitHumanMove(Move.fromUci('e2e5')!), isFalse);
      expect(controller.game.ply, 0);
      controller.dispose();
    });

    test('takes a move back', () async {
      final controller = MatchController(await freshStore())
        ..setupLocal(GameMode.humanVsHuman);
      unawaited(controller.start());

      await humanPlays(controller, 'e4');
      await waitUntil(() => controller.game.ply == 1);
      expect(controller.canTakeBack, isTrue);

      await controller.takeBack();
      expect(controller.game.ply, 0);
      expect(controller.game.position.turn, PieceColor.white);

      // The board is live again for White.
      await humanPlays(controller, 'd4');
      await waitUntil(() => controller.game.ply == 1);
      expect(controller.game.history.single.san, 'd4');
      controller.dispose();
    });

    test('resignation ends the game', () async {
      final controller = MatchController(await freshStore())
        ..setupLocal(GameMode.humanVsHuman);
      unawaited(controller.start());
      await waitUntil(() => controller.awaitsHumanMove);

      controller.resign(PieceColor.white);

      expect(controller.game.result.ending, GameEnding.resignation);
      expect(controller.game.result.winner, PieceColor.black);
      expect(controller.status, MatchStatus.finished);
      controller.dispose();
    });
  });

  group('human against an engine', () {
    test('the engine answers the human move', () async {
      final controller = MatchController(await freshStore())
        ..setupLocal(GameMode.humanVsAi, humanColor: PieceColor.white);

      expect(controller.seatKindFor(PieceColor.white), SeatKind.human);
      expect(controller.seatKindFor(PieceColor.black), SeatKind.ai);
      expect(controller.isReady, isTrue); // local engine needs no key

      unawaited(controller.start());
      await humanPlays(controller, 'e4');
      await waitUntil(() => controller.game.ply >= 2,
          what: 'the engine to reply');

      expect(controller.game.history.first.san, 'e4');
      expect(controller.game.history[1].by, PieceColor.black);
      controller.dispose();
    });

    test('taking back returns the turn to the human', () async {
      final controller = MatchController(await freshStore())
        ..setupLocal(GameMode.humanVsAi, humanColor: PieceColor.white);
      unawaited(controller.start());

      await humanPlays(controller, 'e4');
      await waitUntil(() => controller.game.ply >= 2);

      await controller.takeBack(); // drops both plies
      expect(controller.game.ply, 0);
      expect(controller.game.position.turn, PieceColor.white);
      controller.dispose();
    });
  });

  group('online over a direct link', () {
    late PeerLink hostLink;
    late PeerLink guestLink;
    late MatchController whiteSide;
    late MatchController blackSide;

    setUp(() async {
      hostLink = PeerLink();
      guestLink = PeerLink();
      await hostLink.host(port: 0, name: 'Хост', extra: {'hostColor': 'white'});
      await guestLink.connect('127.0.0.1', port: hostLink.boundPort,
          name: 'Гость');
      await waitUntil(() => hostLink.isConnected && guestLink.isConnected);

      whiteSide = MatchController(await freshStore())
        ..setupOnline(
          link: hostLink,
          localColor: PieceColor.white,
          opponentName: 'Гость',
        );
      blackSide = MatchController(await freshStore())
        ..setupOnline(
          link: guestLink,
          localColor: PieceColor.black,
          opponentName: 'Хост',
        );
    });

    tearDown(() async {
      whiteSide.dispose();
      blackSide.dispose();
      await hostLink.close();
      await guestLink.close();
      hostLink.dispose();
      guestLink.dispose();
    });

    test('seats are mirrored on the two devices', () {
      expect(whiteSide.seatKindFor(PieceColor.white), SeatKind.human);
      expect(whiteSide.seatKindFor(PieceColor.black), SeatKind.remote);
      expect(blackSide.seatKindFor(PieceColor.white), SeatKind.remote);
      expect(blackSide.seatKindFor(PieceColor.black), SeatKind.human);
      expect(whiteSide.isReady, isTrue);
    });

    test('moves cross the link in both directions', () async {
      unawaited(whiteSide.start());
      unawaited(blackSide.start());

      await humanPlays(whiteSide, 'e4');
      await waitUntil(() => blackSide.game.ply == 1,
          what: 'White\'s move to arrive');
      expect(blackSide.game.history.single.san, 'e4');

      await humanPlays(blackSide, 'c5');
      await waitUntil(() => whiteSide.game.ply == 2,
          what: 'Black\'s reply to arrive');
      expect(whiteSide.game.history.last.san, 'c5');

      expect(whiteSide.game.position.toFen(), blackSide.game.position.toFen());
    });

    test('resignation reaches the other device', () async {
      unawaited(whiteSide.start());
      unawaited(blackSide.start());
      await waitUntil(() => whiteSide.awaitsHumanMove);

      blackSide.resign(PieceColor.black);

      await waitUntil(() => whiteSide.game.isOver,
          what: 'the resignation to arrive');
      expect(whiteSide.game.result.ending, GameEnding.resignation);
      expect(whiteSide.game.result.winner, PieceColor.white);
    });

    test('a draw offer is relayed and can be accepted', () async {
      unawaited(whiteSide.start());
      unawaited(blackSide.start());
      await waitUntil(() => whiteSide.awaitsHumanMove);

      blackSide.offerDraw();
      await waitUntil(() => whiteSide.drawOffered, what: 'the draw offer');

      whiteSide.answerDraw(true);
      expect(whiteSide.game.isOver, isTrue);
      expect(whiteSide.game.result.isDraw, isTrue);

      await waitUntil(() => blackSide.game.isOver, what: 'the acceptance');
      expect(blackSide.game.result.isDraw, isTrue);
    });

    test('losing the link ends the game with an error', () async {
      unawaited(whiteSide.start());
      unawaited(blackSide.start());
      await humanPlays(whiteSide, 'e4');
      await waitUntil(() => blackSide.game.ply == 1);

      // White now waits for Black's move; pull the plug instead.
      await guestLink.close();
      await waitUntil(() => whiteSide.game.isOver,
          what: 'the dropped link to end the game');
      expect(whiteSide.game.result.ending, GameEnding.providerError);
      expect(whiteSide.error, isNotNull);
    });
  });
}
