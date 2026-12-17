import 'dart:convert';

import 'package:http/http.dart' as http;

import '../llm_client.dart';

/// Claude via the Messages API (`POST /v1/messages`).
///
/// Current Claude models reject `temperature`/`top_p` and cannot have thinking
/// disabled, so neither is sent; depth is steered with `output_config.effort`.
class AnthropicClient implements LlmClient {
  AnthropicClient({
    required this.apiKey,
    String? baseUrl,
    http.Client? httpClient,
  })  : baseUrl = (baseUrl?.trim().isNotEmpty ?? false)
            ? baseUrl!.trim().replaceAll(RegExp(r'/+$'), '')
            : 'https://api.anthropic.com',
        _http = httpClient ?? http.Client();

  final String apiKey;
  final String baseUrl;
  final http.Client _http;

  static const String apiVersion = '2023-06-01';

  @override
  Future<LlmCompletion> complete(LlmRequest request) async {
    final body = <String, dynamic>{
      'model': request.model,
      'max_tokens': request.maxTokens,
      'system': request.system,
      'messages': [
        for (final m in request.messages)
          {
            'role': m.role,
            'content': [
              {'type': 'text', 'text': m.text},
            ],
          },
      ],
    };
    if (request.effort != null) {
      body['output_config'] = {'effort': request.effort};
    }

    final http.Response response;
    try {
      response = await _http.post(
        Uri.parse('$baseUrl/v1/messages'),
        headers: {
          'content-type': 'application/json',
          'x-api-key': apiKey,
          'anthropic-version': apiVersion,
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

    final stopReason = decoded['stop_reason'] as String?;
    if (stopReason == 'refusal') {
      final details = decoded['stop_details'];
      final explanation = details is Map ? details['explanation'] : null;
      throw LlmException(
        'Модель отклонила запрос${explanation == null ? '' : ': $explanation'}',
      );
    }

    // Thinking blocks come back with empty text; only `text` blocks matter.
    final buffer = StringBuffer();
    final content = decoded['content'];
    if (content is List) {
      for (final block in content) {
        if (block is Map && block['type'] == 'text') {
          buffer.write(block['text'] ?? '');
        }
      }
    }

    final usage = decoded['usage'];
    return LlmCompletion(
      text: buffer.toString(),
      stopReason: stopReason,
      inputTokens: usage is Map ? usage['input_tokens'] as int? : null,
      outputTokens: usage is Map ? usage['output_tokens'] as int? : null,
    );
  }

  static String _errorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        return (decoded['error']['message'] ?? body).toString();
      }
    } catch (_) {
      // fall through to the raw body
    }
    return body.length > 400 ? '${body.substring(0, 400)}…' : body;
  }

  @override
  void close() => _http.close();
}
