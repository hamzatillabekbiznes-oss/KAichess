import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ai/chess_player.dart';
import '../ai/player_config.dart';
import '../chess/game.dart';
import '../chess/move.dart';
import '../chess/position.dart';
import '../chess/types.dart';
import '../net/peer_link.dart';
import 'settings_store.dart';

enum MatchStatus { idle, thinking, paused, finished }

/// Who sits behind one side of the board.
enum SeatKind { ai, human, remote }

enum GameMode {
  aiVsAi('ИИ против ИИ'),
  humanVsAi('Человек против ИИ'),
  humanVsHuman('Два игрока на устройстве'),
  online('Онлайн против человека');

  const GameMode(this.label);
  final String label;

  bool get hasAi => this == aiVsAi || this == humanVsAi;
  bool get hasHuman => this != aiVsAi;
  bool get isLocalOnly => this != online;
}

/// One finished game of a series.
class GameRecord {
  GameRecord({
    required this.index,
    required this.whiteName,
    required this.blackName,
    required this.result,
    required this.pgn,
    required this.plies,
  });

  final int index;
  final String whiteName;
  final String blackName;
  final GameResult result;
  final String pgn;
  final int plies;
}

/// A line in the activity log.
class LogEntry {
  LogEntry(this.text, {this.color, this.isError = false})
      : time = DateTime.now();

  final String text;
  final PieceColor? color;
  final bool isError;
  final DateTime time;
}

/// Drives a game: picks the player for each side, applies moves, keeps score.
///
/// The same loop serves every mode, because an AI, a person at the device and
/// a remote opponent all implement [ChessPlayer].
class MatchController extends ChangeNotifier {
  MatchController(this.settings);

  final SettingsStore settings;

  GameMode _mode = GameMode.aiVsAi;

  /// The colour played by the person at this device (human/online modes).
  PieceColor _localColor = PieceColor.white;
  PeerLink? _link;
  StreamSubscription<PeerMessage>? _linkMessages;
  VoidCallback? _linkStateListener;
  String _opponentName = 'Соперник';

  Game _game = Game();
  MatchStatus _status = MatchStatus.idle;
  final List<LogEntry> _log = [];
  final List<GameRecord> _records = [];

  /// True when player A has the white pieces in the current game.
  bool _aIsWhite = true;
  int _gameIndex = 1;
  int _scoreA = 0;
  int _scoreB = 0;
  int _draws = 0;

  ChessPlayer? _white;
  ChessPlayer? _black;
  bool _stopRequested = false;
  bool _pauseRequested = false;
  int _runToken = 0;
  Move? _lastMove;
  String? _error;
  bool _drawOffered = false;

  // ------------------------------------------------------------- Read-only

  GameMode get mode => _mode;
  PieceColor get localColor => _localColor;
  PeerLink? get link => _link;
  String get opponentName => _opponentName;
  Game get game => _game;
  MatchStatus get status => _status;
  List<LogEntry> get log => List.unmodifiable(_log);
  List<GameRecord> get records => List.unmodifiable(_records);
  bool get aIsWhite => _aIsWhite;
  int get gameIndex => _gameIndex;
  int get scoreA => _scoreA;
  int get scoreB => _scoreB;
  int get draws => _draws;
  Move? get lastMove => _lastMove;
  String? get error => _error;

  /// The opponent has offered a draw and is waiting for an answer.
  bool get drawOffered => _drawOffered;

  bool get isRunning =>
      _status == MatchStatus.thinking || _status == MatchStatus.paused;

  int get gamesTotal =>
      _mode == GameMode.aiVsAi ? settings.matchSettings.gamesTotal : 1;

  int get _moveDelayMs =>
      _mode == GameMode.aiVsAi ? settings.matchSettings.moveDelayMs : 0;

  int get _maxPlies =>
      _mode == GameMode.aiVsAi ? settings.matchSettings.maxPlies : 1000;

  SeatKind seatKindFor(PieceColor color) {
    switch (_mode) {
      case GameMode.aiVsAi:
        return SeatKind.ai;
      case GameMode.humanVsHuman:
        return SeatKind.human;
      case GameMode.humanVsAi:
        return color == _localColor ? SeatKind.human : SeatKind.ai;
      case GameMode.online:
        return color == _localColor ? SeatKind.human : SeatKind.remote;
    }
  }

