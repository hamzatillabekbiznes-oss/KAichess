/// Provider-agnostic contract for a single chat completion.
library;

/// A chat turn sent to a model.
class ChatMessage {
  const ChatMessage.user(this.text) : isAssistant = false;
  const ChatMessage.assistant(this.text) : isAssistant = true;

  final String text;
  final bool isAssistant;

  String get role => isAssistant ? 'assistant' : 'user';
}

/// What a provider returned.
class LlmCompletion {
  const LlmCompletion({
    required this.text,
    this.inputTokens,
    this.outputTokens,
    this.stopReason,
  });

  final String text;
  final int? inputTokens;
  final int? outputTokens;
  final String? stopReason;
}

/// A provider-side failure. [retryable] marks transient faults (429/5xx/network).
class LlmException implements Exception {
  LlmException(this.message, {this.statusCode, this.retryable = false});

  final String message;
  final int? statusCode;
  final bool retryable;

  @override
  String toString() =>
      statusCode == null ? message : 'HTTP $statusCode: $message';
}

/// One call to a model: system prompt plus the conversation so far.
class LlmRequest {
  const LlmRequest({
    required this.model,
    required this.system,
    required this.messages,
    required this.maxTokens,
    this.effort,
    this.temperature,
  });

  final String model;
  final String system;
  final List<ChatMessage> messages;
  final int maxTokens;

  /// `low` | `medium` | `high` | `xhigh` | `max`, when the provider supports it.
  final String? effort;

  /// Left null for models that reject sampling parameters.
  final double? temperature;
}

abstract class LlmClient {
  Future<LlmCompletion> complete(LlmRequest request);

  void close();
}
