import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;

class VisionPrediction {
  final String diseaseId;
  final String label;
  final double confidence; // 0.0 - 1.0
  final String visualNotes;

  const VisionPrediction({
    required this.diseaseId,
    required this.label,
    required this.confidence,
    this.visualNotes = '',
  });
}

class PhotoQualityReport {
  final bool ok;
  final int width;
  final int height;
  final double avgLuminance;
  final double sharpnessScore;
  final double erythemaRatio;
  final String? issueCode; // 'too_small' | 'low_res' | 'too_dark' | 'too_bright' | 'blurry' | 'decode_error'
  final String? feedback;

  const PhotoQualityReport({
    required this.ok,
    this.width = 0,
    this.height = 0,
    this.avgLuminance = 128,
    this.sharpnessScore = 0,
    this.erythemaRatio = 0,
    this.issueCode,
    this.feedback,
  });
}

class SkinVisionResult {
  final List<VisionPrediction> predictions;
  final String summary;
  final String engine; // 'gemini_vision' | 'offline_visual' | 'quality_rejected' | 'low_confidence'
  final bool qualityOk;
  final String? qualityFeedback;
  final bool preprocessed;
  final int filteredOutCount;

  const SkinVisionResult({
    required this.predictions,
    required this.summary,
    required this.engine,
    this.qualityOk = true,
    this.qualityFeedback,
    this.preprocessed = false,
    this.filteredOutCount = 0,
  });
}

/// Hybrid Skin Vision Service:
/// 1. On-device Photo Quality Gate (resolusi, pencahayaan, ketajaman blur).
/// 2. Pra-pemrosesan gambar otomatis (normalisasi ukuran, auto-kontras/exposure via dart:ui).
/// 3. Gemini 2.5 Flash Vision (jika API key & koneksi tersedia) + Confidence Filtering (>= 0.35).
/// 4. Jika offline / tanpa API key, kembalikan ringkasan pra-pemrosesan lokal netral tanpa bias statis.
class SkinVisionService {
  static const String _geminiKey = String.fromEnvironment('GEMINI_API_KEY');
  static const int _minDimensionPx = 320;
  static const int _minFileBytes = 8 * 1024;
  static const double minConfidenceThreshold = 0.35;

  static Future<SkinVisionResult> analyze(File image) async {
    final bytes = await image.readAsBytes();
    final quality = await checkPhotoQuality(bytes);
    if (!quality.ok) {
      return SkinVisionResult(
        predictions: const [],
        summary: quality.feedback ??
            'Kualitas foto kurang optimal. Coba foto ulang di tempat terang dengan fokus jelas.',
        engine: 'quality_rejected',
        qualityOk: false,
        qualityFeedback: quality.feedback,
      );
    }

    // Pra-pemrosesan gambar otomatis (normalisasi ukuran & koreksi pencahayaan ringan)
    final prep = await _preprocessImage(bytes, quality);

    if (_geminiKey.isNotEmpty) {
      try {
        final rawResult = await _analyzeWithGemini(prep.bytes);
        return _applyConfidenceFilter(rawResult, preprocessed: prep.applied);
      } catch (_) {
        // Fallback ke analisis offline bila jaringan gagal
      }
    }
    return _analyzeOffline(bytes.length, quality, preprocessed: prep.applied);
  }

