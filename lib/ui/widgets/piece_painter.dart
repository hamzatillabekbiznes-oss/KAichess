import 'package:material_ui/material_ui.dart';

import '../../chess/types.dart';

/// Draws chess pieces as vector paths.
///
/// Unicode chess glyphs are missing from some Android system fonts, so the
/// pieces are painted instead of typeset — identical on Windows and Android.
class PiecePainter extends CustomPainter {
  const PiecePainter({
    required this.piece,
    required this.fill,
    required this.outline,
  });

  final Piece piece;
  final Color fill;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 100;
    canvas
      ..save()
      ..translate(
        (size.width - 100 * scale) / 2,
        (size.height - 100 * scale) / 2,
      )
      ..scale(scale);

    final path = _pathFor(piece.kind);

    canvas.drawPath(
      path.shift(const Offset(0, 1.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..color = outline,
    );

    _details(canvas, piece.kind);
    canvas.restore();
  }

  void _details(Canvas canvas, PieceKind kind) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = outline;

    switch (kind) {
      case PieceKind.bishop:
        canvas.drawLine(const Offset(50, 30), const Offset(50, 44), pen);
      case PieceKind.knight:
        canvas.drawCircle(
          const Offset(58, 36),
          2.8,
          Paint()..color = outline,
        );
      case PieceKind.king:
        canvas.drawLine(const Offset(34, 60), const Offset(66, 60), pen);
      case PieceKind.queen:
        canvas.drawLine(const Offset(33, 62), const Offset(67, 62), pen);
      case PieceKind.rook:
        canvas.drawLine(const Offset(33, 52), const Offset(67, 52), pen);
      case PieceKind.pawn:
        break;
    }
  }

  static Path _pathFor(PieceKind kind) {
    switch (kind) {
      case PieceKind.pawn:
        return _pawn();
      case PieceKind.rook:
        return _rook();
      case PieceKind.knight:
        return _knight();
      case PieceKind.bishop:
        return _bishop();
      case PieceKind.queen:
        return _queen();
      case PieceKind.king:
        return _king();
    }
  }

  static Path _base(double top, double left, double right) {
    return Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left, top, right, 88),
          const Radius.circular(4),
        ),
      );
  }

  static Path _pawn() {
    final path = Path()
      ..addOval(Rect.fromCircle(center: const Offset(50, 30), radius: 13))
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(36, 44, 64, 50),
          const Radius.circular(3),
        ),
      )
      ..moveTo(42, 50)
      ..cubicTo(43, 62, 38, 70, 34, 78)
      ..lineTo(66, 78)
      ..cubicTo(62, 70, 57, 62, 58, 50)
      ..close();
    return Path.combine(
      PathOperation.union,
      path,
      _base(76, 30, 70),
    );
  }

  static Path _rook() {
    final body = Path()
      ..moveTo(36, 50)
      ..lineTo(64, 50)
      ..lineTo(68, 78)
      ..lineTo(32, 78)
      ..close();

    final top = Path()
      ..moveTo(28, 22)
      ..lineTo(40, 22)
      ..lineTo(40, 30)
      ..lineTo(45, 30)
      ..lineTo(45, 22)
      ..lineTo(55, 22)
      ..lineTo(55, 30)
      ..lineTo(60, 30)
      ..lineTo(60, 22)
      ..lineTo(72, 22)
      ..lineTo(72, 50)
      ..lineTo(28, 50)
      ..close();

    var path = Path.combine(PathOperation.union, body, top);
    path = Path.combine(PathOperation.union, path, _base(76, 26, 74));
    return path;
  }

  static Path _knight() {
    final body = Path()
      ..moveTo(36, 78)
      ..cubicTo(30, 66, 30, 58, 34, 52)
      ..cubicTo(28, 54, 24, 50, 25, 44)
      ..cubicTo(26, 38, 32, 34, 36, 33)
      ..cubicTo(38, 27, 42, 22, 46, 19)
      ..lineTo(49, 25)
      ..cubicTo(54, 19, 62, 18, 68, 24)
      ..cubicTo(75, 32, 76, 46, 72, 58)
      ..cubicTo(69, 68, 67, 72, 66, 78)
      ..close();
    return Path.combine(PathOperation.union, body, _base(76, 28, 74));
  }

  static Path _bishop() {
    final mitre = Path()
      ..moveTo(50, 14)
      ..cubicTo(62, 26, 66, 38, 62, 48)
      ..lineTo(38, 48)
      ..cubicTo(34, 38, 38, 26, 50, 14)
      ..close();

    final body = Path()
      ..moveTo(40, 48)
      ..cubicTo(42, 60, 38, 70, 34, 78)
      ..lineTo(66, 78)
      ..cubicTo(62, 70, 58, 60, 60, 48)
      ..close();

    var path = Path.combine(PathOperation.union, mitre, body);
    path = Path.combine(
      PathOperation.union,
      path,
      Path()..addOval(Rect.fromCircle(center: const Offset(50, 12), radius: 5)),
    );
    path = Path.combine(PathOperation.union, path, _base(76, 28, 74));
    return path;
  }

  static Path _queen() {
    final crown = Path()
      ..moveTo(28, 58)
      ..lineTo(30, 26)
      ..lineTo(40, 46)
      ..lineTo(50, 22)
      ..lineTo(60, 46)
      ..lineTo(70, 26)
      ..lineTo(72, 58)
      ..close();

    final body = Path()
      ..moveTo(32, 58)
      ..lineTo(68, 58)
      ..lineTo(70, 78)
      ..lineTo(30, 78)
      ..close();

    var path = Path.combine(PathOperation.union, crown, body);
    for (final point in const [
      Offset(30, 24),
      Offset(50, 19),
      Offset(70, 24),
    ]) {
      path = Path.combine(
        PathOperation.union,
        path,
        Path()..addOval(Rect.fromCircle(center: point, radius: 5)),
      );
    }
    path = Path.combine(PathOperation.union, path, _base(76, 26, 74));
    return path;
  }

  static Path _king() {
    final crown = Path()
      ..moveTo(30, 56)
      ..lineTo(33, 32)
      ..lineTo(42, 44)
      ..lineTo(50, 26)
      ..lineTo(58, 44)
      ..lineTo(67, 32)
      ..lineTo(70, 56)
      ..close();

    final body = Path()
      ..moveTo(32, 56)
      ..lineTo(68, 56)
      ..lineTo(70, 78)
      ..lineTo(30, 78)
      ..close();

    final cross = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(47, 4, 53, 28),
          const Radius.circular(2),
        ),
      )
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(41, 11, 59, 17),
          const Radius.circular(2),
        ),
      );

    var path = Path.combine(PathOperation.union, crown, body);
    path = Path.combine(PathOperation.union, path, cross);
    path = Path.combine(PathOperation.union, path, _base(76, 26, 74));
    return path;
  }

  @override
  bool shouldRepaint(PiecePainter oldDelegate) =>
      oldDelegate.piece != piece ||
      oldDelegate.fill != fill ||
      oldDelegate.outline != outline;
}

/// A single piece, sized to the box it is given.
class PieceView extends StatelessWidget {
  const PieceView({super.key, required this.piece});

  final Piece piece;

  @override
  Widget build(BuildContext context) {
    final isWhite = piece.color == PieceColor.white;
    return CustomPaint(
      painter: PiecePainter(
        piece: piece,
        fill: isWhite ? const Color(0xFFF7F3EC) : const Color(0xFF2B2B32),
        outline: isWhite ? const Color(0xFF4A4A52) : const Color(0xFFD8D3CB),
      ),
    );
  }
}
