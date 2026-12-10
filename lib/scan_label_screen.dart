import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import 'allergen_matcher.dart';
import 'backoffice_ai.dart';
import 'local_db.dart';
import 'native_ui.dart';
import 'theme.dart';

/// Dual-Mode Scan Label Produk: OCR on-device (ML Kit)
/// Mode 1: Makanan (14 Alergen Wajib BPOM + Pemicu Histamin)
/// Mode 2: Skincare (45 Bahan INCI Alergen/Iritan/Komedogenik)
class ScanLabelScreen extends StatefulWidget {
  const ScanLabelScreen({super.key});

  @override
  State<ScanLabelScreen> createState() => _ScanLabelScreenState();
}

class _ScanLabelScreenState extends State<ScanLabelScreen> {
  final _matcher = AllergenMatcher();
  final _picker = ImagePicker();
  TextRecognizer? _textRecognizer;

  ScanMode _mode = ScanMode.food;
  List<AllergenHit> _hits = [];
  String _rawText = '';
  String? _llmSummary;
  File? _lastImage;
  bool _busy = false;
  bool _aiLoading = false;
  bool _kbReady = false;
  bool _aiSummaryFailed = false;
  int _scanToken = 0;

  bool get _hasSufficientOcrText => _rawText.trim().length >= 15;

  TextRecognizer _getRecognizer() =>
      _textRecognizer ??= TextRecognizer(script: TextRecognitionScript.latin);

  @override
  void initState() {
    super.initState();
    _matcher.load().then((_) {
      if (mounted) setState(() => _kbReady = true);
    });
  }

  @override
  void dispose() {
    _textRecognizer?.close();
    super.dispose();
  }

  void _switchMode(ScanMode mode) {
    if (_mode == mode) return;
    AppHaptics.selection();
    setState(() {
      _mode = mode;
      _aiLoading = false;
      if (_rawText.isNotEmpty) {
        _hits = _matcher.match(_rawText, mode: _mode);
        _llmSummary =
            _hits.isNotEmpty ? _buildOfflineSummary(_hits, _mode) : null;
      } else {
        _llmSummary = null;
      }
    });
  }

  String _buildOfflineSummary(List<AllergenHit> hits, ScanMode mode) {
    final sorted = [...hits]..sort((a, b) => b.riskScore.compareTo(a.riskScore));
    final topNames = sorted.take(3).map((h) => h.label).join(', ');
    final highRisk = sorted.where((h) => h.riskScore >= 4).length;
    if (mode == ScanMode.food) {
      return 'Terdeteksi ${hits.length} bahan pemicu makanan ($topNames)'
          '${highRisk > 0 ? ', termasuk $highRisk berisiko tinggi' : ''}. '
          'Waspadai bila kamu punya riwayat alergi makanan terkait.';
    }
    return 'Terdeteksi ${hits.length} bahan INCI berisiko ($topNames)'
        '${highRisk > 0 ? ', termasuk $highRisk berisiko tinggi' : ''}. '
        'Lakukan patch test terlebih dahulu terutama untuk kulit sensitif atau eksim.';
  }

