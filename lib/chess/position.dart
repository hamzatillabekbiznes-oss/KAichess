import 'move.dart';
import 'squares.dart';
import 'types.dart';

/// Castling-right bit flags.
const int castleWhiteKing = 1;
const int castleWhiteQueen = 2;
const int castleBlackKing = 4;
const int castleBlackQueen = 8;

const List<List<int>> _knightDeltas = [
  [1, 2],
  [2, 1],
  [2, -1],
  [1, -2],
  [-1, -2],
  [-2, -1],
  [-2, 1],
  [-1, 2],
];

const List<List<int>> _bishopDirs = [
  [1, 1],
  [1, -1],
  [-1, 1],
  [-1, -1],
];

const List<List<int>> _rookDirs = [
  [1, 0],
  [-1, 0],
  [0, 1],
  [0, -1],
];

const List<List<int>> _kingDirs = [
  [1, 0],
  [-1, 0],
  [0, 1],
  [0, -1],
  [1, 1],
  [1, -1],
  [-1, 1],
  [-1, -1],
];

const List<PieceKind> promotionKinds = [
  PieceKind.queen,
  PieceKind.rook,
  PieceKind.bishop,
  PieceKind.knight,
];

/// An immutable chess position. [applyMove] returns a new instance.
class Position {
  Position({
    required List<Piece?> squares,
    required this.turn,
    required this.castling,
    required this.epSquare,
    required this.halfmoveClock,
    required this.fullmoveNumber,
  }) : _squares = squares; // ignore: prefer_initializing_formals

  final List<Piece?> _squares;
  final PieceColor turn;
  final int castling;

  /// En-passant target square, or -1 when there is none.
  final int epSquare;
  final int halfmoveClock;
  final int fullmoveNumber;

  static const String startFen =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  factory Position.initial() => Position.fromFen(startFen);

  Piece? pieceAt(int square) => _squares[square];

  List<Piece?> get squares => List<Piece?>.unmodifiable(_squares);

  bool hasCastlingRight(int flag) => castling & flag != 0;

  // ---------------------------------------------------------------- FEN I/O

  factory Position.fromFen(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length < 4) {
      throw FormatException('FEN must have at least 4 fields', fen);
    }

    final squares = List<Piece?>.filled(64, null);
    final rows = parts[0].split('/');
    if (rows.length != 8) {
      throw FormatException('FEN board must have 8 ranks', fen);
    }
    for (var row = 0; row < 8; row++) {
      final rank = 7 - row; // FEN starts at rank 8
      var file = 0;
      for (final ch in rows[row].split('')) {
        final digit = int.tryParse(ch);
        if (digit != null) {
          file += digit;
          continue;
        }
        if (file > 7) throw FormatException('FEN rank overflows', fen);
        final piece = Piece.fromFenChar(ch);
        if (piece == null) throw FormatException('Bad FEN piece "$ch"', fen);
        squares[squareOf(file, rank)] = piece;
        file++;
      }
      if (file != 8) throw FormatException('FEN rank is not 8 wide', fen);
    }

    final turn = parts[1] == 'b' ? PieceColor.black : PieceColor.white;

    var castling = 0;
    if (parts[2] != '-') {
      if (parts[2].contains('K')) castling |= castleWhiteKing;
      if (parts[2].contains('Q')) castling |= castleWhiteQueen;
      if (parts[2].contains('k')) castling |= castleBlackKing;
      if (parts[2].contains('q')) castling |= castleBlackQueen;
    }

    final ep = parts[3] == '-' ? -1 : (squareFromName(parts[3]) ?? -1);