  /// The AI configuration behind [color], or null when nobody there is an AI.
  PlayerConfig? aiConfigFor(PieceColor color) {
    switch (_mode) {
      case GameMode.aiVsAi:
        final isA = (color == PieceColor.white) == _aIsWhite;
        return isA ? settings.playerA : settings.playerB;
      case GameMode.humanVsAi:
        return color == _localColor ? null : settings.playerA;
      case GameMode.humanVsHuman:
      case GameMode.online:
        return null;
    }
  }

  String nameFor(PieceColor color) {
    switch (seatKindFor(color)) {
      case SeatKind.ai:
        final config = aiConfigFor(color);
        return config?.displayName ?? 'ИИ';
      case SeatKind.human:
        if (_mode == GameMode.humanVsHuman) {
          return color == PieceColor.white ? 'Игрок 1' : 'Игрок 2';
        }
        return 'Вы';
      case SeatKind.remote:
        return _opponentName.isEmpty ? 'Соперник' : _opponentName;
    }
  }

  String get whiteName => nameFor(PieceColor.white);
  String get blackName => nameFor(PieceColor.black);

  /// Name of the side to move, for the status line.
  String get thinkingName => nameFor(_game.position.turn);

  /// Whether the interface should accept taps on the board right now.
  bool get awaitsHumanMove {
    if (_game.isOver || _status != MatchStatus.thinking) return false;
    if (seatKindFor(_game.position.turn) != SeatKind.human) return false;
    final player = _game.position.turn == PieceColor.white ? _white : _black;
    return player is HumanPlayer && player.isWaiting;
  }

  /// Everything needed to start: keys for AI seats, a live link when online.
  bool get isReady {
    switch (_mode) {
      case GameMode.aiVsAi:
        return settings.hasKeyFor(settings.playerA.provider) &&
            settings.hasKeyFor(settings.playerB.provider);
      case GameMode.humanVsAi:
        return settings.hasKeyFor(settings.playerA.provider);
      case GameMode.humanVsHuman:
        return true;
      case GameMode.online:
        return _link?.isConnected ?? false;
    }
  }

  List<String> get missingRequirements {
    final missing = <String>[];
    if (_mode == GameMode.aiVsAi || _mode == GameMode.humanVsAi) {
      if (!settings.hasKeyFor(settings.playerA.provider)) {
        missing.add('ключ ${settings.playerA.info.title}');
      }
    }
    if (_mode == GameMode.aiVsAi &&
        !settings.hasKeyFor(settings.playerB.provider)) {
      missing.add('ключ ${settings.playerB.info.title}');
    }
    if (_mode == GameMode.online && !(_link?.isConnected ?? false)) {
      missing.add('соединение с соперником');
    }
    return missing;
  }

  // --------------------------------------------------------------- Set-up

  /// Configures a local mode (no network).
  void setupLocal(GameMode mode, {PieceColor humanColor = PieceColor.white}) {
    _detachLink();
    _mode = mode;
    _localColor = humanColor;
    resetSeries();
  }

  /// Configures an online game over an established [link].
  void setupOnline({
    required PeerLink link,
    required PieceColor localColor,
    String opponentName = 'Соперник',
  }) {
    _detachLink();
    _mode = GameMode.online;
    _localColor = localColor;
    _opponentName = opponentName;
    _link = link;
    _linkMessages = link.messages.listen(_onPeerMessage);
    _linkStateListener = () {
      if (!link.isConnected && isRunning) {
        _onLinkLost(link.errorText ?? 'соединение разорвано');
      }
      notifyListeners();
    };
    link.addListener(_linkStateListener!);
    resetSeries();
  }

  void _detachLink() {
    _linkMessages?.cancel();
    _linkMessages = null;
    final link = _link;
    final listener = _linkStateListener;
    if (link != null && listener != null) link.removeListener(listener);
    _linkStateListener = null;
    _link = null;
  }

  // ----------------------------------------------------------- Game flow

  void _addLog(String text, {PieceColor? color, bool isError = false}) {
    _log.add(LogEntry(text, color: color, isError: isError));
    if (_log.length > 500) _log.removeRange(0, _log.length - 500);
  }

  Position _startingPosition() {
    if (_mode != GameMode.aiVsAi) return Position.initial();
    final fen = settings.matchSettings.startFen.trim();
    if (fen.isEmpty) return Position.initial();
    try {
      return Position.fromFen(fen);
    } catch (e) {
      _addLog('Некорректный FEN, взята стандартная позиция: $e', isError: true);
      return Position.initial();
    }
  }

