import 'package:material_ui/material_ui.dart';

import '../../chess/game.dart';
import '../../chess/types.dart';

/// Scrollable list of played moves with the engines' one-line comments.
class MoveHistoryView extends StatelessWidget {
  const MoveHistoryView({super.key, required this.game});

  final Game game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final history = game.history;

    if (history.isEmpty) {
      return Center(
        child: Text(
          'Ходов пока нет',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 4),
      reverse: true,
      itemCount: history.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final played = history[history.length - 1 - index];
        final moveNumber = (index == 0 ? history.length : history.length - index);
        final fullMove = ((moveNumber - 1) ~/ 2) + 1;
        final isWhite = played.by == PieceColor.white;

        return ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: CircleAvatar(
            radius: 14,
            backgroundColor: isWhite
                ? const Color(0xFFF7F3EC)
                : const Color(0xFF2B2B32),
            child: Text(
              '$fullMove',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isWhite ? Colors.black87 : Colors.white,
              ),
            ),
          ),
          title: Row(
            children: [
              Text(
                played.san,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              if (played.wasFallback)
                const Tooltip(
                  message: 'Ход подставлен автоматически',
                  child: Icon(Icons.warning_amber_rounded,
                      size: 15, color: Colors.orange),
                ),
              if (played.retries > 0) ...[
                const SizedBox(width: 4),
                Text(
                  '×${played.retries + 1}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.orange,
                  ),
                ),
              ],
              const Spacer(),
              if (played.elapsed != null)
                Text(
                  '${(played.elapsed!.inMilliseconds / 1000).toStringAsFixed(1)} с',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          subtitle: played.reasoning == null || played.reasoning!.trim().isEmpty
              ? null
              : Text(
                  played.reasoning!.trim(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
        );
      },
    );
  }
}
