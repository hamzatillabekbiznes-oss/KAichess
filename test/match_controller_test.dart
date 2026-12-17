import 'package:ai_chess/ai/player_config.dart';
import 'package:ai_chess/ai/provider_catalog.dart';
import 'package:ai_chess/chess/game.dart';
import 'package:ai_chess/state/match_controller.dart';
import 'package:ai_chess/state/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_support.dart';

Future<SettingsStore> localStore({
  int games = 1,
  int maxPlies = 120,
  bool swapColors = true,
}) async {
  installFakeStorage();
  final store = SettingsStore();
  await store.load();
  await store.setPlayerA(
      const PlayerConfig(provider: ProviderKind.localGreedy, model: ''));
  await store.setPlayerB(
      const PlayerConfig(provider: ProviderKind.localRandom, model: ''));
  await store.setMatchSettings(MatchSettings(
    gamesTotal: games,
    maxPlies: maxPlies,
    moveDelayMs: 0,
    swapColors: swapColors,
  ));
  return store;
}

void main() {
  setUp(installFakeStorage);
  tearDown(removeFakeStorage);

  test('local providers need no key, so the match is ready', () async {
    final store = await localStore();
    expect(store.isReady, isTrue);
  });

  test('a key is required for a cloud provider', () async {
    installFakeStorage();
    final store = SettingsStore();
    await store.load();
    await store.setPlayerA(
        const PlayerConfig(provider: ProviderKind.anthropic));
    expect(store.isReady, isFalse);
    await store.setApiKey(ProviderKind.anthropic, 'sk-ant-test');
    await store.setPlayerB(
        const PlayerConfig(provider: ProviderKind.localRandom));
    expect(store.isReady, isTrue);
    expect(store.apiKeyFor(ProviderKind.anthropic), 'sk-ant-test');
  });

  test('plays a whole game to a real ending', () async {
    final store = await localStore(maxPlies: 200);
    final controller = MatchController(store);

    await controller.start();

    expect(controller.status, MatchStatus.finished);
    expect(controller.game.isOver, isTrue);
    expect(controller.game.ply, greaterThan(2));
    expect(controller.records, hasLength(1));
    expect(
      controller.scoreA + controller.scoreB + controller.draws,
      1,
    );

    final pgn = controller.seriesPgn();
    expect(pgn, contains('[Result "${controller.records.first.result.score}"]'));
    controller.dispose();
  });

  test('plays a two-game series and swaps colours', () async {
    final store = await localStore(games: 2, maxPlies: 120);
    final controller = MatchController(store);

    expect(controller.aIsWhite, isTrue);
    await controller.start();

    expect(controller.records, hasLength(2));
    expect(controller.gameIndex, 2);
    expect(controller.aIsWhite, isFalse); // swapped for game 2
    expect(
      controller.scoreA + controller.scoreB + controller.draws,
      2,
    );
    controller.dispose();
  });

  test('the ply limit ends the game as a draw', () async {
    final store = await localStore(maxPlies: 8);
    final controller = MatchController(store);

    await controller.start();

    expect(controller.game.ply, 8);
    expect(controller.game.result.ending, GameEnding.moveLimit);
    expect(controller.draws, 1);
    controller.dispose();
  });

  test('a bad FEN falls back to the start position and is logged', () async {
    final store = await localStore(maxPlies: 4);
    await store.setMatchSettings(
      store.matchSettings.copyWith(startFen: 'not a fen'),
    );
    final controller = MatchController(store);

    await controller.start();

    expect(controller.game.startPosition.toFen(), contains('rnbqkbnr'));
    expect(controller.log.any((e) => e.isError), isTrue);
    controller.dispose();
  });

  test('reset clears the board and the score', () async {
    final store = await localStore(maxPlies: 6);
    final controller = MatchController(store);
    await controller.start();
    expect(controller.records, isNotEmpty);

    controller.resetSeries();

    expect(controller.records, isEmpty);
    expect(controller.game.ply, 0);
    expect(controller.scoreA, 0);
    expect(controller.status, MatchStatus.idle);
    controller.dispose();
  });
}
