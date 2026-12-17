/// Core chess value types: colours, piece kinds and pieces.
enum PieceColor {
  white,
  black;

  PieceColor get opposite =>
      this == PieceColor.white ? PieceColor.black : PieceColor.white;

  String get label => this == PieceColor.white ? 'White' : 'Black';
  String get labelRu => this == PieceColor.white ? 'Белые' : 'Чёрные';
}

enum PieceKind {
  pawn('p', 'P', 1),
  knight('n', 'N', 3),
  bishop('b', 'B', 3),
  rook('r', 'R', 5),
  queen('q', 'Q', 9),
  king('k', 'K', 0);

  const PieceKind(this.lower, this.upper, this.value);

  final String lower;
  final String upper;
  final int value;

  /// SAN letter for the piece (pawns carry no letter).
  String get sanLetter => this == PieceKind.pawn ? '' : upper;

  static PieceKind? fromChar(String c) {
    switch (c.toLowerCase()) {
      case 'p':
        return PieceKind.pawn;
      case 'n':
        return PieceKind.knight;
      case 'b':
        return PieceKind.bishop;
      case 'r':
        return PieceKind.rook;
      case 'q':
        return PieceKind.queen;
      case 'k':
        return PieceKind.king;
    }
    return null;
  }
}

class Piece {
  const Piece(this.color, this.kind);

  final PieceColor color;
  final PieceKind kind;

  String get fenChar => color == PieceColor.white ? kind.upper : kind.lower;

  static Piece? fromFenChar(String c) {
    final kind = PieceKind.fromChar(c);
    if (kind == null) return null;
    final isUpper = c == c.toUpperCase();
    return Piece(isUpper ? PieceColor.white : PieceColor.black, kind);
  }

  @override
  bool operator ==(Object other) =>
      other is Piece && other.color == color && other.kind == kind;

  @override
  int get hashCode => Object.hash(color, kind);

  @override
  String toString() => fenChar;
}
