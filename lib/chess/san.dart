import 'move.dart';
import 'position.dart';
import 'squares.dart';
import 'types.dart';

/// Standard Algebraic Notation for [move] in [position].
String toSan(Position position, Move move) {
  final piece = position.pieceAt(move.from);
  if (piece == null) {
    throw StateError('No piece on ${squareName(move.from)} to describe');
  }

  final after = position.applyMove(move);
  final suffix = after.isCheckmate ? '#' : (after.inCheck ? '+' : '');

  final isCastle =
      piece.kind == PieceKind.king && (move.to - move.from).abs() == 2;
  if (isCastle) {
    return '${move.to > move.from ? 'O-O' : 'O-O-O'}$suffix';
  }

  final capture = position.isCapture(move);
  final buffer = StringBuffer();

  if (piece.kind == PieceKind.pawn) {
    if (capture) {
      buffer
        ..write(String.fromCharCode(97 + fileOf(move.from)))
        ..write('x');
    }
    buffer.write(squareName(move.to));
    if (move.promotion != null) {
      buffer
        ..write('=')
        ..write(move.promotion!.upper);
    }
  } else {
    buffer
      ..write(piece.kind.upper)
      ..write(_disambiguator(position, move, piece.kind));
    if (capture) buffer.write('x');
    buffer.write(squareName(move.to));
  }

  return '$buffer$suffix';
}

String _disambiguator(Position position, Move move, PieceKind kind) {
  final rivals = <Move>[];
  for (final other in position.legalMoves()) {
    if (other.to != move.to || other.from == move.from) continue;
    if (position.pieceAt(other.from)?.kind != kind) continue;
    rivals.add(other);
  }
  if (rivals.isEmpty) return '';

  final sameFile =
      rivals.any((m) => fileOf(m.from) == fileOf(move.from));
  final sameRank =
      rivals.any((m) => rankOf(m.from) == rankOf(move.from));

  if (!sameFile) return String.fromCharCode(97 + fileOf(move.from));
  if (!sameRank) return '${rankOf(move.from) + 1}';
  return squareName(move.from);
}

/// Strips decoration so two notations can be compared.
String normalizeSan(String input) {
  var s = input.trim();
  s = s.replaceAll(RegExp(r'^\d+\.+\s*'), ''); // leading move number
  s = s.replaceAll(RegExp(r'\s*e\.?p\.?$', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'[+#!?]+$'), '');
  s = s.replaceAll(RegExp(r'[\u2010-\u2015\u2212]'), '-'); // unicode dashes
  s = s.replaceAll('0', 'O'); // 0-0 -> O-O
  s = s.replaceAll(' ', '');
  if (s.toUpperCase() == 'O-O' || s.toUpperCase() == 'OO') return 'O-O';
  if (s.toUpperCase() == 'O-O-O' || s.toUpperCase() == 'OOO') return 'O-O-O';
  return s;
}

/// Parses SAN or UCI, tolerantly, against the legal moves of [position].
///
/// Returns the generated (flag-carrying) move, or null when the text does not
/// describe exactly one legal move.
Move? parseMove(Position position, String input) {
  final raw = input.trim();
  if (raw.isEmpty) return null;
  final legal = position.legalMoves();

  // 1. UCI / long algebraic.
  final uci = Move.fromUci(raw);
  if (uci != null) {
    for (final move in legal) {
      if (move.sameAs(uci)) return move;
    }
    // A UCI-shaped string that is not legal should not fall through to SAN.
    if (raw.length >= 4 && RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$')
        .hasMatch(raw.toLowerCase())) {
      return null;
    }
  }

  final wanted = normalizeSan(raw);

  // 2. Exact SAN.
  for (final move in legal) {
    if (normalizeSan(toSan(position, move)) == wanted) return move;
  }

  // 3. Case-insensitive fallback: models sometimes write "NF3" or "bxc6".
  final lowered = wanted.toLowerCase();
  final matches = <Move>[];
  for (final move in legal) {
    if (normalizeSan(toSan(position, move)).toLowerCase() == lowered) {
      matches.add(move);
    }
  }
  if (matches.length == 1) return matches.first;

  // 4. Last resort: ignore capture marks and check marks entirely.
  String squash(String s) =>
      s.toLowerCase().replaceAll('x', '').replaceAll('=', '');
  final squashed = squash(wanted);
  final loose = <Move>[];
  for (final move in legal) {
    if (squash(normalizeSan(toSan(position, move))) == squashed) {
      loose.add(move);
    }
  }
  if (loose.length == 1) return loose.first;

  return null;
}
