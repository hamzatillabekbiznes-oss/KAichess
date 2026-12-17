/// Which backends a player can be driven by.
enum ProviderKind {
  anthropic,
  openai,
  google,
  openrouter,
  customOpenAi,
  localRandom,
  localGreedy,
}

class ProviderInfo {
  const ProviderInfo({
    required this.kind,
    required this.title,
    required this.needsApiKey,
    this.defaultBaseUrl,
    this.modelSuggestions = const [],
    this.keyHint = '',
    this.note = '',
    this.editableBaseUrl = false,
  });

  final ProviderKind kind;
  final String title;
  final bool needsApiKey;
  final String? defaultBaseUrl;
  final List<String> modelSuggestions;
  final String keyHint;
  final String note;
  final bool editableBaseUrl;

  String get defaultModel =>
      modelSuggestions.isEmpty ? '' : modelSuggestions.first;
}

/// Model ids change often. Anthropic ids below are current; the rest are
/// format examples — check the provider's own docs for the exact string.
const Map<ProviderKind, ProviderInfo> providerCatalog = {
  ProviderKind.anthropic: ProviderInfo(
    kind: ProviderKind.anthropic,
    title: 'Anthropic · Claude',
    needsApiKey: true,
    defaultBaseUrl: 'https://api.anthropic.com',
    editableBaseUrl: true,
    keyHint: 'sk-ant-…',
    modelSuggestions: [
      'claude-opus-5-5',
      'claude-sonnet-5-5',
      'claude-haiku-5-5',
      'claude-opus-5',
      'claude-fable-5-2',
    ],
    note: 'Ключ создаётся в Anthropic Console.',
  ),
  ProviderKind.openai: ProviderInfo(
    kind: ProviderKind.openai,
    title: 'OpenAI',
    needsApiKey: true,
    defaultBaseUrl: 'https://api.openai.com/v1',
    editableBaseUrl: true,
    keyHint: 'sk-…',
    modelSuggestions: ['gpt-5.1', 'gpt-5', 'o4-mini'],
    note: 'Список моделей сверяйте с документацией OpenAI — id меняются.',
  ),
  ProviderKind.google: ProviderInfo(
    kind: ProviderKind.google,
    title: 'Google · Gemini',
    needsApiKey: true,
    defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    editableBaseUrl: true,
    keyHint: 'AIza…',
    modelSuggestions: ['gemini-2.5-pro', 'gemini-2.5-flash'],
    note: 'Ключ из Google AI Studio. Id моделей сверяйте с документацией.',
  ),
  ProviderKind.openrouter: ProviderInfo(
    kind: ProviderKind.openrouter,
    title: 'OpenRouter',
    needsApiKey: true,
    defaultBaseUrl: 'https://openrouter.ai/api/v1',
    editableBaseUrl: true,
    keyHint: 'sk-or-…',
    modelSuggestions: [
      'anthropic/claude-opus-5-5',
      'openai/gpt-5.1',
      'google/gemini-2.5-pro',
      'deepseek/deepseek-chat',
    ],
    note: 'Один ключ на все модели. Формат id: вендор/модель.',
  ),
  ProviderKind.customOpenAi: ProviderInfo(
    kind: ProviderKind.customOpenAi,
    title: 'Свой OpenAI-совместимый сервер',
    needsApiKey: true,
    defaultBaseUrl: 'http://localhost:11434/v1',
    editableBaseUrl: true,
    keyHint: 'любая строка, если сервер не требует ключ',
    note: 'Ollama, LM Studio, vLLM, Groq, Together — любой /chat/completions.',
  ),
  ProviderKind.localRandom: ProviderInfo(
    kind: ProviderKind.localRandom,
    title: 'Локально · случайные ходы',
    needsApiKey: false,
    note: 'Без сети и без ключа. Удобно проверить приложение.',
  ),
  ProviderKind.localGreedy: ProviderInfo(
    kind: ProviderKind.localGreedy,
    title: 'Локально · перебор на 2 полухода',
    needsApiKey: false,
    note: 'Простой материальный поиск. Без сети и без ключа.',
  ),
};

ProviderInfo infoFor(ProviderKind kind) => providerCatalog[kind]!;
