import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'backoffice_ai.dart';
import 'data_loader.dart';

/// Client AI Chat via unified AlergiQ Web API (`https://alergiq.vercel.app/api/chat`)
/// dengan auto-fallback ke `BackofficeAi`, opsional FastAPI RAG, dan `OfflineRagEngine`.
class RagService {
  static const String _webChatUrl = String.fromEnvironment(
    'ALERG_WEB_CHAT_URL',
    defaultValue: 'https://alergiq.vercel.app/api/chat',
  );

  static const String _baseUrl =
      String.fromEnvironment('RAG_BASE_URL', defaultValue: '');

  bool get isConfigured => _baseUrl.isNotEmpty;

  static String _cleanSymbols(String raw) {
    return raw
        .replaceAll(RegExp(r'\*\*|\*|`'), '')
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^[-_]{3,}\s*$', multiLine: true), '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  Future<RagAnswer> ask(
    String question, {
    String? context,
    List<Map<String, String>>? history,
    bool forceOffline = false,
  }) async {
    if (forceOffline) {
      final kb = await OfflineRagEngine.ask(question);
      return RagAnswer(
        answer: _cleanSymbols(kb.answer),
        sources: kb.sources,
        engine: 'dataset',
      );
    }

    final userPrompt = context != null && context.trim().isNotEmpty
        ? 'Konteks tambahan: $context\n\nPertanyaan: $question'
        : question;

    final recent = history == null ? const <Map<String, String>>[] :
        history.skip(history.length > 6 ? history.length - 6 : 0).toList();
    // 1. Primary: Unified AlergiQ Web API (/api/chat)
    try {
      final resp = await http
          .post(
            Uri.parse(_webChatUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'message': userPrompt,
              'history': recent,
            }),
          )
          .timeout(const Duration(seconds: 60));
      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes));
        if (data is Map) {
          final rawAnswer = (data['answer'] ?? '').toString();
          final cleaned = _cleanSymbols(BackofficeAi.stripReasoning(rawAnswer));
          if (cleaned.isNotEmpty) {
            final rawCitations = (data['citations'] as List?) ?? const [];
            final sources = rawCitations.whereType<Map>().map((c) {
              final title = (c['title'] ?? '').toString();
              final meta = (c['meta'] ?? '').toString();
              return <String, dynamic>{
                'type': (c['type'] ?? 'citation').toString(),
                'section': title.isNotEmpty ? title : meta,
                'title': title,
                'meta': meta,
                if (c['url'] != null) 'url': c['url'].toString(),
                if (c['id'] != null) 'id': c['id'].toString(),
              };
            }).toList();
            final apiEngine = (data['engine'] ?? 'dataset').toString();
            return RagAnswer(
              answer: cleaned,
              sources: sources,
              offline: false,
              engine: apiEngine == 'dataset' ? 'web_dataset' : apiEngine,
            );
          }
        }
      }
    } catch (e) {
      debugPrint('RagService $_webChatUrl failed -> fallback BackofficeAi: $e');
    }

    // 2. Fallback 1: AI via BackofficeAi gateway
    try {
      final kb = await OfflineRagEngine.ask(question);
      final systemPrompt =
          'Kamu adalah asisten medis edukatif AlergiQ untuk alergi kulit, makanan (14 alergen wajib BPOM), dan bahan skincare INCI. '
          'Jawab singkat, jelas, terstruktur dalam Bahasa Indonesia, dan utamakan keamanan pasien (arahkan ke IGD bila ada red flags). '
          'ATURAN FORMAT MUTLAK: DILARANG menggunakan simbol Markdown apa pun seperti **, *, #, ---, atau backtick. Gunakan teks polos yang rapi dengan poin bulat (•) bila perlu.\n\n'
          'Referensi Dataset AlergiQ:\n${kb.answer}';

      final previous = recent.map((m) {
        final role = m['role'] == 'user' ? 'Pengguna' : 'AlergiQ';
        return '$role: ${m['content']}';
      }).join('\n');
      final reply = await BackofficeAi.complete(
        system: systemPrompt,
        prompt: previous.isEmpty ? userPrompt :
            'Riwayat percakapan terakhir:\n$previous\n\nPertanyaan terbaru: $userPrompt',
        timeout: const Duration(seconds: 50),
      );
      if (reply != null) {
        final cleaned = _cleanSymbols(BackofficeAi.stripReasoning(reply));
        if (cleaned.isNotEmpty) {
          return RagAnswer(
            answer: cleaned,
            sources: kb.sources,
            offline: false,
            engine: 'ai',
          );
        }
      }
    } catch (e) {
      debugPrint('RagService BackofficeAi failed: $e');
    }

    // 2. Opsional FastAPI RAG backend jika RAG_BASE_URL diset
    if (isConfigured) {
      try {
        final resp = await http
            .post(Uri.parse('$_baseUrl/ask'),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({
                  'question': question,
                  if (context != null) 'context': context,
                }))
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode == 200) {
          final data = jsonDecode(utf8.decode(resp.bodyBytes));
          return RagAnswer(
            answer: data['answer'] ?? '',
            sources:
                (data['sources'] as List? ?? []).cast<Map<String, dynamic>>(),
            offline: false,
            engine: 'ai',
          );
        }
      } on SocketException catch (e) {
        debugPrint('RagService offline (SocketException) -> OfflineRagEngine: $e');
      } catch (e) {
        debugPrint('RagService error -> OfflineRagEngine: $e');
      }
    }

    // 3. Fallback offline ke dataset lokal AlergiQ
    return OfflineRagEngine.ask(question);
  }
}

