import 'package:material_ui/material_ui.dart';

import '../ai/provider_catalog.dart';
import '../state/settings_store.dart';
import 'widgets/player_editor.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.store});

  final SettingsStore store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final theme = Theme.of(context);
        final match = store.matchSettings;

        return Scaffold(
          appBar: AppBar(title: const Text('Настройки')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              if (!store.keysAreEncrypted)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Card(
                    color: theme.colorScheme.errorContainer,
                    child: ListTile(
                      leading: Icon(Icons.lock_open,
                          color: theme.colorScheme.onErrorContainer),
                      title: Text(
                        'Защищённое хранилище недоступно',
                        style: TextStyle(
                            color: theme.colorScheme.onErrorContainer),
                      ),
                      subtitle: Text(
                        'Ключи сохраняются в обычных настройках приложения, '
                        'без шифрования.',
                        style: TextStyle(
                            color: theme.colorScheme.onErrorContainer),
                      ),
                    ),
                  ),
                ),
              PlayerEditor(
                title: 'Игрок A — белые в первой партии',
                config: store.playerA,
                onChanged: store.setPlayerA,
                apiKey: store.apiKeyFor(store.playerA.provider),
                onApiKeyChanged: store.setApiKey,
              ),
              PlayerEditor(
                title: 'Игрок B — чёрные в первой партии',
                config: store.playerB,
                onChanged: store.setPlayerB,
                apiKey: store.apiKeyFor(store.playerB.provider),
                onApiKeyChanged: store.setApiKey,
              ),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Матч', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              initialValue: '${match.gamesTotal}',
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Партий в матче',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              onChanged: (value) {
                                final parsed = int.tryParse(value);
                                if (parsed != null && parsed > 0) {
                                  store.setMatchSettings(
                                      match.copyWith(gamesTotal: parsed));
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              initialValue: '${match.maxPlies}',
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Лимит полуходов',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              onChanged: (value) {
                                final parsed = int.tryParse(value);
                                if (parsed != null && parsed > 1) {
                                  store.setMatchSettings(
                                      match.copyWith(maxPlies: parsed));
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: match.swapColors,
                        title: const Text('Меняться цветом между партиями'),
                        onChanged: (value) => store.setMatchSettings(
                            match.copyWith(swapColors: value)),
                      ),
                      const SizedBox(height: 4),
                      Text('Пауза между ходами: ${match.moveDelayMs} мс',
                          style: theme.textTheme.bodyMedium),
                      Slider(
                        value: match.moveDelayMs.toDouble().clamp(0, 5000),
                        min: 0,
                        max: 5000,
                        divisions: 50,
                        label: '${match.moveDelayMs} мс',
                        onChanged: (value) => store.setMatchSettings(
                            match.copyWith(moveDelayMs: value.round())),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        initialValue: match.startFen,
                        decoration: const InputDecoration(
                          labelText: 'Стартовая позиция (FEN)',
                          hintText: 'пусто — начальная расстановка',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (value) => store.setMatchSettings(
                            match.copyWith(startFen: value)),
                      ),
                    ],
                  ),
                ),
              ),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ключи по провайдерам',
                          style: theme.textTheme.titleMedium),
                      Text(
                        'Один ключ на провайдера — он общий для обоих игроков.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final kind in ProviderKind.values)
                        if (infoFor(kind).needsApiKey)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(infoFor(kind).title),
                            subtitle: Text(
                              store.apiKeyFor(kind).isEmpty
                                  ? 'не задан'
                                  : 'сохранён (${_mask(store.apiKeyFor(kind))})',
                            ),
                            trailing: store.apiKeyFor(kind).isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Удалить ключ',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () =>
                                        store.setApiKey(kind, ''),
                                  ),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _mask(String key) {
    if (key.length <= 8) return '••••';
    return '${key.substring(0, 4)}…${key.substring(key.length - 4)}';
  }
}
