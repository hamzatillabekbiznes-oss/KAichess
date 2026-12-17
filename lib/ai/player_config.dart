import 'provider_catalog.dart';

/// What to do when a model cannot produce a legal move.
enum FailurePolicy {
  randomMove('Сыграть случайный легальный ход'),
  forfeit('Засчитать поражение'),
  abortGame('Прервать партию');

  const FailurePolicy(this.label);
  final String label;
}

/// Everything that defines one side of the match.
class PlayerConfig {
  const PlayerConfig({
    this.provider = ProviderKind.anthropic,
    this.model = 'claude-opus-5-5',
    this.baseUrl = '',
    this.maxTokens = 2048,
    this.effort,
    this.temperature,
    this.maxRetries = 3,
    this.onFailure = FailurePolicy.randomMove,
    this.extraInstructions = '',
    this.includeLegalMoves = true,
    this.includeHistory = true,
    this.thinkAloud = true,
  });

  final ProviderKind provider;
  final String model;

  /// Empty means "use the provider default".
  final String baseUrl;
  final int maxTokens;

  /// `low` … `max`, or null to leave the provider default.
  final String? effort;
  final double? temperature;

  /// How many times to re-ask after an unusable answer.
  final int maxRetries;
  final FailurePolicy onFailure;
  final String extraInstructions;
  final bool includeLegalMoves;
  final bool includeHistory;

  /// Ask the model for a one-line explanation alongside the move.
  final bool thinkAloud;

  ProviderInfo get info => infoFor(provider);

  bool get isLocal =>
      provider == ProviderKind.localRandom ||
      provider == ProviderKind.localGreedy;

  String get effectiveBaseUrl =>
      baseUrl.trim().isNotEmpty ? baseUrl.trim() : (info.defaultBaseUrl ?? '');

  String get displayName => isLocal ? info.title : (model.isEmpty ? info.title : model);

  PlayerConfig copyWith({
    ProviderKind? provider,
    String? model,
    String? baseUrl,
    int? maxTokens,
    Object? effort = _sentinel,
    Object? temperature = _sentinel,
    int? maxRetries,
    FailurePolicy? onFailure,
    String? extraInstructions,
    bool? includeLegalMoves,
    bool? includeHistory,
    bool? thinkAloud,
  }) {
    return PlayerConfig(
      provider: provider ?? this.provider,
      model: model ?? this.model,
      baseUrl: baseUrl ?? this.baseUrl,
      maxTokens: maxTokens ?? this.maxTokens,
      effort: effort == _sentinel ? this.effort : effort as String?,
      temperature:
          temperature == _sentinel ? this.temperature : temperature as double?,
      maxRetries: maxRetries ?? this.maxRetries,
      onFailure: onFailure ?? this.onFailure,
      extraInstructions: extraInstructions ?? this.extraInstructions,
      includeLegalMoves: includeLegalMoves ?? this.includeLegalMoves,
      includeHistory: includeHistory ?? this.includeHistory,
      thinkAloud: thinkAloud ?? this.thinkAloud,
    );
  }

  Map<String, dynamic> toJson() => {
        'provider': provider.name,
        'model': model,
        'baseUrl': baseUrl,
        'maxTokens': maxTokens,
        'effort': effort,
        'temperature': temperature,
        'maxRetries': maxRetries,
        'onFailure': onFailure.name,
        'extraInstructions': extraInstructions,
        'includeLegalMoves': includeLegalMoves,
        'includeHistory': includeHistory,
        'thinkAloud': thinkAloud,
      };

  factory PlayerConfig.fromJson(Map<String, dynamic> json) {
    final provider = ProviderKind.values.firstWhere(
      (p) => p.name == json['provider'],
      orElse: () => ProviderKind.anthropic,
    );
    return PlayerConfig(
      provider: provider,
      model: (json['model'] as String?) ?? infoFor(provider).defaultModel,
      baseUrl: (json['baseUrl'] as String?) ?? '',
      maxTokens: (json['maxTokens'] as num?)?.toInt() ?? 2048,
      effort: json['effort'] as String?,
      temperature: (json['temperature'] as num?)?.toDouble(),
      maxRetries: (json['maxRetries'] as num?)?.toInt() ?? 3,
      onFailure: FailurePolicy.values.firstWhere(
        (p) => p.name == json['onFailure'],
        orElse: () => FailurePolicy.randomMove,
      ),
      extraInstructions: (json['extraInstructions'] as String?) ?? '',
      includeLegalMoves: json['includeLegalMoves'] as bool? ?? true,
      includeHistory: json['includeHistory'] as bool? ?? true,
      thinkAloud: json['thinkAloud'] as bool? ?? true,
    );
  }

  static const Object _sentinel = Object();
}
