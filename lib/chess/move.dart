import 'squares.dart';
import 'types.dart';

/// A single chess move. Flags are filled in by the move generator.
class Move {
  const Move({
    required this.from,
    required this.to,
    this.promotion,
    this.isEnPassant = false,
    this.isCastle = false,
    this.isDoublePawnPush = false,
  });

  final int from;
  final int to;
  final PieceKind? promotion;
  final bool isEnPassant;
  final bool isCastle;
  final bool isDoublePawnPush;

  /// Long algebraic / UCI notation, e.g. `e2e4`, `e7e8q`.
  String get uci =>
      '${squareName(from)}${squareName(to)}${promotion?.lower ?? ''}';

  static Move? fromUci(String text) {
    final s = text.trim().toLowerCase().replaceAll('-', '');
    if (s.length < 4 || s.length > 5) return null;
    final from = squareFromName(s.substring(0, 2));
    final to = squareFromName(s.substring(2, 4));
    if (from == null || to == null) return null;
    PieceKind? promo;
    if (s.length == 5) {
      promo = PieceKind.fromChar(s[4]);
      if (promo == null) return null;
    }
    return Move(from: from, to: to, promotion: promo);
  }

  /// Equality ignores generator flags so a parsed move matches a generated one.
  bool sameAs(Move other) =>
      other.from == from && other.to == to && other.promotion == promotion;

  @override
  bool operator ==(Object other) => other is Move && sameAs(other);

  @override
  int get hashCode => Object.hash(from, to, promotion);

  @override
  String toString() => uci;
}
