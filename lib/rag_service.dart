import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Client untuk backend RAG (FastAPI).
/// URL di-set saat build: --dart-define=RAG_BASE_URL=https://xxx
class RagService {
  static const String _baseUrl =
      String.fromEnvironment('RAG_BASE_URL', defaultValue: '');

  bool get isConfigured => _baseUrl.isNotEmpty;

  Future<RagAnswer> ask(String question, {String? context}) async {
    if (!isConfigured) {
      return RagAnswer(
        answer:
            'Chatbot RAG belum dikonfigurasi. Set RAG_BASE_URL saat build:\n'
            'flutter build apk --dart-define=RAG_BASE_URL=https://your-backend',
        sources: [],
        offline: true,
      );
    }
    final resp = await http
        .post(Uri.parse('$_baseUrl/ask'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'question': question,
              if (context != null) 'context': context,
            }))
        .timeout(const Duration(seconds: 90));
    if (resp.statusCode != 200) {
      throw Exception('RAG error ${resp.statusCode}: ${resp.body}');
    }
    final data = jsonDecode(utf8.decode(resp.bodyBytes));
    return RagAnswer(
      answer: data['answer'] ?? '',
      sources:
          (data['sources'] as List? ?? []).cast<Map<String, dynamic>>(),
      offline: false,
    );
  }
}

class RagAnswer {
  final String answer;
  final List<Map<String, dynamic>> sources;
  final bool offline;
  RagAnswer(
      {required this.answer, required this.sources, this.offline = false});
}
