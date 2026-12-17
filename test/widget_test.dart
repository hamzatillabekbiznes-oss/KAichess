import 'package:ai_chess/chess/move.dart';
import 'package:ai_chess/chess/position.dart';
import 'package:ai_chess/chess/squares.dart';
import 'package:ai_chess/chess/types.dart';
import 'package:ai_chess/ui/app.dart';
import 'package:ai_chess/ui/widgets/chess_board.dart';
import 'package:ai_chess/ui/widgets/piece_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_support.dart';

/// Taps the given square of the on-screen board.
Future<void> tapSquare(WidgetTester tester, String name) async {
  final square = squareFromName(name)!;
  final rect = tester.getRect(find.byType(ChessBoardView));
  final cell = rect.width / 8;
  final x = rect.left + (fileOf(square) + 0.5) * cell;
  final y = rect.top + (7 - rankOf(square) + 0.5) * cell;
  await tester.tapAt(Offset(x, y));
  await tester.pumpAndSettle();
}

void main() {
  setUp(installFakeStorage);
  tearDown(removeFakeStorage);

  testWidgets('the app opens on the mode picker', (tester) async {
    await tester.pumpWidget(const AiChessApp());
    await tester.pumpAndSettle();

    expect(find.text('Выберите режим'), findsOneWidget);
    expect(find.text('ИИ против ИИ'), findsOneWidget);
    expect(find.text('Человек против ИИ'), findsOneWidget);
    expect(find.text('Два игрока на устройстве'), findsOneWidget);
    expect(find.text('Онлайн против человека'), findsOneWidget);
  });

  testWidgets('settings open from the mode picker', (tester) async {
    await tester.pumpWidget(const AiChessApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();

    expect(find.text('Настройки'), findsOneWidget);
    expect(find.text('Игрок A — белые в первой партии'), findsOneWidget);
    expect(find.text('Игрок B — чёрные в первой партии'), findsOneWidget);
  });

  testWidgets('two-player mode plays a move from taps', (tester) async {
    await tester.pumpWidget(const AiChessApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Два игрока на устройстве'));
    await tester.pumpAndSettle();

    expect(find.byType(ChessBoardView), findsOneWidget);
    expect(find.byType(PieceView), findsNWidgets(32));
    expect(find.text('Ход: Игрок 1'), findsOneWidget);

    await tapSquare(tester, 'e2');
    await tapSquare(tester, 'e4');

    expect(find.text('e4'), findsOneWidget);
    expect(find.text('Ход: Игрок 2'), findsOneWidget);

    // A tap on an empty square just clears the selection.
    await tapSquare(tester, 'a4');
    expect(find.text('e4'), findsOneWidget);
  });

  testWidgets('the ai-vs-ai screen warns about the missing key',
      (tester) async {
    await tester.pumpWidget(const AiChessApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('ИИ против ИИ'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Не хватает'), findsOneWidget);
    final startButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Старт'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(startButton.onPressed, isNull);
  });

  testWidgets('board renders an arbitrary position', (tester) async {
    final position = Position.fromFen(
      'r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4',
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChessBoardView(
          position: position,
          lastMove: Move.fromUci('g1f3'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(PieceView), findsNWidgets(32));
  });

  testWidgets('every piece type paints without error', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(
          children: [
            for (final kind in PieceKind.values)
              for (final color in PieceColor.values)
                SizedBox(
                  width: 40,
                  height: 40,
                  child: PieceView(piece: Piece(color, kind)),
                ),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(PieceView), findsNWidgets(12));
  });
}