    return Position(
      squares: squares,
      turn: turn,
      castling: castling,
      epSquare: ep,
      halfmoveClock: parts.length > 4 ? int.tryParse(parts[4]) ?? 0 : 0,
      fullmoveNumber: parts.length > 5 ? int.tryParse(parts[5]) ?? 1 : 1,
    );
  }

  String toFen() => '$placementFen ${turn == PieceColor.white ? 'w' : 'b'} '
      '$castlingFen ${epSquare < 0 ? '-' : squareName(epSquare)} '
      '$halfmoveClock $fullmoveNumber';

  String get placementFen {
    final buffer = StringBuffer();
    for (var row = 0; row < 8; row++) {
      final rank = 7 - row;
      var empty = 0;
      for (var file = 0; file < 8; file++) {
        final piece = _squares[squareOf(file, rank)];
        if (piece == null) {
          empty++;
        } else {
          if (empty > 0) {
            buffer.write(empty);
            empty = 0;
          }
          buffer.write(piece.fenChar);
        }
      }
      if (empty > 0) buffer.write(empty);
      if (row != 7) buffer.write('/');
    }
    return buffer.toString();
  }

  String get castlingFen {
    if (castling == 0) return '-';
    final buffer = StringBuffer();
    if (hasCastlingRight(castleWhiteKing)) buffer.write('K');
    if (hasCastlingRight(castleWhiteQueen)) buffer.write('Q');
    if (hasCastlingRight(castleBlackKing)) buffer.write('k');
    if (hasCastlingRight(castleBlackQueen)) buffer.write('q');
    return buffer.toString();
  }

  /// Identity of the position for repetition detection: everything that
  /// defines the legal continuations, without the move counters.
  String get repetitionKey =>
      '$placementFen ${turn == PieceColor.white ? 'w' : 'b'} $castlingFen '
      '${epSquare < 0 ? '-' : squareName(epSquare)}';

  // ------------------------------------------------------------- Inspection

  int kingSquare(PieceColor color) {
    for (var i = 0; i < 64; i++) {
      final piece = _squares[i];
      if (piece != null && piece.kind == PieceKind.king && piece.color == color) {
        return i;
      }
    }
    return -1;
  }

  /// Whether [square] is attacked by any piece of colour [by].
  bool isSquareAttacked(int square, PieceColor by) {
    final file = fileOf(square);
    final rank = rankOf(square);

    // Pawns. A white pawn attacking `square` sits one rank below it.
    final pawnRank = by == PieceColor.white ? rank - 1 : rank + 1;
    for (final df in const [-1, 1]) {
      final nf = file + df;
      if (!onBoard(nf, pawnRank)) continue;
      final piece = _squares[squareOf(nf, pawnRank)];
      if (piece != null && piece.color == by && piece.kind == PieceKind.pawn) {
        return true;
      }
    }

    for (final delta in _knightDeltas) {
      final nf = file + delta[0];
      final nr = rank + delta[1];
      if (!onBoard(nf, nr)) continue;
      final piece = _squares[squareOf(nf, nr)];
      if (piece != null && piece.color == by && piece.kind == PieceKind.knight) {
        return true;
      }
    }

    for (final delta in _kingDirs) {
      final nf = file + delta[0];
      final nr = rank + delta[1];
      if (!onBoard(nf, nr)) continue;
      final piece = _squares[squareOf(nf, nr)];
      if (piece != null && piece.color == by && piece.kind == PieceKind.king) {
        return true;
      }
    }

    if (_slidingAttack(file, rank, by, _bishopDirs, PieceKind.bishop)) {
      return true;
    }
    if (_slidingAttack(file, rank, by, _rookDirs, PieceKind.rook)) return true;

    return false;
  }

  bool _slidingAttack(
    int file,
    int rank,
    PieceColor by,
    List<List<int>> dirs,
    PieceKind kind,
  ) {
    for (final dir in dirs) {
      var nf = file + dir[0];
      var nr = rank + dir[1];
      while (onBoard(nf, nr)) {
        final piece = _squares[squareOf(nf, nr)];
        if (piece != null) {
          if (piece.color == by &&
              (piece.kind == kind || piece.kind == PieceKind.queen)) {
            return true;
          }
          break;
        }
        nf += dir[0];
        nr += dir[1];
      }
    }
    return false;
  }

  bool isKingInCheck(PieceColor color) {
    final king = kingSquare(color);
    if (king < 0) return false;
    return isSquareAttacked(king, color.opposite);
  }

  bool get inCheck => isKingInCheck(turn);

  // ------------------------------------------------------- Move generation

  /// All legal moves for the side to move.
  List<Move> legalMoves() {
    final result = <Move>[];
    for (final move in _pseudoLegalMoves()) {
      final next = applyMove(move);
      if (!next.isKingInCheck(turn)) result.add(move);
    }
    return result;
  }

  List<Move> _pseudoLegalMoves() {
    final moves = <Move>[];
    for (var from = 0; from < 64; from++) {
      final piece = _squares[from];
      if (piece == null || piece.color != turn) continue;
      switch (piece.kind) {
        case PieceKind.pawn:
          _pawnMoves(from, moves);
        case PieceKind.knight:
          _stepMoves(from, _knightDeltas, moves);
        case PieceKind.bishop:
          _slideMoves(from, _bishopDirs, moves);
        case PieceKind.rook:
          _slideMoves(from, _rookDirs, moves);
        case PieceKind.queen:
          _slideMoves(from, _bishopDirs, moves);
          _slideMoves(from, _rookDirs, moves);
        case PieceKind.king:
          _stepMoves(from, _kingDirs, moves);
          _castlingMoves(from, moves);
      }
    }
    return moves;
  }

  void _pawnMoves(int from, List<Move> moves) {
    final file = fileOf(from);
    final rank = rankOf(from);
    final forward = turn == PieceColor.white ? 1 : -1;
    final startRank = turn == PieceColor.white ? 1 : 6;
    final promoRank = turn == PieceColor.white ? 7 : 0;

    // Single and double pushes.
    final oneRank = rank + forward;
    if (onBoard(file, oneRank)) {
      final one = squareOf(file, oneRank);
      if (_squares[one] == null) {
        _addPawnMove(from, one, oneRank == promoRank, moves);
        final twoRank = rank + 2 * forward;
        if (rank == startRank && onBoard(file, twoRank)) {
          final two = squareOf(file, twoRank);
          if (_squares[two] == null) {
            moves.add(Move(from: from, to: two, isDoublePawnPush: true));
          }
        }
      }
    }

    // Captures, including en passant.
    for (final df in const [-1, 1]) {
      final nf = file + df;
      final nr = rank + forward;
      if (!onBoard(nf, nr)) continue;
      final target = squareOf(nf, nr);
      final occupant = _squares[target];
      if (occupant != null && occupant.color != turn) {
        _addPawnMove(from, target, nr == promoRank, moves);
      } else if (occupant == null && target == epSquare) {
        moves.add(Move(from: from, to: target, isEnPassant: true));
      }
    }
  }

  void _addPawnMove(int from, int to, bool promoting, List<Move> moves) {
    if (promoting) {
      for (final kind in promotionKinds) {
        moves.add(Move(from: from, to: to, promotion: kind));
      }
    } else {
      moves.add(Move(from: from, to: to));
    }
  }

  void _stepMoves(int from, List<List<int>> deltas, List<Move> moves) {
    final file = fileOf(from);
    final rank = rankOf(from);
    for (final delta in deltas) {
      final nf = file + delta[0];
      final nr = rank + delta[1];
      if (!onBoard(nf, nr)) continue;
      final to = squareOf(nf, nr);
      final occupant = _squares[to];
      if (occupant == null || occupant.color != turn) {
        moves.add(Move(from: from, to: to));
      }
    }
  }

  void _slideMoves(int from, List<List<int>> dirs, List<Move> moves) {
    final file = fileOf(from);
    final rank = rankOf(from);
    for (final dir in dirs) {
      var nf = file + dir[0];
      var nr = rank + dir[1];
      while (onBoard(nf, nr)) {
        final to = squareOf(nf, nr);
        final occupant = _squares[to];
        if (occupant == null) {
          moves.add(Move(from: from, to: to));
        } else {
          if (occupant.color != turn) moves.add(Move(from: from, to: to));
          break;
        }
        nf += dir[0];
        nr += dir[1];
      }
    }
  }

  void _castlingMoves(int from, List<Move> moves) {
    final isWhite = turn == PieceColor.white;
    final homeSquare = isWhite ? 4 : 60; // e1 / e8
    if (from != homeSquare) return;
    if (isKingInCheck(turn)) return;

    final enemy = turn.opposite;
    final kingFlag = isWhite ? castleWhiteKing : castleBlackKing;
    final queenFlag = isWhite ? castleWhiteQueen : castleBlackQueen;

    if (hasCastlingRight(kingFlag)) {
      final f = homeSquare + 1;
      final g = homeSquare + 2;
      final rookSquare = homeSquare + 3;
      final rook = _squares[rookSquare];
      if (_squares[f] == null &&
          _squares[g] == null &&
          rook != null &&
          rook.kind == PieceKind.rook &&
          rook.color == turn &&
          !isSquareAttacked(f, enemy) &&
          !isSquareAttacked(g, enemy)) {
        moves.add(Move(from: from, to: g, isCastle: true));
      }
    }

    if (hasCastlingRight(queenFlag)) {
      final d = homeSquare - 1;
      final c = homeSquare - 2;
      final b = homeSquare - 3;
      final rookSquare = homeSquare - 4;
      final rook = _squares[rookSquare];
      if (_squares[d] == null &&
          _squares[c] == null &&
          _squares[b] == null &&
          rook != null &&
          rook.kind == PieceKind.rook &&
          rook.color == turn &&
          !isSquareAttacked(d, enemy) &&
          !isSquareAttacked(c, enemy)) {
        moves.add(Move(from: from, to: c, isCastle: true));
      }
    }
  }

  /// Finds the generated (flag-carrying) move matching [candidate], or null.
  Move? matchLegalMove(Move candidate) {
    for (final move in legalMoves()) {
      if (move.sameAs(candidate)) return move;
    }
    return null;
  }

  // ------------------------------------------------------------ Transitions

  /// Applies [move] and returns the resulting position.
  ///
  /// [move] must be legal in this position (flags are recomputed here, so a
  /// move parsed from text works as long as from/to/promotion are right).
  Position applyMove(Move move) {
    final squares = List<Piece?>.of(_squares);
    final piece = squares[move.from];
    if (piece == null) {
      throw StateError('No piece on ${squareName(move.from)}');
    }

    final captured = squares[move.to];
    final isPawn = piece.kind == PieceKind.pawn;
    final isEnPassant =
        isPawn && move.to == epSquare && squares[move.to] == null;

    squares[move.from] = null;
    squares[move.to] = move.promotion == null
        ? piece
        : Piece(piece.color, move.promotion!);

    if (isEnPassant) {
      final capturedPawnSquare =
          piece.color == PieceColor.white ? move.to - 8 : move.to + 8;
      squares[capturedPawnSquare] = null;
    }

    // Move the rook when castling.
    if (piece.kind == PieceKind.king && (move.to - move.from).abs() == 2) {
      if (move.to > move.from) {
        squares[move.to - 1] = squares[move.to + 1];
        squares[move.to + 1] = null;
      } else {
        squares[move.to + 1] = squares[move.to - 2];
        squares[move.to - 2] = null;
      }
    }

    var nextCastling = castling;
    if (piece.kind == PieceKind.king) {
      nextCastling &= piece.color == PieceColor.white
          ? ~(castleWhiteKing | castleWhiteQueen)
          : ~(castleBlackKing | castleBlackQueen);
    }
    // A rook leaving or being captured on its home square kills that right.
    for (final square in [move.from, move.to]) {
      switch (square) {
        case 0:
          nextCastling &= ~castleWhiteQueen;
        case 7:
          nextCastling &= ~castleWhiteKing;
        case 56:
          nextCastling &= ~castleBlackQueen;
        case 63:
          nextCastling &= ~castleBlackKing;
      }
    }

    final isDoublePush = isPawn && (move.to - move.from).abs() == 16;

    return Position(
      squares: squares,
      turn: turn.opposite,
      castling: nextCastling & 15,
      epSquare: isDoublePush ? (move.from + move.to) ~/ 2 : -1,
      halfmoveClock:
          (isPawn || captured != null || isEnPassant) ? 0 : halfmoveClock + 1,
      fullmoveNumber:
          turn == PieceColor.black ? fullmoveNumber + 1 : fullmoveNumber,
    );
  }

  /// Whether [move] captures something in this position.
  bool isCapture(Move move) =>
      _squares[move.to] != null ||
      (move.to == epSquare &&
          _squares[move.from]?.kind == PieceKind.pawn &&
          _squares[move.to] == null);

  // --------------------------------------------------------------- Outcomes

  bool get hasLegalMoves => legalMoves().isNotEmpty;

  bool get isCheckmate => inCheck && !hasLegalMoves;

  bool get isStalemate => !inCheck && !hasLegalMoves;

  /// Positions where no sequence of legal moves can deliver mate.
  bool get isInsufficientMaterial {
    final minors = <int>[]; // squares of bishops/knights
    var bishops = 0;
    var knights = 0;
    for (var i = 0; i < 64; i++) {
      final piece = _squares[i];
      if (piece == null) continue;
      switch (piece.kind) {
        case PieceKind.king:
          break;
        case PieceKind.bishop:
          bishops++;
          minors.add(i);
        case PieceKind.knight:
          knights++;
          minors.add(i);
        case PieceKind.pawn:
        case PieceKind.rook:
        case PieceKind.queen:
          return false;
      }
    }
    final total = bishops + knights;
    if (total == 0) return true; // bare kings
    if (total == 1) return true; // K+minor vs K
    if (total == 2 && knights == 0) {
      // Two bishops: drawn only when they share a square colour.
      return isLightSquare(minors[0]) == isLightSquare(minors[1]);
    }
    return false;
  }

  @override
  String toString() => toFen();
}

/// Counts leaf nodes of the move tree — the standard engine correctness test.
int perft(Position position, int depth) {
  if (depth == 0) return 1;
  final moves = position.legalMoves();
  if (depth == 1) return moves.length;
  var nodes = 0;
  for (final move in moves) {
    nodes += perft(position.applyMove(move), depth - 1);
  }
  return nodes;
}
