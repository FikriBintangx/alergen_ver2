import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import 'package:http/http.dart' as http;

import 'allergen_matcher.dart';
import 'dahl_service.dart';
import 'local_db.dart';
import 'theme.dart';

/// Scan label produk: OCR on-device (ML Kit) → match 14 alergen BPOM
/// → (opsional) rangkuman LLM via Dahl.
class ScanLabelScreen extends StatefulWidget {
  const ScanLabelScreen({super.key});

  @override
  State<ScanLabelScreen> createState() => _ScanLabelScreenState();
}

class _ScanLabelScreenState extends State<ScanLabelScreen> {
  final _matcher = AllergenMatcher();
  final _picker = ImagePicker();
  final _textRecognizer = TextRecognizer(
      script: TextRecognitionScript.latin);

  List<AllergenHit> _hits = [];
  String _rawText = '';
  String? _llmSummary;
  bool _busy = false;
  bool _kbReady = false;

  @override
  void initState() {
    super.initState();
    _matcher.load().then((_) => setState(() => _kbReady = true));
  }

  @override
  void dispose() {
    _textRecognizer.close();
    super.dispose();
  }

  Future<void> _scan(ImageSource src) async {
    final picked = await _picker.pickImage(
        source: src, imageQuality: 85, maxWidth: 1600);
    if (picked == null) return;
    setState(() {
      _busy = true;
      _hits = [];
      _rawText = '';
      _llmSummary = null;
    });
    try {
      final input = InputImage.fromFilePath(picked.path);
      final result = await _textRecognizer.processImage(input);
      final text = result.text;
      final hits = _matcher.match(text);
      String? summary;
      // rangkuman LLM hanya kalau ada alergen terdeteksi
      if (hits.isNotEmpty) {
        try {
          final dahl = DahlService();
          final resp = await _askSummary(hits, text);
          summary = resp;
        } catch (_) {
          summary = null; // LLM gagal → tetap tampil hasil matcher
        }
      }
      await LocalDb.saveScan(
        productGuess: _guessProductName(text),
        detectedAllergens: hits.map((h) => h.label).toList(),
        rawText: text,
      );
      setState(() {
        _rawText = text;
        _hits = hits;
        _llmSummary = summary;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Scan gagal: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _guessProductName(String text) {
    final lines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.length > 3 && l.length < 60)
        .toList();
    return lines.take(1).isNotEmpty ? lines.first : null ?? 'Produk';
  }

  Future<String> _askSummary(List<AllergenHit> hits, String label) async {
    final dahl = DahlService();
    final hitText = hits.map((h) => h.label).join(', ');
    final prompt =
        'Hasil OCR label produk makanan mendeteksi alergen BPOM berikut: '
        '$hitText. Teks label: """${label.length > 1200 ? label.substring(0, 1200) : label}""". '
        'Rangkum dalam 2-3 kalimat Bahasa Indonesia santai: alergen apa yang '
        'dikandung produk ini dan untuk siapa saja produk ini berisiko. '
        'Tanpa markdown, tanpa JSON, jawab polos saja.';
    final resp = await http.post(
      Uri.parse(
          'https://inference.dahl.global/v1/chat/completions'),
      headers: {
        'Authorization': 'Bearer ${DahlService.dahlKey()}',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': DahlService.dahlModel(),
        'messages': [
          {'role': 'user', 'content': prompt}
        ],
        'max_tokens': 3000,
        'temperature': 0.3,
      }),
    ).timeout(const Duration(seconds: 90));
    final data = jsonDecode(resp.body);
    var c = data['choices'][0]['message']['content'] ?? '';
    c = c.replaceAll(RegExp(r'<think>.*?</think>', dotAll: true), '');
    if (c.contains('</think>')) c = c.split('</think>').last;
    return c.trim();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan Label Produk')),
      body: !_kbReady
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Foto label komposisi produk makanan.\n'
                  'AlergiQ baca teksnya & cek 14 alergen wajib BPOM — '
                  'kerja offline, gak butuh internet.',
                  style: TextStyle(color: AppTheme.muted, fontSize: 13),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed:
                          _busy ? null : () => _scan(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: const Text('Kamera'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          _busy ? null : () => _scan(ImageSource.gallery),
                      icon: const Icon(Icons.photo_outlined, size: 18),
                      label: const Text('Galeri'),
                    ),
                  ),
                ]),
                if (_busy) ...[
                  const SizedBox(height: 24),
                  const Center(
                    child: Column(children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 10),
                      Text('Membaca label...',
                          style: TextStyle(color: AppTheme.muted)),
                    ]),
                  ),
                ],
                if (_hits.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withOpacity(.10),
                      border: Border.all(
                          color: Colors.redAccent.withOpacity(.5)),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(children: [
                          Icon(Icons.warning_amber_rounded,
                              color: Colors.redAccent),
                          SizedBox(width: 8),
                          Text('Alergen BPOM terdeteksi',
                              style: TextStyle(
                                  color: Colors.redAccent,
                                  fontWeight: FontWeight.w600)),
                        ]),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _hits
                              .map((h) => Chip(
                                    avatar: const Icon(Icons.close,
                                        size: 14,
                                        color: Colors.redAccent),
                                    label: Flexible(
                                      child: Text(h.label,
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: AppTheme.text)),
                                    ),
                                    backgroundColor: AppTheme.surface2,
                                    side: BorderSide.none,
                                  ))
                              .toList(),
                        ),
                        if (_llmSummary != null) ...[
                          const SizedBox(height: 12),
                          Text(_llmSummary!,
                              style: const TextStyle(
                                  color: AppTheme.text, fontSize: 13)),
                        ],
                      ],
                    ),
                  ),
                ] else if (_rawText.isNotEmpty && !_busy) ...[
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.greenAccent.withOpacity(.08),
                      border: Border.all(
                          color: Colors.greenAccent.withOpacity(.4)),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text(
                      '✅ Tidak ada dari 14 alergen wajib BPOM terdeteksi di label ini.',
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                    ),
                  ),
                ],
                if (_rawText.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Teks mentah hasil OCR',
                          style: TextStyle(
                              color: AppTheme.muted, fontSize: 13)),
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: SelectableText(_rawText,
                              style: const TextStyle(
                                  color: AppTheme.muted, fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