  Future<void> _scan(ImageSource src) async {
    AppHaptics.light();
    final picked =
        await _picker.pickImage(source: src, imageQuality: 85, maxWidth: 1600);
    if (picked == null) return;
    final token = ++_scanToken;
    setState(() {
      _busy = true;
      _aiLoading = false;
      _hits = [];
      _rawText = '';
      _llmSummary = null;
      _aiSummaryFailed = false;
      _lastImage = File(picked.path);
    });
    try {
      final input = InputImage.fromFilePath(picked.path);
      final result = await _getRecognizer().processImage(input);
      final text = result.text;
      final hits = _matcher.match(text, mode: _mode);
      final offlineSummary =
          hits.isNotEmpty ? _buildOfflineSummary(hits, _mode) : null;
      await LocalDb.saveScan(
        productGuess:
            '[${_mode == ScanMode.food ? "Makanan" : "Skincare"}] ${_guessProductName(text)}',
        detectedAllergens: hits.map((h) => h.label).toList(),
        rawText: text,
      );
      if (mounted && token == _scanToken) {
        setState(() {
          _rawText = text;
          _hits = hits;
          _llmSummary = offlineSummary;
          _busy = false;
        });
      }
      if (hits.isNotEmpty) {
        final activeMode = _mode;
        _fetchAiSummary(hits, text, activeMode, token);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Scan gagal: $e')));
      }
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  void _fetchAiSummary(
      List<AllergenHit> hits, String text, ScanMode activeMode, int token) {
    setState(() {
      _aiLoading = true;
      _aiSummaryFailed = false;
    });
    _askSummary(hits, text, activeMode).then((aiSummary) {
      if (!mounted || token != _scanToken || _mode != activeMode) return;
      setState(() {
        _aiLoading = false;
        if (aiSummary.isNotEmpty) {
          _llmSummary = aiSummary;
          _aiSummaryFailed = false;
        }
      });
    }).catchError((_) {
      if (!mounted || token != _scanToken || _mode != activeMode) return;
      setState(() {
        _aiLoading = false;
        _aiSummaryFailed = true;
      });
    });
  }

  String _guessProductName(String text) {
    final lines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.length > 3 && l.length < 60)
        .toList();
    return lines.isNotEmpty ? lines.first : 'Produk';
  }

  Future<String> _askSummary(
      List<AllergenHit> hits, String label, ScanMode mode) async {
    final hitText = hits.map((h) => '${h.label} (${h.category})').join(', ');
    final contextLabel = mode == ScanMode.food
        ? 'produk makanan (alergen BPOM / pemicu makanan)'
        : 'produk skincare/kosmetik (bahan INCI alergen/iritan)';
    final prompt = 'Hasil OCR label $contextLabel mendeteksi bahan berikut: '
        '$hitText. Teks label: """${label.length > 1200 ? label.substring(0, 1200) : label}""". '
        'Rangkum dalam 2-3 kalimat Bahasa Indonesia santai: bahan apa yang '
        'perlu diwaspadai dan untuk jenis kulit/alergi siapa produk ini berisiko. '
        'Tanpa markdown, tanpa JSON, jawab polos saja.';
    final answer = await BackofficeAi.complete(
      system:
          'Kamu adalah asisten keamanan label produk AlergiQ. Jawab singkat dalam '
          'Bahasa Indonesia, teks polos tanpa markdown, tanpa JSON, tanpa simbol '
          'seperti ** atau #.',
      prompt: prompt,
      timeout: const Duration(seconds: 50),
    );
    if (answer == null) {
      throw Exception('Ringkasan AI tidak tersedia');
    }
    return BackofficeAi.stripReasoning(answer);
  }

  Color _riskColor(int score) {
    if (score >= 4) return AppTheme.danger;
    if (score == 3) return AppTheme.warning;
    return AppTheme.success;
  }

  int get _maxRiskScore => _hits.isEmpty
      ? 0
      : _hits.map((h) => h.riskScore).reduce((a, b) => a > b ? a : b);

  int get _riskLevelIndex {
    if (_hits.isEmpty) return 0; // Aman
    if (_maxRiskScore >= 4) return 2; // Hindari
    return 1; // Waspada
  }

  String _riskLevelLabel(int index) {
    switch (index) {
      case 2:
        return 'Hindari';
      case 1:
        return 'Waspada';
      default:
        return 'Aman';
    }
  }

  Color _riskLevelColor(int index) {
    switch (index) {
      case 2:
        return AppTheme.danger;
      case 1:
        return AppTheme.warning;
      default:
        return AppTheme.success;
    }
  }

  String _ingredientExplanation(AllergenHit hit) {
    final isFood = _mode == ScanMode.food;
    if (isFood) {
      if (hit.riskScore >= 4) {
        return 'Termasuk pemicu alergi makanan berisiko tinggi (${hit.category}). '
            'Hindari konsumsi bila kamu memiliki riwayat alergi terkait dan periksa juga peringatan kontaminasi silang pada kemasan.';
      }
      return 'Terdeteksi sebagai pemicu makanan (${hit.category}). '
          'Perhatikan porsi dan reaksi tubuh terutama bila kamu sensitif terhadap histamin atau bahan tambahan pangan.';
    }
    if (hit.riskScore >= 4) {
      return 'Bahan INCI ini tergolong berisiko tinggi memicu alergi kontak atau iritasi (${hit.category}). '
          'Sebaiknya hindari untuk kulit sensitif, eksim, atau skin barrier yang sedang terganggu.';
    }
    return 'Bahan INCI ini berpotensi menimbulkan iritasi ringan atau komedogenik (${hit.category}). '
        'Lakukan patch test di area belakang telinga atau lipatan siku selama 24–48 jam sebelum pemakaian rutin.';
  }

  void _showIngredientSheet(AllergenHit hit) {
    final riskColor = _riskColor(hit.riskScore);
    final riskText = hit.riskScore >= 4
        ? 'Risiko Tinggi'
        : hit.riskScore == 3
            ? 'Risiko Sedang'
            : 'Risiko Rendah';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.borderSubtle,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hit.label,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        if (hit.category.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            hit.category,
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  TactilePress(
                    onTap: () => Navigator.of(sheetContext).pop(),
                    child: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppTheme.surface2,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.borderSubtle,
                          width: 1,
                        ),
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppTheme.muted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: riskColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: riskColor.withValues(alpha: 0.35),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      '$riskText • ${hit.riskScore}/5',
                      style: TextStyle(
                        color: riskColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppTheme.surface2,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: AppTheme.borderSubtle,
                        width: 1,
                      ),
                    ),
                    child: Text(
                      'Cocok: "${hit.evidence}"',
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.borderSubtle, width: 1),
                ),
                child: Text(
                  _ingredientExplanation(hit),
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                ),
              ),
              if (hit.alternative != null && hit.alternative!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.success.withValues(alpha: 0.32),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.check_circle_outline_rounded,
                          color: AppTheme.success, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Alternatif Lebih Aman',
                              style: TextStyle(
                                color: AppTheme.success,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              hit.alternative!,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildRiskMeterBar() {
    final activeIdx = _riskLevelIndex;
    final activeColor = _riskLevelColor(activeIdx);
    final activeLabel = _riskLevelLabel(activeIdx);
    final segments = [
      (label: 'Aman', color: AppTheme.success),
      (label: 'Waspada', color: AppTheme.warning),
      (label: 'Hindari', color: AppTheme.danger),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderSubtle, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: activeColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Status Risiko: $activeLabel',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                ),
              ),
              const Spacer(),
              Text(
                _hits.isEmpty
                    ? '0 temuan • 0/5'
                    : '${_hits.length} temuan • $_maxRiskScore/5',
                style: TextStyle(
                  color: activeColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < segments.length; i++) ...[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        height: 6,
                        decoration: BoxDecoration(
                          color: i <= activeIdx
                              ? segments[i].color
                              : AppTheme.surface2,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: i <= activeIdx
                                ? segments[i].color
                                : AppTheme.borderSubtle,
                            width: 1,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        segments[i].label,
                        style: TextStyle(
                          color: i == activeIdx
                              ? segments[i].color
                              : AppTheme.muted,
                          fontSize: 11,
                          fontWeight: i == activeIdx
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < segments.length - 1) const SizedBox(width: 6),
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final isFood = _mode == ScanMode.food;
    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          const NativeSliverHeader(title: 'Scan Label Produk'),
          if (!_kbReady)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                  20, 12, 20, AppTheme.navBarClearance),
              sliver: SliverList.list(children: const [
                SkeletonCard(height: 52, radius: 14),
                SizedBox(height: 14),
                SkeletonCard(height: 110, radius: 14),
                SizedBox(height: 14),
                SkeletonCard(height: 160, radius: 16),
              ]),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                  20, 8, 20, AppTheme.navBarClearance),
              sliver: SliverList.list(children: [
                SegmentedButton<ScanMode>(
                  segments: const [
                    ButtonSegment(
                      value: ScanMode.food,
                      label: Text('Makanan (BPOM)'),
                      icon: Icon(Icons.restaurant_outlined, size: 18),
                    ),
                    ButtonSegment(
                      value: ScanMode.skincare,
                      label: Text('Skincare (INCI)'),
                      icon: Icon(Icons.spa_outlined, size: 18),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => _switchMode(s.first),
                ),
                const SizedBox(height: 14),
                Text(
                  isFood
                      ? 'Foto label komposisi makanan. AlergiQ cek 14 alergen wajib BPOM & pemicu histamin secara offline.'
                      : 'Foto daftar komposisi (Ingredients/INCI) skincare. AlergiQ deteksi 45 bahan alergen kontak, iritan, & komedogenik secara offline.',
                  style: TextStyle(color: AppTheme.muted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.wb_sunny_outlined,
                          color: AppTheme.accent, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Tips: Foto di permukaan datar & hindari pantulan cahaya (anti-glare) agar teks terbaca akurat.',
                          style:
                              TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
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
                if (_lastImage != null) ...[
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      _lastImage!,
                      height: 130,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      cacheHeight: 300,
                    ),
                  ),
                ],
                if (_busy || _aiLoading) ...[
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IosActivitySpinner(size: 20, color: AppTheme.accent),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          'Memindai label & menganalisis...',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (!_busy && _rawText.isEmpty && _lastImage == null) ...[
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.borderSubtle),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.document_scanner_outlined,
                            color: AppTheme.accent, size: 36),
                        const SizedBox(height: 10),
                        Text(
                          'Siap memindai label komposisi',
                          style: TextStyle(
                            color: AppTheme.text,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '1. Pilih mode Makanan atau Skincare di atas.\n'
                          '2. Ambil foto daftar komposisi (Ingredients).\n'
                          '3. AlergiQ langsung menandai bahan berisiko secara offline.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 12.5,
                              height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ],
                if (!_busy &&
                    _lastImage != null &&
                    !_hasSufficientOcrText &&
                    _hits.isEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.borderSubtle, width: 1),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          color: AppTheme.muted,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Teks label komposisi tidak terdeteksi — pastikan foto diarahkan ke daftar komposisi (Ingredients) yang jelas.',
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (!_busy && (_hasSufficientOcrText || _hits.isNotEmpty)) ...[
                  const SizedBox(height: 20),
                  _buildRiskMeterBar(),
                ],
                if (_hits.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.danger.withValues(alpha: 0.08),
                      border: Border.all(
                        color: AppTheme.danger.withValues(alpha: 0.38),
                        width: 1,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Icon(Icons.warning_amber_rounded,
                              color: AppTheme.danger),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isFood
                                  ? '${_hits.length} Pemicu Makanan Terdeteksi'
                                  : '${_hits.length} Bahan Skincare Berisiko Terdeteksi',
                              style: TextStyle(
                                color: AppTheme.danger,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 6),
                        Text(
                          'Ketuk bahan di bawah untuk melihat penjelasan risiko.',
                          style:
                              TextStyle(color: AppTheme.muted, fontSize: 11.5),
                        ),
                        const SizedBox(height: 10),
                        ..._hits.map((h) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: TactilePress(
                                onTap: () => _showIngredientSheet(h),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppTheme.surface2,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: _riskColor(h.riskScore)
                                          .withValues(alpha: 0.35),
                                      width: 1,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              h.label,
                                              style: TextStyle(
                                                color: AppTheme.text,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: _riskColor(h.riskScore)
                                                  .withValues(alpha: 0.16),
                                              borderRadius:
                                                  BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              'Risiko ${h.riskScore}/5',
                                              style: TextStyle(
                                                color: _riskColor(h.riskScore),
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures()
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 16,
                                            color: AppTheme.muted,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${h.category} • Cocok: "${h.evidence}"',
                                        style: TextStyle(
                                            color: AppTheme.muted,
                                            fontSize: 11),
                                      ),
                                      if (h.alternative != null &&
                                          h.alternative!.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          'Alternatif aman: ${h.alternative}',
                                          style: TextStyle(
                                              color: AppTheme.success,
                                              fontSize: 11),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            )),
                        if (_llmSummary != null) ...[
                          const SizedBox(height: 8),
                          Text(_llmSummary!,
                              style: TextStyle(
                                  color: AppTheme.text, fontSize: 13)),
                        ],
                        if (_aiSummaryFailed) ...[
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: () {
                              AppHaptics.light();
                              _fetchAiSummary(
                                  _hits, _rawText, _mode, _scanToken);
                            },
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Coba lagi ringkasan AI'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ] else if (_hasSufficientOcrText && !_busy) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withValues(alpha: 0.08),
                      border: Border.all(
                        color: AppTheme.success.withValues(alpha: 0.38),
                        width: 1,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      isFood
                          ? '✅ Tidak ada alergen BPOM atau pemicu makanan berisiko terdeteksi di label ini.'
                          : '✅ Tidak ada bahan INCI alergen/iritan utama yang terdeteksi di label skincare ini.',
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
                      title: Text('Teks mentah hasil OCR',
                          style:
                              TextStyle(color: AppTheme.muted, fontSize: 13)),
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: SelectableText(_rawText,
                              style: TextStyle(
                                  color: AppTheme.muted, fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                ],
              ]),
            ),
        ],
      ),
    );
  }
}