  /// Clears the board and the series score.
  void resetSeries() {
    _stopRequested = true;
    _runToken++;
    _disposePlayers();
    _game = Game(start: _startingPosition());
    _records.clear();
    _log.clear();
    _gameIndex = 1;
    _scoreA = 0;
    _scoreB = 0;
    _draws = 0;
    _aIsWhite = true;
    _lastMove = null;
    _error = null;
    _drawOffered = false;
    _status = MatchStatus.idle;
    notifyListeners();
  }

  /// Starts (or restarts) play from the current settings.
  ///
  /// The future completes when play stops — the series ends, the game is
  /// paused or stopped — so human modes should not await it.
  Future<void> start() async {
    if (isRunning) return;
    _error = null;
    _stopRequested = false;
    _pauseRequested = false;
    final token = ++_runToken;

    if (_game.isOver || _game.ply == 0) {
      _disposePlayers();
      _game = Game(start: _startingPosition());
      _lastMove = null;
    }
    _addLog('Партия $_gameIndex: белые — $whiteName, чёрные — $blackName');
    await _runLoop(token);
  }

  void pause() {
    if (_status != MatchStatus.thinking) return;
    _pauseRequested = true;
    _addLog('Пауза после текущего хода');
    notifyListeners();
  }

  Future<void> resume() async {
    if (_status != MatchStatus.paused) return;
    _pauseRequested = false;
    final token = ++_runToken;
    _addLog('Продолжаем');
    await _runLoop(token);
  }

  void stop() {
    if (!isRunning) return;
    _stopRequested = true;
    _pauseRequested = false;
    _runToken++;
    _disposePlayers();
    if (!_game.isOver) {
      _game.finish(const GameResult(GameEnding.aborted));
    }
    _status = MatchStatus.finished;
    _addLog('Партия остановлена');
    notifyListeners();
  }

  Future<void> _runLoop(int token) async {
    while (true) {
      if (_stopRequested || token != _runToken) return;

      if (_game.isOver) {
        _finishGame();
        if (_gameIndex >= gamesTotal) {
          _status = MatchStatus.finished;
          if (_mode == GameMode.aiVsAi && gamesTotal > 1) {
            _addLog('Матч завершён. Счёт — '
                'A $_scoreA : B $_scoreB (ничьих $_draws)');
          }
          _disposePlayers();
          notifyListeners();
          return;
        }
        _startNextGame();
        continue;
      }

      if (_pauseRequested) {
        _status = MatchStatus.paused;
        notifyListeners();
        return;
      }

      _status = MatchStatus.thinking;
      notifyListeners();

      final moved = await _playOneMove(token);
      if (!moved || token != _runToken) return;

      if (_moveDelayMs > 0 && !_game.isOver) {
        await Future<void>.delayed(Duration(milliseconds: _moveDelayMs));
      }
    }
  }

  void _startNextGame() {
    _gameIndex++;
    if (_mode == GameMode.aiVsAi && settings.matchSettings.swapColors) {
      _aIsWhite = !_aIsWhite;
    }
    _disposePlayers();
    _game = Game(start: _startingPosition());
    _lastMove = null;
    _drawOffered = false;
    _addLog('Партия $_gameIndex: белые — $whiteName, чёрные — $blackName');
    notifyListeners();
  }

  void _finishGame() {
    if (_records.any((r) => r.index == _gameIndex)) return;

    _records.add(GameRecord(
      index: _gameIndex,
      whiteName: whiteName,
      blackName: blackName,
      result: _game.result,
      pgn: _game.toPgn(
        whiteName: whiteName,
        blackName: blackName,
        round: '$_gameIndex',
      ),
      plies: _game.ply,
    ));

    final winner = _game.result.winner;
    if (winner == null) {
      _draws++;
    } else if ((winner == PieceColor.white) == _aIsWhite) {
      _scoreA++;
    } else {
      _scoreB++;
    }
    _addLog('Итог партии $_gameIndex: ${_game.result.label}');
  }

