import 'package:ai_chess/chess/game.dart';
import 'package:ai_chess/chess/move.dart';
import 'package:ai_chess/chess/position.dart';
import 'package:ai_chess/chess/san.dart';
import 'package:ai_chess/chess/squares.dart';
import 'package:ai_chess/chess/types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FEN round-trip', () {
    test('start position', () {
      final p = Position.initial();
      expect(p.toFen(), Position.startFen);
      expect(p.turn, PieceColor.white);
      expect(p.legalMoves().length, 20);
    });

    test('arbitrary positions survive a round-trip', () {
      const fens = [
        'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1',
        '8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1',
        'r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1',
        '4k3/8/8/8/8/8/4P3/4K3 w - - 5 39',
      ];
      for (final fen in fens) {
        expect(Position.fromFen(fen).toFen(), fen, reason: fen);
      }
    });
  });

  group('perft', () {
    // Reference node counts from the Chess Programming Wiki.
    test('start position', () {
      final p = Position.initial();
      expect(perft(p, 1), 20);
      expect(perft(p, 2), 400);
      expect(perft(p, 3), 8902);
      expect(perft(p, 4), 197281);
    });

    test('kiwipete', () {
      final p = Position.fromFen(
        'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1',
      );
      expect(perft(p, 1), 48);
      expect(perft(p, 2), 2039);
      expect(perft(p, 3), 97862);
    });

    test('position 3 — rook and pawn endgame', () {
      final p = Position.fromFen('8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1');
      expect(perft(p, 1), 14);
      expect(perft(p, 2), 191);
      expect(perft(p, 3), 2812);
      expect(perft(p, 4), 43238);
    });

    test('position 4 — promotions and pins', () {
      final p = Position.fromFen(
        'r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1',
      );
      expect(perft(p, 1), 6);
      expect(perft(p, 2), 264);
      expect(perft(p, 3), 9467);
    });

    test('position 5', () {
      final p = Position.fromFen(
        'rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8',
      );
      expect(perft(p, 1), 44);
      expect(perft(p, 2), 1486);
      expect(perft(p, 3), 62379);
    });
  });

  group('special rules', () {
    test('en passant capture removes the right pawn', () {
      final p = Position.fromFen(
        'rnbqkbnr/ppp1p1pp/8/3pPp2/8/8/PPPP1PPP/RNBQKBNR w KQkq f6 0 3',
      );
      final move = parseMove(p, 'exf6');
      expect(move, isNotNull);
      expect(move!.isEnPassant, isTrue);
      final after = p.applyMove(move);
      expect(after.pieceAt(squareFromName('f5')!), isNull);
      expect(after.pieceAt(squareFromName('f6')!)?.kind, PieceKind.pawn);
      expect(after.epSquare, -1);
    });

    test('castling moves the rook and clears the rights', () {
      final p = Position.fromFen(
        'r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w KQkq - 0 1',
      );
      final short = parseMove(p, 'O-O')!;
      final afterShort = p.applyMove(short);
      expect(afterShort.pieceAt(squareFromName('g1')!)?.kind, PieceKind.king);
      expect(afterShort.pieceAt(squareFromName('f1')!)?.kind, PieceKind.rook);
      expect(afterShort.pieceAt(squareFromName('h1')!), isNull);
      expect(afterShort.hasCastlingRight(castleWhiteKing), isFalse);
      expect(afterShort.hasCastlingRight(castleWhiteQueen), isFalse);
      expect(afterShort.hasCastlingRight(castleBlackKing), isTrue);

      final long = parseMove(p, 'O-O-O')!;
      final afterLong = p.applyMove(long);
      expect(afterLong.pieceAt(squareFromName('c1')!)?.kind, PieceKind.king);
      expect(afterLong.pieceAt(squareFromName('d1')!)?.kind, PieceKind.rook);
      expect(afterLong.pieceAt(squareFromName('a1')!), isNull);
    });

    test('cannot castle through check', () {
      final p = Position.fromFen('4k3/8/8/8/8/8/5q2/4K2R w K - 0 1');
      expect(p.legalMoves().where((m) => m.isCastle), isEmpty);
    });

    test('cannot castle out of check', () {
      final p = Position.fromFen('4k3/8/8/8/8/8/4q3/4K2R w K - 0 1');
      expect(p.legalMoves().where((m) => m.isCastle), isEmpty);
    });

    test('pinned piece may not move', () {
      final p = Position.fromFen('4k3/8/8/8/8/8/4R3/4K3 b - - 0 1');
      // Black king is not pinned here; use a real pin instead.
      final pinned = Position.fromFen('4k3/4r3/8/8/8/8/4R3/4K3 w - - 0 1');
      final rookMoves = pinned
          .legalMoves()
          .where((m) => m.from == squareFromName('e2'))
          .map((m) => squareName(m.to))
          .toList();
      expect(rookMoves, everyElement(startsWith('e')));
      expect(p.turn, PieceColor.black);
    });

    test('promotion generates four options', () {
      final p = Position.fromFen('8/P3k3/8/8/8/8/8/4K3 w - - 0 1');
      final promos = p
          .legalMoves()
          .where((m) => m.from == squareFromName('a7'))
          .map((m) => m.promotion)
          .toSet();
      expect(promos, {
        PieceKind.queen,
        PieceKind.rook,
        PieceKind.bishop,
        PieceKind.knight,
      });
    });

    test("fool's mate is detected", () {
      var p = Position.initial();
      for (final san in ['f3', 'e5', 'g4', 'Qh4']) {
        final move = parseMove(p, san);
        expect(move, isNotNull, reason: san);
        p = p.applyMove(move!);
      }
      expect(p.isCheckmate, isTrue);
      expect(p.legalMoves(), isEmpty);
    });

    test('stalemate is detected', () {
      final p = Position.fromFen('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1');
      expect(p.isStalemate, isTrue);
      expect(p.isCheckmate, isFalse);
    });

    test('insufficient material', () {
      expect(Position.fromFen('4k3/8/8/8/8/8/8/4K3 w - - 0 1')
          .isInsufficientMaterial, isTrue);
      expect(Position.fromFen('4k3/8/8/8/8/8/8/3BK3 w - - 0 1')
          .isInsufficientMaterial, isTrue);
      expect(Position.fromFen('4k3/8/8/8/8/8/8/3NK3 w - - 0 1')
          .isInsufficientMaterial, isTrue);
      // Bishops on the same colour: drawn.
      expect(Position.fromFen('2b1k3/8/8/8/8/8/8/3BK3 w - - 0 1')
          .isInsufficientMaterial, isTrue);
      // Opposite-colour bishops: not drawn by material.
      expect(Position.fromFen('4kb2/8/8/8/8/8/8/3BK3 w - - 0 1')
          .isInsufficientMaterial, isFalse);
      expect(Position.fromFen('4k3/8/8/8/8/8/4P3/4K3 w - - 0 1')
          .isInsufficientMaterial, isFalse);
    });
  });

  group('SAN', () {
    test('disambiguation by file and rank', () {
      final p = Position.fromFen('4k3/8/8/8/5K2/8/8/R6R w - - 0 1');
      final to = squareFromName('d1')!;
      final move = p.legalMoves().firstWhere(
          (m) => m.to == to && m.from == squareFromName('a1'));
      expect(toSan(p, move), 'Rad1');

      final knights = Position.fromFen('4k3/8/8/8/8/2N1N3/8/4K3 w - - 0 1');
      final d5 = squareFromName('d5')!;
      final fromC3 = knights.legalMoves().firstWhere(
          (m) => m.to == d5 && m.from == squareFromName('c3'));
      expect(toSan(knights, fromC3), 'Ncd5');

      final stacked = Position.fromFen('4k3/N7/8/8/8/N7/8/4K3 w - - 0 1');
      final b5 = squareFromName('b5')!;
      final fromA3 = stacked.legalMoves().firstWhere(
          (m) => m.to == b5 && m.from == squareFromName('a3'));
      expect(toSan(stacked, fromA3), 'N3b5');
    });

    test('check, mate and promotion suffixes', () {
      final mate = Position.fromFen('6k1/5ppp/8/8/8/8/8/R3K3 w Q - 0 1');
      final a8 = squareFromName('a8')!;
      final move = mate.legalMoves().firstWhere((m) => m.to == a8);
      expect(toSan(mate, move), 'Ra8#');

      final promo = Position.fromFen('4k3/P7/8/8/8/8/8/4K3 w - - 0 1');
      final queening = promo.legalMoves().firstWhere(
          (m) => m.promotion == PieceKind.queen);
      expect(toSan(promo, queening), 'a8=Q+');
    });

    test('parses UCI, SAN and sloppy casing', () {
      final p = Position.initial();
      expect(parseMove(p, 'e2e4')?.uci, 'e2e4');
      expect(parseMove(p, 'e4')?.uci, 'e2e4');
      expect(parseMove(p, 'Nf3')?.uci, 'g1f3');
      expect(parseMove(p, 'nf3')?.uci, 'g1f3');
      expect(parseMove(p, '1. e4')?.uci, 'e2e4');
      expect(parseMove(p, 'e5'), isNull);
      expect(parseMove(p, 'e2e5'), isNull);
      expect(parseMove(p, 'Qh5'), isNull);
      expect(parseMove(p, 'garbage'), isNull);
    });
  });

  group('Game', () {
    test('tracks history, result and PGN', () {
      final game = Game();
      for (final san in ['e4', 'e5', 'Qh5', 'Nc6', 'Bc4', 'Nf6', 'Qxf7']) {
        final move = parseMove(game.position, san);
        expect(move, isNotNull, reason: san);
        game.play(move!, model: 'test-model');
      }
      expect(game.isOver, isTrue);
      expect(game.result.ending, GameEnding.checkmate);
      expect(game.result.winner, PieceColor.white);
      expect(game.result.score, '1-0');
      expect(game.history.length, 7);
      expect(game.history.last.san, 'Qxf7#');

      final pgn = game.toPgn(whiteName: 'A', blackName: 'B');
      expect(pgn, contains('[Result "1-0"]'));
      expect(pgn, contains('1. e4 e5 2. Qh5'));
      expect(pgn.trim(), endsWith('1-0'));
    });

    test('threefold repetition ends the game', () {
      final game = Game();
      // Knights shuffle back and forth to repeat the start position twice more.
      const shuffle = [
        'Nf3', 'Nf6', 'Ng1', 'Ng8', //
        'Nf3', 'Nf6', 'Ng1', 'Ng8',
      ];
      for (final san in shuffle) {
        if (game.isOver) break;
        game.play(parseMove(game.position, san)!);
      }
      expect(game.result.ending, GameEnding.threefoldRepetition);
      expect(game.result.isDraw, isTrue);
    });

    test('rejects an illegal move', () {
      final game = Game();
      expect(
        () => game.play(Move.fromUci('e2e5')!),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
