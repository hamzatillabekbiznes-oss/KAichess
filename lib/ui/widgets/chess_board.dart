import 'package:material_ui/material_ui.dart';

import '../../chess/move.dart';
import '../../chess/position.dart';
import '../../chess/squares.dart';
import '../../chess/types.dart';
import 'piece_painter.dart';

/// The board. Taps are enabled only while a human seat is to move.
class ChessBoardView extends StatelessWidget {
  const ChessBoardView({
    super.key,
    required this.position,
    this.lastMove,
    this.flipped = false,
    this.showCoordinates = true,
    this.interactive = false,
    this.selectedSquare,
    this.targets = const {},
    this.onSquareTap,
  });

  final Position position;
  final Move? lastMove;
  final bool flipped;
  final bool showCoordinates;

  /// Whether taps are accepted at all.
  final bool interactive;

  /// The square whose piece is picked up, if any.
  final int? selectedSquare;

  /// Squares the selected piece may move to.
  final Set<int> targets;
  final void Function(int square)? onSquareTap;

  static const Color _light = Color(0xFFEBD9B9);
  static const Color _dark = Color(0xFF9A6F49);
  static const Color _highlight = Color(0x8BFFD54F);
  static const Color _checkTint = Color(0x99E53935);
  static const Color _selected = Color(0x9A66BB6A);
  static const Color _target = Color(0x5E1B5E20);

  @override
  Widget build(BuildContext context) {
    final checkSquare = position.inCheck
        ? position.kingSquare(position.turn)
        : -1;

    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final boardSize = constraints.biggest.shortestSide;
          final cell = boardSize / 8;
          final labelStyle = TextStyle(
            fontSize: (cell * 0.2).clamp(7.0, 13.0),
            fontWeight: FontWeight.w700,
          );

          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var row = 0; row < 8; row++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var col = 0; col < 8; col++)
                          _buildSquare(
                            context: context,
                            row: row,
                            col: col,
                            cell: cell,
                            checkSquare: checkSquare,
                            labelStyle: labelStyle,
                          ),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSquare({
    required BuildContext context,
    required int row,
    required int col,
    required double cell,
    required int checkSquare,
    required TextStyle labelStyle,
  }) {
    // Row 0 is the top of the screen: rank 8 normally, rank 1 when flipped.
    final rank = flipped ? row : 7 - row;
    final file = flipped ? 7 - col : col;
    final square = squareOf(file, rank);

    final isLight = isLightSquare(square);
    final base = isLight ? _light : _dark;
    final piece = position.pieceAt(square);

    final isLastMoveSquare = lastMove != null &&
        (lastMove!.from == square || lastMove!.to == square);
    final isTarget = targets.contains(square);

    return SizedBox(
      width: cell,
      height: cell,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: base),
          if (isLastMoveSquare) const ColoredBox(color: _highlight),
          if (square == selectedSquare) const ColoredBox(color: _selected),
          if (square == checkSquare)
            DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [_checkTint, Color(0x00E53935)],
                ),
              ),
            ),
          if (showCoordinates && col == 0)
            Positioned(
              left: 3,
              top: 2,
              child: Text(
                '${rank + 1}',
                style: labelStyle.copyWith(
                  color: isLight ? _dark : _light,
                ),
              ),
            ),
          if (showCoordinates && row == 7)
            Positioned(
              right: 3,
              bottom: 1,
              child: Text(
                String.fromCharCode(97 + file),
                style: labelStyle.copyWith(
                  color: isLight ? _dark : _light,
                ),
              ),
            ),
          if (piece != null)
            Padding(
              padding: EdgeInsets.all(cell * 0.06),
              child: PieceView(piece: piece),
            ),
          if (isTarget)
            Center(
              child: piece == null
                  ? Container(
                      width: cell * 0.28,
                      height: cell * 0.28,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: _target,
                      ),
                    )
                  : Container(
                      width: cell * 0.92,
                      height: cell * 0.92,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: _target, width: cell * 0.09),
                      ),
                    ),
            ),
          if (interactive && onSquareTap != null)
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => onSquareTap!(square),
              ),
            ),
        ],
      ),
    );
  }
}

/// Asks which piece a pawn promotes to.
Future<PieceKind?> askPromotion(BuildContext context, PieceColor color) {
  return showDialog<PieceKind>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Во что превращаем пешку?'),
      content: SizedBox(
        height: 72,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final kind in const [
              PieceKind.queen,
              PieceKind.rook,
              PieceKind.bishop,
              PieceKind.knight,
            ])
              InkWell(
                onTap: () => Navigator.of(context).pop(kind),
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: PieceView(piece: Piece(color, kind)),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Captured-material strip shown next to a player.
class CapturedStrip extends StatelessWidget {
  const CapturedStrip({
    super.key,
    required this.position,
    required this.color,
  });

  final Position position;

  /// The colour whose losses are displayed.
  final PieceColor color;

  static const Map<PieceKind, int> _initialCounts = {
    PieceKind.pawn: 8,
    PieceKind.knight: 2,
    PieceKind.bishop: 2,
    PieceKind.rook: 2,
    PieceKind.queen: 1,
  };

  @override
  Widget build(BuildContext context) {
    final onBoard = <PieceKind, int>{};
    for (final piece in position.squares) {
      if (piece == null || piece.color != color) continue;
      onBoard[piece.kind] = (onBoard[piece.kind] ?? 0) + 1;
    }

    final missing = <Piece>[];
    for (final entry in _initialCounts.entries) {
      final lost = entry.value - (onBoard[entry.key] ?? 0);
      for (var i = 0; i < lost; i++) {
        missing.add(Piece(color, entry.key));
      }
    }

    if (missing.isEmpty) {
      return const SizedBox(height: 20);
    }

    return SizedBox(
      height: 20,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: missing.length,
        itemBuilder: (context, index) => SizedBox(
          width: 16,
          child: PieceView(piece: missing[index]),
        ),
      ),
    );
  }
}