  ChessPlayer _playerFor(PieceColor color) {
    final existing = color == PieceColor.white ? _white : _black;
    if (existing != null) return existing;

    final ChessPlayer player;
    switch (seatKindFor(color)) {
      case SeatKind.human:
        player = HumanPlayer(name: nameFor(color));
      case SeatKind.remote:
        player = RemotePlayer(
          name: nameFor(color),
          incoming: _link == null
              ? const Stream<Move>.empty()
              : _link!.messages
                  .where((m) => m.type == PeerMessageType.move)
                  .map((m) => Move.fromUci('${m.data['uci']}'))
                  .where((m) => m != null)
                  .cast<Move>(),
        );
      case SeatKind.ai:
        final config = aiConfigFor(color)!;
        player = createPlayer(
          config: config,
          apiKey: settings.apiKeyFor(config.provider),
          color: color,
        );
    }

    if (color == PieceColor.white) {
      _white = player;
    } else {
      _black = player;
    }
    return player;
  }

  Future<bool> _playOneMove(int token) async {
    final color = _game.position.turn;
    final player = _playerFor(color);
    final isHuman = player is HumanPlayer;

    if (isHuman) notifyListeners(); // let the board become tappable

    try {
      final decision = await player.chooseMove(
        _game,
        log: (line) {
          if (token != _runToken) return;
          _addLog('${color.labelRu}: $line', color: color);
          notifyListeners();
        },
      );
      if (token != _runToken || _stopRequested) return false;

      final played = _game.play(
        decision.move,
        reasoning: decision.reasoning,
        model: player.label,
        elapsed: decision.elapsed,
        retries: decision.retries,
        wasFallback: decision.wasFallback,
        inputTokens: decision.inputTokens,
        outputTokens: decision.outputTokens,
      );
      _lastMove = played.move;
      _drawOffered = false;

      // Relay our own move to the other device.
      if (_mode == GameMode.online && color == _localColor) {
        _link?.send(PeerMessage(PeerMessageType.move, {
          'uci': played.move.uci,
          'ply': _game.ply,
        }));
      }

      if (!_game.isOver && _game.ply >= _maxPlies) {
        _game.finish(const GameResult(GameEnding.moveLimit));
      }
      notifyListeners();
      return true;
    } on PlayerFailure catch (e) {
      if (token != _runToken) return false;
      _addLog('${color.labelRu}: ${e.message}', color: color, isError: true);
      if (e.forfeits) {
        _game.finish(GameResult(
          GameEnding.illegalMove,
          winner: color.opposite,
          detail: e.message,
        ));
        notifyListeners();
        return true;
      }
      _game.finish(GameResult(GameEnding.providerError, detail: e.message));
      _error = e.message;
      _status = MatchStatus.finished;
      _disposePlayers();
      notifyListeners();
      return false;
    } catch (e) {
      if (token != _runToken) return false;
      _error = e.toString();
      _addLog('Непредвиденная ошибка: $e', color: color, isError: true);
      _game.finish(GameResult(GameEnding.providerError, detail: e.toString()));
      _status = MatchStatus.finished;
      _disposePlayers();
      notifyListeners();
      return false;
    }
  }

  // ------------------------------------------------------- Human commands

  /// Hands a move from the board to whichever human seat is waiting.
  bool submitHumanMove(Move move) {
    if (_game.position.matchLegalMove(move) == null) return false;
    for (final player in [_white, _black]) {
      if (player is HumanPlayer && player.isWaiting) {
        return player.submit(move);
      }
    }
    return false;
  }

  /// Whether taking a move back is possible right now.
  bool get canTakeBack =>
      _mode.isLocalOnly &&
      _mode != GameMode.aiVsAi &&
      _game.ply > 0 &&
      !_game.isOver;

  /// Takes back one move in two-player mode, two against an AI, so the board
  /// comes back to the person who asked.
  Future<void> takeBack() async {
    if (!canTakeBack) return;
    final plies = _mode == GameMode.humanVsAi
        ? (_game.history.last.by == _localColor ? 1 : 2)
        : 1;

    _runToken++;
    _disposePlayers();
    _game.takeBack(plies);
    _lastMove = _game.history.isEmpty ? null : _game.history.last.move;
    _addLog('Ход назад (−$plies)');

    if (_status == MatchStatus.thinking) {
      final token = ++_runToken;
      notifyListeners();
      unawaited(_runLoop(token)); // the board must stay responsive
    } else {
      notifyListeners();
    }
  }

