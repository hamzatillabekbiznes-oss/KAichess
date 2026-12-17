import 'dart:convert';

import 'package:http/http.dart' as http;

import '../llm_client.dart';

/// Any OpenAI-compatible `/chat/completions` endpoint: OpenAI itself,
/// OpenRouter, Groq, Together, vLLM, LM Studio, Ollama and so on.
///
/// The parameter names moved around between API generations, so a 400 that
/// names `max_tokens`, `max_completion_tokens` or `temperature` is retried
/// once with that parameter adjusted instead of failing the move.
class OpenAiCompatibleClient implements LlmClient {
  OpenAiCompatibleClient({
    required this.apiKey,
    required String baseUrl,
    this.extraHeaders = const {},
    http.Client? httpClient,
  })  : baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _http = httpClient ?? http.Client();

  final String apiKey;
  final String baseUrl;
  final Map<String, String> extraHeaders;
  final http.Client _http;

  @override
  Future<LlmCompletion> complete(LlmRequest request) =>
      _attempt(request, useCompletionTokens: false, allowTemperature: true);

  Future<LlmCompletion> _attempt(
    LlmRequest request, {
    required bool useCompletionTokens,
    required bool allowTemperature,
  }) async {
    final body = <String, dynamic>{
      'model': request.model,
      'messages': [
        {'role': 'system', 'content': request.system},
        for (final m in request.messages)
          {'role': m.role, 'content': m.text},
      ],
      if (useCompletionTokens)
        'max_completion_tokens': request.maxTokens
      else
        'max_tokens': request.maxTokens,
      if (allowTemperature && request.temperature != null)
        'temperature': request.temperature,
      if (request.effort != null) 'reasoning_effort': request.effort,
    };

    final http.Response response;
    try {
      response = await _http.post(
        Uri.parse('$baseUrl/chat/completions'),
        headers: {
          'content-type': 'application/json',
          'authorization': 'Bearer $apiKey',
          ...extraHeaders,
        },
        body: jsonEncode(body),
      );
    } catch (e) {
      throw LlmException('Сеть недоступна: $e', retryable: true);
    }

    if (response.statusCode == 400) {
      final text = response.body.toLowerCase();
      if (!useCompletionTokens && text.contains('max_completion_tokens')) {
        return _attempt(
          request,
          useCompletionTokens: true,
          allowTemperature: allowTemperature,
        );
      }
      if (useCompletionTokens && text.contains("'max_tokens'")) {
        return _attempt(
          request,
          useCompletionTokens: false,
          allowTemperature: allowTemperature,
        );
      }
      if (allowTemperature && text.contains('temperature')) {
        return _attempt(
          request,
          useCompletionTokens: useCompletionTokens,
          allowTemperature: false,
        );
      }
    }

    if (response.statusCode != 200) {
      throw LlmException(
        _errorMessage(response.body),
        statusCode: response.statusCode,
        retryable: response.statusCode == 429 || response.statusCode >= 500,
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw LlmException('Неожиданный ответ API');
    }
    // Some gateways answer 200 with an error payload.
    if (decoded['error'] != null && decoded['choices'] == null) {
      throw LlmException(decoded['error'].toString());
    }

    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      throw LlmException('Ответ без choices');
    }
    final message = choices.first is Map ? choices.first['message'] : null;
    var text = '';
    if (message is Map) {
      final content = message['content'];
      if (content is String) {
        text = content;
      } else if (content is List) {
        // Some providers return content as a list of parts.
        text = content
            .map((part) => part is Map ? (part['text'] ?? '') : part)
            .join();
      }
      // Reasoning models may put the answer only in `reasoning_content`.
      if (text.trim().isEmpty && message['reasoning_content'] is String) {
        text = message['reasoning_content'] as String;
      }
    }

    final usage = decoded['usage'];
    return LlmCompletion(
      text: text,
      stopReason: choices.first is Map
          ? choices.first['finish_reason'] as String?
          : null,
      inputTokens: usage is Map ? usage['prompt_tokens'] as int? : null,
      outputTokens: usage is Map ? usage['completion_tokens'] as int? : null,
    );
  }

  static String _errorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] != null) {
        final error = decoded['error'];
        if (error is Map) return (error['message'] ?? error).toString();
        return error.toString();
      }
    } catch (_) {
      // fall through
    }
    return body.length > 400 ? '${body.substring(0, 400)}…' : body;
  }

  @override
  void close() => _http.close();
}
