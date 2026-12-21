import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;


/// Gateway AI tunggal AlergiQ.
///
/// Semua panggilan AI (chat, identifikasi, ringkasan label, vision) lewat
/// backoffice (bank API-key Google AI Studio di sisi server). Tidak ada API key
/// yang disimpan di client. Base URL bisa di-override saat build:
///   flutter build apk --dart-define=BACKOFFICE_URL=https://xxx.vercel.app
class BackofficeAi {
  static const String baseUrl = String.fromEnvironment(
    'BACKOFFICE_URL',
    defaultValue: 'https://alergiq-backoffice.vercel.app',
  );

  /// Kirim prompt ke `/api/chat`. Mengembalikan jawaban (sudah di-trim) atau
  /// `null` bila gagal apa pun (offline, timeout, server menolak, jawaban kosong).
  static Future<String?> complete({
    required String system,
    required String prompt,
    Uint8List? imageBytes,
    String? imageMimeType,
    Duration timeout = const Duration(seconds: 50),
  }) async {
    try {
      final body = <String, dynamic>{
        'system': system,
        'prompt': prompt,
        if (imageBytes != null && imageBytes.isNotEmpty) ...{
          'imageBase64': base64Encode(imageBytes),
          'imageMimeType': imageMimeType ?? 'image/jpeg',
        },
      };
      final resp = await http
          .post(
            Uri.parse('$baseUrl/api/chat'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(timeout);
      if (resp.statusCode != 200) {
        debugPrint('BackofficeAi /api/chat HTTP ${resp.statusCode}');
        return null;
      }
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      if (data is! Map || data['ok'] != true) {
        debugPrint(
            'BackofficeAi /api/chat not ok: ${data is Map ? data['message'] : data}');
        return null;
      }
      final answer = (data['answer'] ?? '').toString().trim();
      return answer.isEmpty ? null : answer;
    } on SocketException catch (e) {
      // Jelas offline / DNS gagal: fail-fast, fallback offline langsung dipakai.
      debugPrint('BackofficeAi offline (SocketException): $e');
      return null;
    } on TimeoutException catch (e) {
      debugPrint('BackofficeAi timeout: $e');
      return null;
    } catch (e) {
      debugPrint('BackofficeAi error: $e');
      return null;
    }
  }

  /// Cek cepat apakah AI backoffice siap (ada key aktif). `false` bila error.
  static Future<bool> isAiReady() async {
    try {
      final resp = await http
          .get(Uri.parse(
              '$baseUrl/api/health?_cb=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return false;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      return data is Map && data['ok'] == true && data['aiReady'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Buang blok reasoning (`<think>...</think>`) dan pagar kode markdown.
  static String stripReasoning(String raw) {
    var text = raw;
    text = text.replaceAll(
        RegExp(r'<think>.*?</think>', dotAll: true, caseSensitive: false), '');
    if (text.toLowerCase().contains('</think>')) {
      text = text.split(RegExp(r'</think>', caseSensitive: false)).last;
    }
    text = text.replaceAll(RegExp(r'```(json)?', caseSensitive: false), '');
    return text.trim();
  }

  /// Ekstrak objek JSON pertama yang valid (Map) dari teks jawaban AI.
  /// Mengembalikan `null` bila tidak ada.
  static Map<String, dynamic>? extractJsonObject(String raw) {
    final text = stripReasoning(raw);
    for (final cand in _jsonCandidates(text)) {
      try {
        final decoded = jsonDecode(cand);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {/* kandidat berikutnya */}
    }
    return null;
  }

  static List<String> _jsonCandidates(String text) {
    final candidates = <String>[];
    final direct = RegExp(r'\{.*\}', dotAll: true).firstMatch(text);
    if (direct != null) candidates.add(direct.group(0)!);
    // scan objek seimbang (brace counting, string-aware)
    final stack = <int>[];
    var inStr = false, esc = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (inStr) {
        if (esc) {
          esc = false;
        } else if (c == r'\') {
          esc = true;
        } else if (c == '"') {
          inStr = false;
        }
        continue;
      }
      if (c == '"') {
        inStr = true;
      } else if (c == '{') {
        stack.add(i);
      } else if (c == '}' && stack.isNotEmpty) {
        final start = stack.removeLast();
        if (stack.isEmpty) candidates.add(text.substring(start, i + 1));
      }
    }
    return candidates;
  }

  /// Optional explanation only. The local screening is always available first.
  static Future<String?> explainScreening(String prompt) async {
    final raw = await complete(
      system: 'Jelaskan skrining AlergiQ sebagai informasi edukasi. '
          'Jangan menyimpulkan diagnosis, membuat persentase, atau menurunkan urgensi. '
          'Jika data kurang, minta rincian. Jawab singkat dalam bahasa Indonesia tanpa Markdown.',
      prompt: prompt,
      timeout: const Duration(seconds: 15),
    );
    if (raw == null) return null;
    final text = stripReasoning(raw).trim();
    return text.isEmpty ? null : text;
  }
}

class IdentificationResult {
  final List<AllergyProb> results;
  final String advice;
  final String severity;
  final String engine; // 'ai' | 'offline_expert'

  IdentificationResult({
    required this.results,
    required this.advice,
    this.severity = 'ringan',
    this.engine = 'ai',
  });

  factory IdentificationResult.fromJson(Map<String, dynamic> json) {
    final list = (json['results'] as List? ?? [])
        .map((e) => AllergyProb.fromJson(e as Map<String, dynamic>))
        .toList();
    list.sort((a, b) => b.probability.compareTo(a.probability));
    return IdentificationResult(
      results: list,
      advice: json['advice'] as String? ?? 'Konsultasikan dengan dokter.',
      severity: json['severity'] as String? ?? 'ringan',
      engine: json['engine'] as String? ?? 'ai',
    );
  }
}

class AllergyProb {
  final String type;
  final int probability;
  final String reason;

  AllergyProb({
    required this.type,
    required this.probability,
    this.reason = '',
  });

  factory AllergyProb.fromJson(Map<String, dynamic> json) => AllergyProb(
        type: json['type'] as String? ?? '',
        probability: ((json['probability'] as num?) ?? 0).clamp(0, 100).toInt(),
        reason: json['reason'] as String? ?? '',
      );

  String get label => switch (type) {
        'kontak' => 'Alergi Kontak',
        'makanan' => 'Alergi Makanan',
        'debu' => 'Alergi Debu',
        'obat' => 'Alergi Obat',
        _ => type,
      };
}