class RagAnswer {
  final String answer;
  final List<Map<String, dynamic>> sources;
  final bool offline;
  final String engine;
  RagAnswer({
    required this.answer,
    required this.sources,
    this.offline = false,
    this.engine = 'dataset',
  });
}

class _KbEntry {
  final String section;
  final String title;
  final String searchTitle;
  final String searchBody;
  final String formatted;

  const _KbEntry({
    required this.section,
    required this.title,
    required this.searchTitle,
    required this.searchBody,
    required this.formatted,
  });
}

/// Mesin Q&A offline berbasis knowledge base lokal (`assets/data/allergens.json`).
class OfflineRagEngine {
  static List<_KbEntry>? _index;
  static AllergenData? _indexedData;

  static const _stopWords = {
    'apa', 'itu', 'yang', 'dan', 'atau', 'cara', 'untuk', 'dengan', 'bisa',
    'saya', 'aku', 'kalau', 'jika', 'kenapa', 'mengapa', 'bagaimana', 'gimana',
    'apakah', 'adalah', 'dari', 'pada', 'saat', 'oleh', 'agar', 'supaya',
    'tentang', 'soal', 'tolong', 'jelaskan', 'sebutkan', 'berbahaya', 'aman',
    'tidak', 'gak', 'nggak', 'ya', 'dong', 'nih', 'sih', 'kulit', 'alergi',
  };

  static Future<List<_KbEntry>> _ensureIndex() async {
    final data = await AllergenData.load();
    if (_index != null && identical(_indexedData, data)) return _index!;
    final entries = <_KbEntry>[];

    // 1. Red Flags Darurat
    for (final rf in data.redFlags) {
      final gejala = (rf['gejala_kritis'] ?? '').toString();
      final tindakan = (rf['tindakan_segera'] ?? '').toString();
      if (gejala.isEmpty) continue;
      entries.add(_KbEntry(
        section: 'Tanda Bahaya Darurat',
        title: gejala,
        searchTitle: gejala.toLowerCase(),
        searchBody: '$gejala $tindakan darurat gawat anafilaksis igd'.toLowerCase(),
        formatted: '⚠️ Tanda Bahaya: $gejala\nTindakan segera: $tindakan',
      ));
    }

    // 2. Kondisi Kulit & Alergi (26 kondisi)
    for (final c in data.skinConditions) {
      final nama = (c['nama_id'] ?? '').toString();
      final kat = (c['kategori'] ?? '').toString();
      final desc = (c['deskripsi'] ?? '').toString();
      final mit = (c['mitigasi'] ?? '').toString();
      final doc = (c['kapan_ke_dokter'] ?? '').toString();
      if (nama.isEmpty) continue;
      final buf = StringBuffer('• $nama ($kat)\n$desc');
      if (mit.isNotEmpty) buf.write('\nPenanganan awal: $mit');
      if (doc.isNotEmpty) buf.write('\nKe dokter jika: $doc');
      entries.add(_KbEntry(
        section: nama,
        title: nama,
        searchTitle: '$nama $kat'.toLowerCase(),
        searchBody: '$nama $kat $desc $mit $doc'.toLowerCase(),
        formatted: buf.toString(),
      ));
    }

    // 3. Pemicu Makanan (30 item)
    for (final f in data.foodTriggers) {
      final nama = (f['nama_makanan'] ?? '').toString();
      final kel = (f['kelompok_bpom'] ?? '').toString();
      final syn = (f['sinonim_label_ocr'] ?? '').toString();
      final risk = (f['risiko_anafilaksis'] ?? '').toString();
      final alt = (f['alternatif_aman'] ?? '').toString();
      if (nama.isEmpty) continue;
      final buf = StringBuffer('• Makanan: $nama ($kel)');
      if (risk.isNotEmpty) buf.write('\nRisiko anafilaksis: $risk');
      if (syn.isNotEmpty) buf.write('\nNama lain di label: $syn');
      if (alt.isNotEmpty) buf.write('\nAlternatif aman: $alt');
      entries.add(_KbEntry(
        section: 'Makanan: $nama',
        title: nama,
        searchTitle: '$nama $kel'.toLowerCase(),
        searchBody: '$nama $kel $syn $alt makanan bpom'.toLowerCase(),
        formatted: buf.toString(),
      ));
    }

    // 4. Bahan Skincare INCI (45 item)
    for (final s in data.skincareInci) {
      final nama = (s['nama_bahan_inci'] ?? '').toString();
      final alias = (s['alias_label_ocr'] ?? '').toString();
      final kat = (s['kategori_risiko'] ?? '').toString();
      final skor = s['skor_risiko']?.toString() ?? '-';
      final alt = (s['alternatif_aman'] ?? '').toString();
      if (nama.isEmpty) continue;
      final buf = StringBuffer('• Skincare INCI: $nama ($kat, risiko $skor/5)');
      if (alias.isNotEmpty) buf.write('\nAlias di label: $alias');
      if (alt.isNotEmpty) buf.write('\nAlternatif aman: $alt');
      entries.add(_KbEntry(
        section: 'Skincare: $nama',
        title: nama,
        searchTitle: '$nama $alias'.toLowerCase(),
        searchBody: '$nama $alias $kat $alt skincare kosmetik inci'.toLowerCase(),
        formatted: buf.toString(),
      ));
    }

    // 5. 14 Alergen Wajib BPOM
    for (final b in data.bpom14Allergens) {
      final label = (b['label'] ?? '').toString();
      final syns = ((b['synonyms'] as List?) ?? []).join(', ');
      if (label.isEmpty) continue;
      entries.add(_KbEntry(
        section: 'BPOM: $label',
        title: label,
        searchTitle: label.toLowerCase(),
        searchBody: '$label $syns bpom alergen wajib makanan'.toLowerCase(),
        formatted: '• Alergen Wajib BPOM: $label\nKata kunci di label: $syns',
      ));
    }

    // 6. Kategori Alergi Umum
    for (final t in data.allergenTypes) {
      final name = (t['name'] ?? '').toString();
      final desc = (t['description'] ?? '').toString();
      final tips = ((t['tips'] as List?) ?? []).join('; ');
      if (name.isEmpty) continue;
      final buf = StringBuffer('• $name\n$desc');
      if (tips.isNotEmpty) buf.write('\nTips: $tips');
      entries.add(_KbEntry(
        section: name,
        title: name,
        searchTitle: name.toLowerCase(),
        searchBody: '$name $desc $tips'.toLowerCase(),
        formatted: buf.toString(),
      ));
    }

    _indexedData = data;
    _index = entries;
    return entries;
  }

