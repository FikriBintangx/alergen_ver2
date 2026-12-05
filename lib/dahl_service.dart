import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'expert_engine.dart';
import 'skin_vision_service.dart';

/// LLM service using the Dahl inference API.
/// API key di-pass via --dart-define (JANGAN hardcode):
///   flutter build apk --dart-define=DAHL_API_KEY=dahl_xxx --dart-define=DAHL_MODEL=MiniMaxAI/MiniMax-M2.7
///
/// Koneksi: HTTPS normal (izin INTERNET sudah ada di manifest sejak v1.3.2)
/// + retry 3x dengan delay untuk network yang rewel.
class DahlService {
  static const String _host = 'inference.dahl.global';
  static const String _baseUrl = String.fromEnvironment('DAHL_BASE_URL',
      defaultValue: 'https://$_host/v1');
  static const String _apiKey = String.fromEnvironment('DAHL_API_KEY');
  static const String _model = String.fromEnvironment('DAHL_MODEL',
      defaultValue: 'MiniMaxAI/MiniMax-M2.7');

  bool get isConfigured => _apiKey.isNotEmpty;

  /// Akses key/model untuk fitur lain (scan label summary).
  static String dahlKey() => _apiKey;
  static String dahlModel() => _model;

  /// Kirim ringkasan gejala + jawaban kuesioner ke LLM,
  /// minta hasil identifikasi dalam format JSON.
  Future<IdentificationResult> identify({
    required List<String> symptoms,
    required int age,
    required String gender,
    required String allergyHistory,
    required List<String> triggers,
    String? photoNote,
    List<VisionPrediction>? visionPredictions,
  }) async {
    if (!isConfigured) {
      return ExpertEngine.identify(
        symptoms: symptoms,
        age: age,
        gender: gender,
        allergyHistory: allergyHistory,
        triggers: triggers,
        photoNote: photoNote,
        visionPredictions: visionPredictions,
      );
    }

    final prompt = '''
Kamu adalah asisten identifikasi alergi berbasis knowledge base. Analisis data pasien berikut dan hasilkan kemungkinan jenis alergi dalam format JSON MURNI (tanpa markdown, tanpa penjelasan di luar JSON).

DATA PASIEN:
- Gejala: ${symptoms.join(', ')}
- Usia: $age
- Gender: $gender
- Riwayat alergi: $allergyHistory
- Pemicu yang dicurigai: ${triggers.join(', ')}
${photoNote != null ? '- Catatan foto kulit: $photoNote' : ''}

Jenis alergi yang mungkin: kontak, makanan, debu, obat.

OUTPUT FORMAT (JSON murni):
{"results":[{"type":"kontak","probability":90,"reason":"singkat alasan"},{"type":"makanan","probability":30,"reason":"singkat alasan"}],"advice":"saran singkat hindari pemicu & konsultasi dokter","severity":"ringan|sedang|berat"}
''';

    final body = jsonEncode({
      'model': _model,
      'messages': [
        {'role': 'user', 'content': prompt}
      ],
      'max_tokens': 3000,
      'temperature': 0.3,
    });

    try {
      final resp = await _postWithRetry(() => http.post(
            Uri.parse('$_baseUrl/chat/completions'),
            headers: {
              'Authorization': 'Bearer $_apiKey',
              'Content-Type': 'application/json',
            },
            body: body,
          ).timeout(const Duration(seconds: 12)));

      if (resp.statusCode != 200) {
        throw Exception('Dahl API error ${resp.statusCode}: ${resp.body}');
      }

      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      final content = data['choices'][0]['message']['content'] as String? ?? '';
      return _parseResult(content);
    } catch (e) {
      debugPrint('DahlService offline/error fallback -> ExpertEngine: $e');
      return ExpertEngine.identify(
        symptoms: symptoms,
        age: age,
        gender: gender,
        allergyHistory: allergyHistory,
        triggers: triggers,
        photoNote: photoNote,
        visionPredictions: visionPredictions,
      );
    }
  }

