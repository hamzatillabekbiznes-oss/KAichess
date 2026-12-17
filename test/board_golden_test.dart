import 'package:ai_chess/chess/move.dart';
import 'package:ai_chess/chess/position.dart';
import 'package:ai_chess/chess/squares.dart';
import 'package:ai_chess/ui/widgets/chess_board.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Renders the board so the painted pieces can be eyeballed.
///
/// Regenerate with: flutter test --update-goldens test/board_golden_test.dart
void main() {
  testWidgets('start position', (tester) async {
    tester.view
      ..physicalSize = const Size(640, 640)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        backgroundColor: const Color(0xFF14141A),
        body: Center(
          child: SizedBox(
            width: 600,
            height: 600,
            child: ChessBoardView(
              position: Position.initial(),
              lastMove: Move.fromUci('g1f3'),
              selectedSquare: squareFromName('e2'),
              targets: {squareFromName('e3')!, squareFromName('e4')!},
              interactive: true,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(ChessBoardView),
      matchesGoldenFile('golden/board_start.png'),
    );
  });

  testWidgets('midgame position with a check', (tester) async {
    tester.view
      ..physicalSize = const Size(640, 640)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 600,
            height: 600,
            child: ChessBoardView(
              position: Position.fromFen(
                'r1bqk2r/pppp1Qpp/2n2n2/2b5/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 0 5',
              ),
              lastMove: Move.fromUci('h5f7'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(ChessBoardView),
      matchesGoldenFile('golden/board_check.png'),
    );
  });
}