  static Future<RagAnswer> ask(String question) async {
    final index = await _ensureIndex();
    final qLower = question.toLowerCase().trim();
    final allTokens = RegExp(r'[a-z0-9]{3,}')
        .allMatches(qLower)
        .map((m) => m.group(0)!)
        .toList();
    final filtered =
        allTokens.where((w) => !_stopWords.contains(w)).toSet().toList();
    final tokens = filtered.isNotEmpty ? filtered : allTokens.toSet().toList();

    if (tokens.isEmpty) {
      return _fallbackHelp();
    }

    final scored = <({int score, _KbEntry entry})>[];
    for (final e in index) {
      var score = 0;
      if (qLower.length >= 4 && e.searchTitle.contains(qLower)) {
        score += 12;
      }
      for (final tok in tokens) {
        if (e.searchTitle.contains(tok)) {
          score += 5;
        } else if (e.searchBody.contains(tok)) {
          score += 2;
        }
      }
      if (score > 0) {
        scored.add((score: score, entry: e));
      }
    }

    if (scored.isEmpty) {
      return _fallbackHelp();
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    final top = scored.take(3).toList();
    final body = top.map((e) => e.entry.formatted).join('\n\n');
    final sources = top
        .map((e) => <String, dynamic>{
              'type': 'Dataset',
              'section': e.entry.section,
            })
        .toList();

    return RagAnswer(
      answer: body,
      sources: sources,
      offline: true,
    );
  }

  static RagAnswer _fallbackHelp() {
    return RagAnswer(
      answer:
          'Mode Offline aktif 🐱 Aku belum menemukan kecocokan persis di knowledge base lokal. '
          'Coba tanyakan topik spesifik seperti:\n'
          '• Kondisi kulit: biduran, eksim/atopik, dermatitis kontak, biang keringat, rosacea, psoriasis\n'
          '• Bahan skincare: fragrance, paraben, SLS, alkohol, retinol, essential oil\n'
          '• Makanan BPOM: susu, kacang, gluten, seafood, telur, kedelai\n'
          '• Tanda bahaya: sesak napas, anafilaksis, bengkak wajah',
      sources: const [
        {'type': 'Dataset', 'section': 'Panduan Topik'},
      ],
      offline: true,
    );
  }
}
