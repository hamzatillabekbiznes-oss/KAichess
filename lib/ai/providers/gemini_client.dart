import 'dart:convert';

import 'package:http/http.dart' as http;

import '../llm_client.dart';

/// Google Gemini via `generateContent`.
class GeminiClient implements LlmClient {
  GeminiClient({
    required this.apiKey,
    String? baseUrl,
    http.Client? httpClient,
  })  : baseUrl = (baseUrl?.trim().isNotEmpty ?? false)
            ? baseUrl!.trim().replaceAll(RegExp(r'/+$'), '')
            : 'https://generativelanguage.googleapis.com/v1beta',
        _http = httpClient ?? http.Client();

  final String apiKey;
  final String baseUrl;
  final http.Client _http;

  @override
  Future<LlmCompletion> complete(LlmRequest request) async {
    final body = <String, dynamic>{
      'system_instruction': {
        'parts': [
          {'text': request.system},
        ],
      },
      'contents': [
        for (final m in request.messages)
          {
            'role': m.isAssistant ? 'model' : 'user',
            'parts': [
              {'text': m.text},
            ],
          },
      ],
      'generationConfig': {
        'maxOutputTokens': request.maxTokens,
        if (request.temperature != null) 'temperature': request.temperature,
      },
    };

    final uri = Uri.parse('$baseUrl/models/${request.model}:generateContent');

    final http.Response response;
    try {
      response = await _http.post(
        uri,
        headers: {
          'content-type': 'application/json',
          'x-goog-api-key': apiKey,
        },
        body: jsonEncode(body),
      );
    } catch (e) {
      throw LlmException('Сеть недоступна: $e', retryable: true);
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

    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      final feedback = decoded['promptFeedback'];
      throw LlmException(
        'Ответ без кандидатов${feedback == null ? '' : ': $feedback'}',
      );
    }

    final buffer = StringBuffer();
    final content = candidates.first is Map
        ? candidates.first['content']
        : null;
    if (content is Map && content['parts'] is List) {
      for (final part in content['parts'] as List) {
        if (part is Map && part['text'] is String) buffer.write(part['text']);
      }
    }

    final usage = decoded['usageMetadata'];
    return LlmCompletion(
      text: buffer.toString(),
      stopReason: candidates.first is Map
          ? candidates.first['finishReason'] as String?
          : null,
      inputTokens: usage is Map ? usage['promptTokenCount'] as int? : null,
      outputTokens:
          usage is Map ? usage['candidatesTokenCount'] as int? : null,
    );
  }

  static String _errorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        return (decoded['error']['message'] ?? body).toString();
      }
    } catch (_) {
      // fall through
    }
    return body.length > 400 ? '${body.substring(0, 400)}…' : body;
  }

  @override
  void close() => _http.close();
}