  /// Retry cepat 2x untuk jaringan tidak stabil; fail-fast tanpa retry saat SocketException (offline).
  Future<http.Response> _postWithRetry(
      Future<http.Response> Function() fn) async {
    Object? lastErr;
    for (var i = 0; i < 2; i++) {
      try {
        final r = await fn();
        if (r.statusCode == 200) return r;
        lastErr = Exception('HTTP ${r.statusCode}: ${respBodySnippet(r.body)}');
      } on SocketException catch (e) {
        // Jelas offline / DNS gagal — jangan buang waktu retry
        debugPrint('Dahl fail-fast offline (SocketException): $e');
        rethrow;
      } catch (e) {
        lastErr = e;
        debugPrint('Dahl attempt ${i + 1} failed: $e');
      }
      if (i == 0) {
        await Future.delayed(const Duration(seconds: 1));
      }
    }
    throw lastErr ?? Exception('Dahl request failed');
  }

  static String respBodySnippet(String body) =>
      body.length > 200 ? '${body.substring(0, 200)}...' : body;

  /// Buang blok reasoning, lalu ekstrak objek JSON yang VALID.
  /// Model kadang nge-echo contoh dari prompt — jadi jangan regex greedy;
  /// scan semua kandidat {...} dan parse yang pertama valid berbentuk hasil.
  IdentificationResult _parseResult(String raw) {
    var text = raw;
    text = text.replaceAll(
        RegExp(r'<think>.*?</think>', dotAll: true, caseSensitive: false), '');
    if (text.toLowerCase().contains('</think>')) {
      text = text.split(RegExp(r'</think>', caseSensitive: false)).last;
    }
    text = text.replaceAll(RegExp(r'```(json)?'), '');

    // kandidat: coba seluruh teks dulu, lalu objek-objek seimbang {...}
    final candidates = <String>[];
    final direct = RegExp(r'\{.*\}', dotAll: true).firstMatch(text);
    if (direct != null) candidates.add(direct.group(0)!);
    // scan objek seimbang (brace counting, string-aware)
    final stack = <int>[];
    var inStr = false, esc = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (inStr) {
        if (esc) { esc = false; } else if (c == r'\') { esc = true; } else if (c == '"') { inStr = false; }
        continue;
      }
      if (c == '"') inStr = true;
      else if (c == '{') stack.add(i);
      else if (c == '}' && stack.isNotEmpty) {
        final start = stack.removeLast();
        if (stack.isEmpty) candidates.add(text.substring(start, i + 1));
      }
    }

    for (final cand in candidates) {
      try {
        final decoded = jsonDecode(cand);
        if (decoded is Map<String, dynamic>) {
          if (decoded.containsKey('results')) {
            return IdentificationResult.fromJson(decoded);
          }
          // objek tunggal hasil? {"type":..., "probability":...}
          if (decoded.containsKey('type') && decoded.containsKey('probability')) {
            return IdentificationResult.fromJson({
              'results': [decoded],
              'advice': decoded['advice'] ?? 'Konsultasikan dengan dokter.',
            });
          }
        }
        if (decoded is List) {
          return IdentificationResult.fromJson({
            'results': decoded,
            'advice': 'Konsultasikan dengan dokter.',
          });
        }
      } catch (_) {/* kandidat berikutnya */}
    }
    debugPrint('Parse fail. RAW: $raw');
    throw const FormatException('Tidak menemukan JSON hasil yang valid');
  }

  /// Upload foto → (opsional) dikirim sebagai catatan teks sederhana.
  /// Untuk sekarang: catatan lokal saja (Dahl free tier: text-only).
  Future<String> photoNoteFromImage(File image) async {
    final size = await image.length();
    return 'Pasien mengunggah foto ruam kulit (${(size / 1024).toStringAsFixed(0)} KB).';
  }
}

class IdentificationResult {
  final List<AllergyProb> results;
  final String advice;
  final String severity;
  final String engine; // 'dahl_ai' | 'offline_expert'

  IdentificationResult({
    required this.results,
    required this.advice,
    this.severity = 'ringan',
    this.engine = 'dahl_ai',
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
      engine: json['engine'] as String? ?? 'dahl_ai',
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
        probability:
            ((json['probability'] as num?) ?? 0).clamp(0, 100).toInt(),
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