  /// The given side gives up.
  void resign(PieceColor color) {
    if (_game.isOver) return;
    if (_mode == GameMode.online && color == _localColor) {
      _link?.send(PeerMessage(PeerMessageType.resign));
    }
    _runToken++;
    _disposePlayers();
    _game.finish(GameResult(
      GameEnding.resignation,
      winner: color.opposite,
      detail: '${nameFor(color)} сдался',
    ));
    _finishGame();
    _status = MatchStatus.finished;
    notifyListeners();
  }

  /// Starts another game in the same pairing, keeping the score.
  ///
  /// Returns as soon as the new game is running, not when it ends.
  Future<void> rematch({bool notifyPeer = true}) async {
    if (_mode == GameMode.online && notifyPeer) {
      _link?.send(PeerMessage(PeerMessageType.rematch));
    }
    _runToken++;
    _disposePlayers();
    _gameIndex++;
    _game = Game(start: _startingPosition());
    _lastMove = null;
    _drawOffered = false;
    _error = null;
    _stopRequested = false;
    _pauseRequested = false;
    _addLog('Новая партия: белые — $whiteName, чёрные — $blackName');
    final token = ++_runToken;
    unawaited(_runLoop(token));
  }

  // -------------------------------------------------------- Online extras

  void offerDraw() {
    if (_mode != GameMode.online || _game.isOver) return;
    _link?.send(PeerMessage(PeerMessageType.drawOffer));
    _addLog('Предложена ничья');
    notifyListeners();
  }

  void answerDraw(bool accept) {
    if (!_drawOffered) return;
    _drawOffered = false;
    _link?.send(PeerMessage(
      accept ? PeerMessageType.drawAccept : PeerMessageType.drawDecline,
    ));
    if (accept) {
      _endAsAgreedDraw();
    } else {
      _addLog('Ничья отклонена');
      notifyListeners();
    }
  }

  void _endAsAgreedDraw() {
    _runToken++;
    _disposePlayers();
    _game.finish(const GameResult(
      GameEnding.stalemate,
      detail: 'Ничья по соглашению',
    ));
    _finishGame();
    _status = MatchStatus.finished;
    _addLog('Ничья по соглашению');
    notifyListeners();
  }

  void _onPeerMessage(PeerMessage message) {
    switch (message.type) {
      case PeerMessageType.resign:
        if (_game.isOver) return;
        _runToken++;
        _disposePlayers();
        _game.finish(GameResult(
          GameEnding.resignation,
          winner: _localColor,
          detail: '$_opponentName сдался',
        ));
        _finishGame();
        _status = MatchStatus.finished;
        _addLog('Соперник сдался');
        notifyListeners();
      case PeerMessageType.drawOffer:
        _drawOffered = true;
        _addLog('Соперник предлагает ничью');
        notifyListeners();
      case PeerMessageType.drawAccept:
        _endAsAgreedDraw();
      case PeerMessageType.drawDecline:
        _addLog('Соперник отклонил ничью');
        notifyListeners();
      case PeerMessageType.rematch:
        _link?.send(PeerMessage(PeerMessageType.rematchAck));
        _addLog('Соперник предлагает сыграть ещё');
        unawaited(rematch(notifyPeer: false));
      case PeerMessageType.bye:
        _onLinkLost('соперник вышел');
      default:
        break; // moves are consumed by RemotePlayer
    }
  }

  void _onLinkLost(String reason) {
    for (final player in [_white, _black]) {
      if (player is RemotePlayer) player.fail(reason);
    }
    _addLog('Связь потеряна: $reason', isError: true);
    notifyListeners();
  }

  // ------------------------------------------------------------- Export

  /// PGN of every game played so far, including the current one.
  String seriesPgn() {
    final buffer = StringBuffer();
    for (final record in _records) {
      buffer
        ..writeln(record.pgn)
        ..writeln();
    }
    if (_game.ply > 0 && _records.every((r) => r.index != _gameIndex)) {
      buffer.writeln(_game.toPgn(
        whiteName: whiteName,
        blackName: blackName,
        round: '$_gameIndex',
      ));
    }
    return buffer.toString().trim();
  }

  void _disposePlayers() {
    _white?.dispose();
    _black?.dispose();
    _white = null;
    _black = null;
  }

  @override
  void dispose() {
    _stopRequested = true;
    _runToken++;
    _detachLink();
    _disposePlayers();
    super.dispose();
  }
}
