import 'package:material_ui/material_ui.dart';

import '../chess/types.dart';
import '../state/match_controller.dart';
import '../state/settings_store.dart';
import 'match_page.dart';
import 'online_lobby_page.dart';
import 'settings_page.dart';

/// Mode picker — the app's entry screen.
class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.store,
    required this.controller,
  });

  final SettingsStore store;
  final MatchController controller;

  Future<void> _openMatch(BuildContext context, {bool autoStart = false}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MatchPage(
          store: store,
          controller: controller,
          autoStart: autoStart,
        ),
      ),
    );
  }

  Future<PieceColor?> _askColor(BuildContext context) {
    return showDialog<PieceColor>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Каким цветом играете?'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(PieceColor.white),
            child: const Text('Белыми — ходить первым'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(PieceColor.black),
            child: const Text('Чёрными'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Шахматы'),
        actions: [
          IconButton(
            tooltip: 'Настройки',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsPage(store: store),
              ),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Выберите режим',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Полные правила: рокировка, взятие на проходе, превращение, '
              'пат, 50 ходов, троекратное повторение.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            _ModeCard(
              icon: Icons.memory,
              title: GameMode.aiVsAi.label,
              subtitle: 'Две языковые модели играют друг с другом. '
                  'Нужны API-ключи.',
              badge: store.isReady ? null : 'нужен ключ',
              onTap: () {
                controller.setupLocal(GameMode.aiVsAi);
                _openMatch(context);
              },
            ),
            _ModeCard(
              icon: Icons.psychology_alt,
              title: GameMode.humanVsAi.label,
              subtitle: 'Вы против модели из настроек игрока A.',
              badge: store.hasKeyFor(store.playerA.provider) ? null : 'нужен ключ',
              onTap: () async {
                final color = await _askColor(context);
                if (color == null || !context.mounted) return;
                controller.setupLocal(GameMode.humanVsAi, humanColor: color);
                _openMatch(context, autoStart: true);
              },
            ),
            _ModeCard(
              icon: Icons.people_alt,
              title: GameMode.humanVsHuman.label,
              subtitle: 'Обычные шахматы вдвоём на одном устройстве, '
                  'с откатом хода.',
              onTap: () {
                controller.setupLocal(GameMode.humanVsHuman);
                _openMatch(context, autoStart: true);
              },
            ),
            _ModeCard(
              icon: Icons.wifi_tethering,
              title: GameMode.online.label,
              subtitle: 'Прямое соединение между устройствами: одно из них '
                  'и есть сервер. Без сторонних серверов.',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OnlineLobbyPage(
                    store: store,
                    controller: controller,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, size: 32, color: theme.colorScheme.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(title,
                              style: theme.textTheme.titleMedium),
                        ),
                        if (badge != null) ...[
                          const SizedBox(width: 8),
                          Chip(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            label: Text(badge!),
                            labelStyle: theme.textTheme.labelSmall,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
