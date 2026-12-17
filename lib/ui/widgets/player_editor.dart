import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../ai/player_config.dart';
import '../../ai/provider_catalog.dart';

/// Editor for one side of the match.
class PlayerEditor extends StatelessWidget {
  const PlayerEditor({
    super.key,
    required this.title,
    required this.config,
    required this.onChanged,
    required this.apiKey,
    required this.onApiKeyChanged,
  });

  final String title;
  final PlayerConfig config;
  final ValueChanged<PlayerConfig> onChanged;
  final String apiKey;
  final void Function(ProviderKind provider, String key) onApiKeyChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = config.info;
    final needsKey = info.needsApiKey;
    final keyMissing = needsKey && apiKey.trim().isEmpty;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                const Spacer(),
                if (keyMissing)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(Icons.key_off,
                        size: 16, color: theme.colorScheme.error),
                    label: const Text('нет ключа'),
                    labelStyle: theme.textTheme.labelSmall,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ProviderKind>(
              initialValue: config.provider,
              decoration: const InputDecoration(
                labelText: 'Провайдер',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (final kind in ProviderKind.values)
                  DropdownMenuItem(
                    value: kind,
                    child: Text(infoFor(kind).title,
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (kind) {
                if (kind == null) return;
                final next = infoFor(kind);
                onChanged(config.copyWith(
                  provider: kind,
                  model: next.defaultModel,
                  baseUrl: '',
                ));
              },
            ),
            if (info.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                info.note,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (!config.isLocal) ...[
              const SizedBox(height: 12),
              _ModelField(config: config, onChanged: onChanged),
              const SizedBox(height: 12),
              _ApiKeyField(
                provider: config.provider,
                hint: info.keyHint,
                value: apiKey,
                onChanged: (value) => onApiKeyChanged(config.provider, value),
              ),
              const SizedBox(height: 4),
              Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  title: Text('Дополнительно',
                      style: theme.textTheme.labelLarge),
                  children: [
                    _AdvancedOptions(config: config, onChanged: onChanged),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModelField extends StatefulWidget {
  const _ModelField({required this.config, required this.onChanged});

  final PlayerConfig config;
  final ValueChanged<PlayerConfig> onChanged;

  @override
  State<_ModelField> createState() => _ModelFieldState();
}

class _ModelFieldState extends State<_ModelField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.config.model);

  @override
  void didUpdateWidget(covariant _ModelField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.config.model != _controller.text) {
      _controller.text = widget.config.model;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = widget.config.info.modelSuggestions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controller,
          decoration: const InputDecoration(
            labelText: 'Модель (точный id)',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (value) =>
              widget.onChanged(widget.config.copyWith(model: value.trim())),
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final suggestion in suggestions)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(suggestion,
                      style: const TextStyle(fontSize: 11)),
                  onPressed: () {
                    _controller.text = suggestion;
                    widget.onChanged(
                        widget.config.copyWith(model: suggestion));
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ApiKeyField extends StatefulWidget {
  const _ApiKeyField({
    required this.provider,
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  final ProviderKind provider;
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_ApiKeyField> createState() => _ApiKeyFieldState();
}

class _ApiKeyFieldState extends State<_ApiKeyField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.value);
  bool _obscure = true;

  @override
  void didUpdateWidget(covariant _ApiKeyField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      obscureText: _obscure,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: 'API-ключ',
        hintText: widget.hint,
        border: const OutlineInputBorder(),
        isDense: true,
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Вставить из буфера',
              icon: const Icon(Icons.content_paste, size: 18),
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                final text = data?.text?.trim();
                if (text == null || text.isEmpty) return;
                _controller.text = text;
                widget.onChanged(text);
              },
            ),
            IconButton(
              tooltip: _obscure ? 'Показать' : 'Скрыть',
              icon: Icon(
                _obscure ? Icons.visibility : Icons.visibility_off,
                size: 18,
              ),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ],
        ),
      ),
      onChanged: widget.onChanged,
    );
  }
}

class _AdvancedOptions extends StatelessWidget {
  const _AdvancedOptions({required this.config, required this.onChanged});

  final PlayerConfig config;
  final ValueChanged<PlayerConfig> onChanged;

  static const List<String?> _efforts = [
    null,
    'low',
    'medium',
    'high',
    'xhigh',
    'max',
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          initialValue: config.baseUrl,
          decoration: InputDecoration(
            labelText: 'Base URL',
            hintText: config.info.defaultBaseUrl ?? '',
            helperText: 'Пусто — значение по умолчанию',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (value) => onChanged(config.copyWith(baseUrl: value)),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: '${config.maxTokens}',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'max tokens',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (value) {
                  final parsed = int.tryParse(value);
                  if (parsed != null && parsed > 0) {
                    onChanged(config.copyWith(maxTokens: parsed));
                  }
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String?>(
                initialValue: config.effort,
                decoration: const InputDecoration(
                  labelText: 'effort',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final effort in _efforts)
                    DropdownMenuItem(
                      value: effort,
                      child: Text(effort ?? 'по умолчанию'),
                    ),
                ],
                onChanged: (value) =>
                    onChanged(config.copyWith(effort: value)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: '${config.maxRetries}',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Повторов при ошибке',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (value) {
                  final parsed = int.tryParse(value);
                  if (parsed != null && parsed >= 0) {
                    onChanged(config.copyWith(maxRetries: parsed));
                  }
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                initialValue: config.temperature?.toString() ?? '',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'temperature',
                  hintText: 'пусто — не слать',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (value) {
                  if (value.trim().isEmpty) {
                    onChanged(config.copyWith(temperature: null));
                    return;
                  }
                  final parsed = double.tryParse(value.replaceAll(',', '.'));
                  if (parsed != null) {
                    onChanged(config.copyWith(temperature: parsed));
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<FailurePolicy>(
          initialValue: config.onFailure,
          decoration: const InputDecoration(
            labelText: 'Если модель не даёт легальный ход',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: [
            for (final policy in FailurePolicy.values)
              DropdownMenuItem(value: policy, child: Text(policy.label)),
          ],
          onChanged: (value) {
            if (value != null) onChanged(config.copyWith(onFailure: value));
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: config.extraInstructions,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Доп. инструкции в системный промпт',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (value) =>
              onChanged(config.copyWith(extraInstructions: value)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: config.includeLegalMoves,
          title: const Text('Передавать список легальных ходов'),
          subtitle: const Text('Резко снижает число невозможных ходов'),
          onChanged: (value) =>
              onChanged(config.copyWith(includeLegalMoves: value)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: config.includeHistory,
          title: const Text('Передавать историю партии'),
          onChanged: (value) =>
              onChanged(config.copyWith(includeHistory: value)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: config.thinkAloud,
          title: const Text('Просить короткий комментарий к ходу'),
          onChanged: (value) =>
              onChanged(config.copyWith(thinkAloud: value)),
        ),
      ],
    );
  }
}
