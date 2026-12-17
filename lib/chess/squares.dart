/// Square indexing helpers.
///
/// Squares are indexed 0..63 with `a1 == 0`, `h1 == 7`, `a8 == 56`, `h8 == 63`.
/// That is: `index = rank * 8 + file`, where rank 0 is White's first rank.
int squareOf(int file, int rank) => rank * 8 + file;

int fileOf(int square) => square & 7;

int rankOf(int square) => square >> 3;

bool onBoard(int file, int rank) =>
    file >= 0 && file <= 7 && rank >= 0 && rank <= 7;

String squareName(int square) =>
    '${String.fromCharCode(97 + fileOf(square))}${rankOf(square) + 1}';

int? squareFromName(String name) {
  if (name.length != 2) return null;
  final file = name.codeUnitAt(0) - 97;
  final rank = name.codeUnitAt(1) - 49;
  if (!onBoard(file, rank)) return null;
  return squareOf(file, rank);
}

/// Light squares are those where file and rank have the same parity.
bool isLightSquare(int square) => (fileOf(square) + rankOf(square)) % 2 == 1;