  /// Deteksi MIME type dari magic bytes (PNG, WebP, fallback JPEG).
  static String detectMimeType(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  /// On-device photo quality gate menggunakan dart:ui:
  /// cek ukuran file, resolusi min 320px, pencahayaan, blur/ketajaman, & rasio eritema.
  static Future<PhotoQualityReport> checkPhotoQuality(Uint8List bytes) async {
    if (bytes.length < _minFileBytes) {
      return const PhotoQualityReport(
        ok: false,
        issueCode: 'too_small',
        feedback:
            'Ukuran foto terlalu kecil atau rusak. Ambil foto ulang dengan kamera langsung.',
      );
    }

    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final ui.Image decoded = frame.image;
      final width = decoded.width;
      final height = decoded.height;

      if (width < _minDimensionPx || height < _minDimensionPx) {
        decoded.dispose();
        return PhotoQualityReport(
          ok: false,
          width: width,
          height: height,
          issueCode: 'low_res',
          feedback:
              'Resolusi foto terlalu rendah (${width}x${height}px, minimal ${_minDimensionPx}px). Dekatkan kamera 15–20 cm ke area ruam dan pastikan fokus.',
        );
      }

      double avgLum = 128.0;
      double sharpness = 18.0;
      double erythemaRatio = 0.0;

      // Downscale ringan ke maks 128px sisi terpanjang untuk ukur blur & warna super cepat (<6ms)
      final sampleCodec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: width >= height ? 128 : null,
        targetHeight: height > width ? 128 : null,
      );
      final sampleFrame = await sampleCodec.getNextFrame();
      final sampleImg = sampleFrame.image;
      final sw = sampleImg.width;
      final sh = sampleImg.height;
      final byteData =
          await sampleImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      sampleImg.dispose();
      decoded.dispose();

      if (byteData != null && byteData.lengthInBytes >= sw * sh * 4) {
        final data = byteData.buffer.asUint8List();
        double sumLum = 0;
        double sumGrad = 0;
        int count = 0;
        int gradCount = 0;
        int redPixels = 0;

        for (int y = 0; y < sh; y++) {
          for (int x = 0; x < sw; x++) {
            final idx = (y * sw + x) * 4;
            final r = data[idx];
            final g = data[idx + 1];
            final b = data[idx + 2];
            final lum = (0.299 * r) + (0.587 * g) + (0.114 * b);
            sumLum += lum;
            count++;

            // Deteksi kecenderungan kemerahan/eritema pada piksel kulit
            if (r > g + 16 && r > b + 20 && lum > 45 && lum < 230) {
              redPixels++;
            }

            if (x > 0 && y > 0) {
              final leftIdx = (y * sw + (x - 1)) * 4;
              final upIdx = ((y - 1) * sw + x) * 4;
              final lumL = (0.299 * data[leftIdx]) +
                  (0.587 * data[leftIdx + 1]) +
                  (0.114 * data[leftIdx + 2]);
              final lumU = (0.299 * data[upIdx]) +
                  (0.587 * data[upIdx + 1]) +
                  (0.114 * data[upIdx + 2]);
              sumGrad += (lum - lumL).abs() + (lum - lumU).abs();
              gradCount++;
            }
          }
        }
        if (count > 0) {
          avgLum = sumLum / count;
          erythemaRatio = redPixels / count;
        }
        if (gradCount > 0) {
          sharpness = sumGrad / gradCount;
        }
      }

      if (avgLum < 35) {
        return PhotoQualityReport(
          ok: false,
          width: width,
          height: height,
          avgLuminance: avgLum,
          sharpnessScore: sharpness,
          erythemaRatio: erythemaRatio,
          issueCode: 'too_dark',
          feedback:
              'Foto terlalu gelap. Pindah ke cahaya alami atau lampu terang agar warna dan tekstur ruam terlihat jelas.',
        );
      }
      if (avgLum > 238) {
        return PhotoQualityReport(
          ok: false,
          width: width,
          height: height,
          avgLuminance: avgLum,
          sharpnessScore: sharpness,
          erythemaRatio: erythemaRatio,
          issueCode: 'too_bright',
          feedback:
              'Foto terlalu terang atau silau flash. Matikan flash dan gunakan pencahayaan merata.',
        );
      }
      if (sharpness < 3.2) {
        return PhotoQualityReport(
          ok: false,
          width: width,
          height: height,
          avgLuminance: avgLum,
          sharpnessScore: sharpness,
          erythemaRatio: erythemaRatio,
          issueCode: 'blurry',
          feedback:
              'Foto tampak blur atau kurang fokus. Tahan tangan stabil dan ketuk layar untuk fokus ke area ruam.',
        );
      }

      return PhotoQualityReport(
        ok: true,
        width: width,
        height: height,
        avgLuminance: avgLum,
        sharpnessScore: sharpness,
        erythemaRatio: erythemaRatio,
      );
    } catch (_) {
      return const PhotoQualityReport(
        ok: false,
        issueCode: 'decode_error',
        feedback:
            'Format gambar tidak dapat dibaca. Gunakan foto JPG, PNG, atau WebP yang valid.',
      );
    }
  }

  /// Pra-pemrosesan gambar otomatis on-device via dart:ui:
  /// normalisasi dimensi (maks 768px) & auto-contrast/exposure bila foto terlalu redup.
  static Future<({Uint8List bytes, bool applied})> _preprocessImage(
      Uint8List bytes, PhotoQualityReport quality) async {
    final needsResize = math.max(quality.width, quality.height) > 768;
    final needsBrightnessBoost = quality.avgLuminance < 95;
    if (!needsResize && !needsBrightnessBoost) {
      return (bytes: bytes, applied: false);
    }

    try {
      final targetW = quality.width >= quality.height
          ? math.min(quality.width, 768)
          : null;
      final targetH = quality.height > quality.width
          ? math.min(quality.height, 768)
          : null;
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: targetW,
        targetHeight: targetH,
      );
      final frame = await codec.getNextFrame();
      final src = frame.image;

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final paint = ui.Paint();

      if (needsBrightnessBoost) {
        // Gain exposure & kontras halus untuk foto agak gelap (Fitzpatrick III-V detail)
        const gain = 1.18;
        const offset = 12.0;
        paint.colorFilter = const ui.ColorFilter.matrix([
          gain, 0, 0, 0, offset,
          0, gain, 0, 0, offset,
          0, 0, gain, 0, offset,
          0, 0, 0, 1, 0,
        ]);
      }

      canvas.drawImage(src, ui.Offset.zero, paint);
      final picture = recorder.endRecording();
      final outImg = await picture.toImage(src.width, src.height);
      final pngData = await outImg.toByteData(format: ui.ImageByteFormat.png);
      src.dispose();
      outImg.dispose();
      picture.dispose();

      if (pngData != null && pngData.lengthInBytes > 0) {
        return (bytes: pngData.buffer.asUint8List(), applied: true);
      }
    } catch (_) {}
    return (bytes: bytes, applied: false);
  }

  /// Filtering kepercayaan: buang prediksi < 35% & kelas OOD (D00), urutkan & ambil top-3.
  static SkinVisionResult _applyConfidenceFilter(SkinVisionResult raw,
      {required bool preprocessed}) {
    final kept = raw.predictions
        .where((p) =>
            p.diseaseId.toUpperCase() != 'D00' &&
            p.confidence >= minConfidenceThreshold)
        .toList()
      ..sort((a, b) => b.confidence.compareTo(a.confidence));

    final topKept = kept.take(3).toList();
    final dropped = math.max(0, raw.predictions.length - topKept.length);

    if (topKept.isEmpty && raw.predictions.isNotEmpty) {
      return SkinVisionResult(
        predictions: const [],
        summary:
            'Kepercayaan pola visual rendah (<${(minConfidenceThreshold * 100).round()}%). Hasil difokuskan pada gejala & kuesioner agar tetap akurat.',
        engine: 'low_confidence',
        qualityOk: raw.qualityOk,
        preprocessed: preprocessed,
        filteredOutCount: dropped,
      );
    }

    return SkinVisionResult(
      predictions: topKept,
      summary: raw.summary,
      engine: raw.engine,
      qualityOk: raw.qualityOk,
      preprocessed: preprocessed,
      filteredOutCount: dropped,
    );
  }

  static Future<SkinVisionResult> _analyzeWithGemini(Uint8List bytes) async {
    final b64 = base64Encode(bytes);
    final mimeType = detectMimeType(bytes);
    const prompt = '''
Analisis foto kulit ini untuk skrining awal dermatologi (BUKAN diagnosis medis).
Pertimbangkan warna kulit Indonesia (Fitzpatrick III-V, di mana eritema bisa tampak keunguan/kecokelatan).
Pilih 2-3 kandidat paling mirip dari daftar ID berikut:
D01 (Dermatitis Kontak Alergi), D02 (Dermatitis Kontak Iritan), D03 (Dermatitis Atopik / Eksim),
D04 (Urtikaria / Biduran), D06 (Angioedema / Bengkak Bibir-Mata), D08 (Erupsi Obat Alergik),
D09 (SJS/TEN - Lepuh Luas Darurat), D11 (Alergi Skincare/Kosmetik), D14 (Fotodermatitis/Alergi Matahari),
D16 (Eksim Dishidrotik / Lenting Jari-Telapak), D17 (Dermatitis Seboroik), D18 (Dermatitis Numularis / Koin),
D19 (Prurigo Nodularis), D20 (Rosacea), D21 (Infeksi Jamur / Tinea), D22 (Skabies / Kudis),
D23 (Jerawat / Acne), D24 (Psoriasis), D25 (Biang Keringat / Miliaria), D26 (Herpes Zoster / Dompo).

Jika foto bukan kulit/tidak tampak lesi, kembalikan predictions kosong dan jelaskan di summary.
Jawab HANYA JSON murni tanpa markdown:
{"summary":"1 kalimat ciri visual (warna, bentuk lesi, sisik/bentol/lenting)","predictions":[{"id":"D04","label":"Urtikaria Akut (Biduran)","confidence":0.78,"notes":"bentol kemerahan menonjol tanpa sisik"}]}
''';

    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=$_geminiKey',
    );
    final resp = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt},
                  {
                    'inline_data': {'mime_type': mimeType, 'data': b64}
                  }
                ]
              }
            ],
            'generationConfig': {'temperature': 0.2},
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode != 200) {
      throw Exception('Gemini Vision HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    var text =
        decoded['candidates'][0]['content']['parts'][0]['text'] as String? ??
            '';
    text = text.replaceAll(RegExp(r'```(json)?'), '').trim();
    final parsed = jsonDecode(text) as Map<String, dynamic>;
    final preds = ((parsed['predictions'] as List?) ?? [])
        .map((e) => VisionPrediction(
              diseaseId: e['id'] as String? ?? 'D01',
              label: e['label'] as String? ?? 'Dermatitis Kontak',
              confidence:
                  ((e['confidence'] as num?) ?? 0.5).toDouble().clamp(0.0, 1.0),
              visualNotes: e['notes'] as String? ?? '',
            ))
        .toList();

    return SkinVisionResult(
      predictions: preds,
      summary: parsed['summary'] as String? ??
          'Foto ruam berhasil dianalisis secara visual.',
      engine: 'gemini_vision',
    );
  }

  static Future<SkinVisionResult> _analyzeOffline(
      int byteLength, PhotoQualityReport quality,
      {required bool preprocessed}) async {
    final sizeKb = byteLength / 1024;
    final rednessPct = (quality.erythemaRatio * 100).round();
    final rednessNote = rednessPct >= 12
        ? 'terdeteksi area kemerahan lokal (~$rednessPct%)'
        : 'pola warna kulit netral';
    final prepNote = preprocessed ? ' · pra-pemrosesan kontras aktif' : '';
    return SkinVisionResult(
      predictions: const [],
      summary:
          'Foto lolos uji fokus & cahaya (${quality.width}x${quality.height}px, ${sizeKb.toStringAsFixed(0)} KB, $rednessNote$prepNote). Mode offline aktif — diagnosis tetap bertumpu pada gejala & kuesioner lokal.',
      engine: 'offline_visual',
      preprocessed: preprocessed,
    );
  }
}
