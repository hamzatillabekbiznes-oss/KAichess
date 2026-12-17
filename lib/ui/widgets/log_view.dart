import 'package:material_ui/material_ui.dart';

import '../../chess/types.dart';
import '../../state/match_controller.dart';

/// Raw activity log: requests, retries, substituted moves, errors.
class LogView extends StatelessWidget {
  const LogView({super.key, required this.entries});

  final List<LogEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (entries.isEmpty) {
      return Center(
        child: Text(
          'Лог пуст',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[entries.length - 1 - index];
        final time = entry.time;
        String two(int v) => v.toString().padLeft(2, '0');

        Color color;
        if (entry.isError) {
          color = theme.colorScheme.error;
        } else if (entry.color == PieceColor.white) {
          color = const Color(0xFFE8E2D6);
        } else if (entry.color == PieceColor.black) {
          color = const Color(0xFF9FB4D8);
        } else {
          color = theme.colorScheme.onSurfaceVariant;
        }

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${two(time.hour)}:${two(time.minute)}:'
                      '${two(time.second)}  ',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant
                        .withValues(alpha: 0.7),
                  ),
                ),
                TextSpan(text: entry.text),
              ],
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: color,
              fontFamily: 'monospace',
              height: 1.35,
            ),
          ),
        );
      },
    );
  }
}
