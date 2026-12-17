import 'package:ai_chess/ai/move_extraction.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extractMove', () {
    test('clean JSON', () {
      final result = extractMove('{"move": "Nf3", "reasoning": "Develops."}');
      expect(result?.moveText, 'Nf3');
      expect(result?.reasoning, 'Develops.');
    });

    test('JSON inside a code fence and prose', () {
      const reply = '''
Let me think about this position.

```json
{"move": "exd5", "reasoning": "Wins a pawn in the centre."}
```

That should be strongest.''';
      final result = extractMove(reply);
      expect(result?.moveText, 'exd5');
      expect(result?.reasoning, 'Wins a pawn in the centre.');
    });

    test('malformed JSON still yields the move', () {
      final result = extractMove('{"move": "O-O", "reasoning": "Safety}');
      expect(result?.moveText, 'O-O');
    });

    test('labelled line', () {
      expect(extractMove('I will play.\nMove: Qxh7#')?.moveText, 'Qxh7#');
      expect(extractMove('Ход: e4')?.moveText, 'e4');
    });

    test('bare move', () {
      expect(extractMove('Nf3')?.moveText, 'Nf3');
      expect(extractMove('  `e2e4` ')?.moveText, 'e2e4');
      expect(extractMove('O-O-O')?.moveText, 'O-O-O');
    });

    test('falls back to the last move-shaped token', () {
      final result = extractMove(
        'Candidates are Nf3 and d4, but the critical try is cxd5.',
      );
      expect(result?.moveText, 'cxd5');
    });

    test('returns null when there is nothing move-like', () {
      expect(extractMove(''), isNull);
      expect(extractMove('I am not able to help with that request.'), isNull);
    });

    test('alternative key names', () {
      expect(extractMove('{"san":"Bb5+"}')?.moveText, 'Bb5+');
      expect(extractMove('{"uci":"g1f3"}')?.moveText, 'g1f3');
    });
  });
}
