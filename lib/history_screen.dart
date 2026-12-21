import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'chat_controller.dart';
import 'chat_history.dart';
import 'dot_ui.dart';
import 'local_db.dart';
import 'native_ui.dart';
import 'theme.dart';

/// Riwayat skrining, scan label, dan percakapan di perangkat ini.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.chats,
    required this.onOpenChat,
    this.startOnChat = false,
  });

  final ChatController chats;
  final ValueChanged<int?> onOpenChat;
  final bool startOnChat;

  @override
  State<HistoryScreen> createState() => HistoryScreenState();
}

class _ParsedResult {
  final Map<String, dynamic> raw;
  final Map<String, dynamic> full;
  final List<Map<String, dynamic>> results;
  final int topProb;
  final DateTime? date;
  const _ParsedResult({
    required this.raw,
    required this.full,
    required this.results,
    required this.topProb,
    required this.date,
  });
}

class _ParsedScan {
  final Map<String, dynamic> raw;
  final List<String> allergens;
  final DateTime? date;
  const _ParsedScan({
    required this.raw,
    required this.allergens,
    required this.date,
  });
}

class HistoryScreenState extends State<HistoryScreen> {
  static Uint8List? _cachedLogoBytes;
  final TextEditingController _searchCtrl = TextEditingController();
  int _segment = 0;
  String _query = '';
  List<_ParsedResult> _results = [];
  List<_ParsedScan> _scans = [];
  bool _loading = true;
  bool _exportingPdf = false;

  @override
  void initState() {
    super.initState();
    LocalDb.summaryChanged.addListener(refresh);
    if (widget.startOnChat) _segment = 2;
    refresh();
  }

  @override
  void dispose() {
    LocalDb.summaryChanged.removeListener(refresh);
    _searchCtrl.dispose();
    super.dispose();
  }

  void showChats() => _switchSegment(2);

  void _switchSegment(int value) {
    FocusScope.of(context).unfocus();
    _searchCtrl.clear();
    setState(() {
      _query = '';
      _segment = value;
    });
  }

  List<_ParsedResult> get _filteredResults {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _results;
    return _results.where((item) {
      final topType = (item.raw['top_type'] as String? ?? '').toLowerCase();
      if (topType.contains(q)) return true;
      final advice = (item.full['advice']?.toString() ?? '').toLowerCase();
      if (advice.contains(q)) return true;
      if (item.full['ai_summary']?.toString().toLowerCase().contains(q) ?? false) return true;
      for (final res in item.results) {
        final t = (res['type']?.toString() ?? '').toLowerCase();
        final r = (res['reason']?.toString() ?? '').toLowerCase();
        if (t.contains(q) || r.contains(q)) return true;
      }
      if (item.date != null) {
        final d = '${item.date!.day}/${item.date!.month}/${item.date!.year}';
        if (d.contains(q)) return true;
      }
      return false;
    }).toList();
  }

  List<_ParsedScan> get _filteredScans {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _scans;
    return _scans.where((item) {
      final product =
          (item.raw['product_guess'] as String? ?? '').toLowerCase();
      if (product.contains(q)) return true;
      final rawText = (item.raw['raw_text'] as String? ?? '').toLowerCase();
      if (rawText.contains(q)) return true;
      for (final a in item.allergens) {
        if (a.toLowerCase().contains(q)) return true;
      }
      if (item.date != null) {
        final d = '${item.date!.day}/${item.date!.month}/${item.date!.year}';
        if (d.contains(q)) return true;
      }
      return false;
    }).toList();
  }

  Future<void> refresh() async {
    if (mounted) setState(() => _loading = true);
    final r = await LocalDb.listResults();
    final s = await LocalDb.listScans();
    final parsedResults = r.map((row) {
      Map<String, dynamic> full = {};
      try {
        full = jsonDecode(row['full_json'] as String) as Map<String, dynamic>;
      } catch (_) {}
      final list = (full['results'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      return _ParsedResult(
        raw: row,
        full: full,
        results: list,
        topProb: row['top_prob'] as int? ?? 0,
        date: DateTime.tryParse(row['created_at'] as String? ?? ''),
      );
    }).toList();

    final parsedScans = s.map((row) {
      List<String> allergens = [];
      try {
        allergens = (jsonDecode(row['detected_allergens'] as String) as List)
            .cast<String>();
      } catch (_) {}
      return _ParsedScan(
        raw: row,
        allergens: allergens,
        date: DateTime.tryParse(row['created_at'] as String? ?? ''),
      );
    }).toList();

    if (!mounted) return;
    setState(() {
      _results = parsedResults;
      _scans = parsedScans;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final filteredResults = _filteredResults;
    final filteredScans = _filteredScans;

    return Scaffold(
      appBar: AppBar(
        title: const AnimatedItalicHeader(title: 'Riwayat'),
        centerTitle: false,
        actions: [
          if (_segment == 2)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Chat baru',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                onPressed: () => widget.onOpenChat(null),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.brand,
                  backgroundColor: AppTheme.brand.withValues(alpha: .12),
                  shape: const StadiumBorder(),
                ),
              ),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(AppTheme.minTouch + 14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: DotModePicker(
              first: 'Skrining',
              second: 'Scan Label',
              third: 'Chat',
              selected: _segment,
              onSelect: (value) {
                if (value == _segment) return;
                AppHaptics.selection();
                _switchSegment(value);
              },
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Container(
              height: 40,
              decoration: BoxDecoration(
                color: AppTheme.surface2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppTheme.borderSubtle,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Icon(
                    Icons.search_rounded,
                    size: 16,
                    color: AppTheme.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _query = v),
                      textInputAction: TextInputAction.search,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 13.5,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                        hintText: switch (_segment) {
                          0 => 'Cari hasil identifikasi',
                          1 => 'Cari produk atau alergen',
                          _ => 'Cari judul atau isi chat',
                        },
                        hintStyle: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                  if (_query.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: SizedBox(
                        width: 28,
                        height: 28,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 28,
                            height: 28,
                          ),
                          style: IconButton.styleFrom(
                            shape: const CircleBorder(),
                            backgroundColor: AppTheme.isDark
                                ? Colors.white.withValues(alpha: 0.10)
                                : Colors.black.withValues(alpha: 0.06),
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: AppTheme.muted,
                          ),
                          tooltip: 'Hapus pencarian',
                          onPressed: () {
                            AppHaptics.selection();
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 12),
                ],
              ),
            ),
          ),
          if (_segment == 2)
            Expanded(
              child: ChatHistoryList(
                chats: widget.chats,
                query: _query,
                onOpen: widget.onOpenChat,
              ),
            )
          else
            Expanded(
              child: _loading
                  ? ListView.separated(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: const EdgeInsets.fromLTRB(
                          16, 12, 16, AppTheme.navBarClearance),
                      itemCount: 3,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, __) => const SkeletonCard(height: 86),
                    )
                  : IndexedStack(
                      index: _segment,
                      children: [
                        filteredResults.isEmpty
                            ? _Empty(_query.trim().isNotEmpty
                                ? 'Tidak ada hasil untuk "${_query.trim()}".'
                                : 'Belum ada hasil tersimpan.\n'
                                    'Identifikasi alergi dulu, lalu tekan Simpan Hasil.')
                            : RefreshIndicator(
                                onRefresh: refresh,
                                child: ListView.builder(
                                  physics: const BouncingScrollPhysics(
                                    parent: AlwaysScrollableScrollPhysics(),
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                      16, 12, 16, AppTheme.navBarClearance),
                                  itemCount: filteredResults.length,
                                  itemBuilder: (context, i) =>
                                      _resultCard(filteredResults[i]),
                                ),
                              ),
                        filteredScans.isEmpty
                            ? _Empty(_query.trim().isNotEmpty
                                ? 'Tidak ada scan untuk "${_query.trim()}".'
                                : 'Belum ada scan label.\n'
                                    'Coba fitur Scan Label di menu utama.')
                            : RefreshIndicator(
                                onRefresh: refresh,
                                child: ListView.builder(
                                  physics: const BouncingScrollPhysics(
                                    parent: AlwaysScrollableScrollPhysics(),
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                      16, 12, 16, AppTheme.navBarClearance),
                                  itemCount: filteredScans.length,
                                  itemBuilder: (context, i) =>
                                      _scanCard(filteredScans[i]),
                                ),
                              ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }

  Future<bool> _confirmDeleteDialog() async {
    AppHaptics.selection();
    final ok = await NativeConfirmDialog.show(
      context,
      title: 'Hapus Riwayat?',
      message: 'Kamu yakin ingin menghapus riwayat ini?',
      confirmLabel: 'Hapus',
      cancelLabel: 'Batal',
      isDestructive: true,
    );
    return ok == true;
  }

  Widget _resultCard(_ParsedResult item) {
    final r = item.raw;
    final full = item.full;
    final results = item.results;
    final topProb = item.topProb;
    final date = item.date;
    return Dismissible(
      key: ValueKey('res_${r['id']}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _confirmDeleteDialog(),
      onDismissed: (_) async {
        await LocalDb.deleteResult(r['id'] as int);
        if (mounted) {
          showFloatingToast(context, 'Riwayat berhasil dihapus');
        }
        refresh();
      },
      background: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: AppTheme.danger.withOpacity(0.14),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.danger.withOpacity(0.35)),
        ),
        child: Icon(Icons.delete_outline, color: AppTheme.danger),
      ),
      child: TapScale(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ValueListenableBuilder(
                valueListenable: LocalDb.summaryChanged,
                builder: (_, change, __) {
                  if (change != null && change.id == r['id']) {
                    full['ai_summary'] = change.text;
                  }
                  return SavedResultScreen(
                    full: full,
                    onExportPdf: () => _exportPdf(item),
                  );
                },
              ),
            ),
          );
        },
        child: Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            title: Text(r['top_type'] as String? ?? '-',
                style: TextStyle(
                    color: AppTheme.text, fontWeight: FontWeight.w600)),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (full['ai_summary'] != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text('✦ Ringkasan AI', style: TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.accent)),
                    ),
                  if (results.isNotEmpty) ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: topProb / 100,
                      minHeight: 5,
                      backgroundColor: AppTheme.bg,
                      valueColor: AlwaysStoppedAnimation(AppTheme.accent),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (date != null) '${date.day}/${date.month}/${date.year}',
                      if (results.isNotEmpty) 'Skor $topProb% · ${results.length} kemungkinan',
                    ].join(' · '),
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontSize: 12,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 40,
                  height: 40,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 40,
                    ),
                    style: IconButton.styleFrom(
                      shape: const CircleBorder(),
                    ),
                    icon: _exportingPdf
                        ? IosActivitySpinner(size: 18, color: AppTheme.accent)
                        : Icon(Icons.picture_as_pdf_outlined,
                            color: AppTheme.accent, size: 20),
                    onPressed: _exportingPdf
                        ? null
                        : () {
                            AppHaptics.selection();
                            _exportPdf(item);
                          },
                    tooltip: 'Export PDF',
                  ),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 40,
                  height: 40,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 40,
                    ),
                    style: IconButton.styleFrom(
                      shape: const CircleBorder(),
                    ),
                    icon: Icon(Icons.delete_outline,
                        color: AppTheme.muted, size: 20),
                    tooltip: 'Hapus',
                    onPressed: () async {
                      if (await _confirmDeleteDialog()) {
                        await LocalDb.deleteResult(r['id'] as int);
                        if (mounted) {
                          showFloatingToast(
                              context, 'Riwayat berhasil dihapus');
                        }
                        refresh();
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _scanCard(_ParsedScan item) {
    final s = item.raw;
    final allergens = item.allergens;
    final date = item.date;
    final rawText = (s['raw_text'] as String?) ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        title: Text(s['product_guess'] as String? ?? 'Hasil scan label',
            style:
                TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '${allergens.isEmpty ? "Tidak ada alergen BPOM terdeteksi" : allergens.join(", ")}\n'
            '${date != null ? "${date.day}/${date.month}/${date.year}" : ""}',
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        trailing: Icon(Icons.chevron_right, color: AppTheme.muted),
        isThreeLine: true,
        onTap: () {
          AppHaptics.selection();
          showModalBottomSheet(
            context: context,
            backgroundColor: AppTheme.surface,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            builder: (ctx) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s['product_guess'] as String? ?? 'Hasil scan label',
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      allergens.isEmpty
                          ? 'Tidak ada alergen terdeteksi.'
                          : 'Terdeteksi: ${allergens.join(", ")}',
                      style: TextStyle(
                        color: allergens.isEmpty
                            ? AppTheme.success
                            : AppTheme.danger,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Teks OCR Tersimpan',
                      style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.bg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: SelectableText(
                            rawText.isEmpty ? '(Kosong)' : rawText,
                            style:
                                TextStyle(color: AppTheme.muted, fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _cleanPdfText(String input) {
    return input
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('•', '-')
        .replaceAll('⚠️', '[PERINGATAN]')
        .replaceAll('⚠', '[PERINGATAN]')
        .replaceAll(RegExp(r'[^\x0A\x0D\x20-\x7E\xA0-\xFF]'), '')
        .replaceAll(RegExp(r' {2,}'), ' ')
        .trim();
  }

  Future<void> _exportPdf(_ParsedResult item) async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      final r = item.raw;
      final full = item.full;
      final pdf = pw.Document();
      final results = item.results;
      final dateStr = r['created_at'].toString().split('T').first;
      final advice = _cleanPdfText((full['advice'] ?? '-').toString());

      pw.MemoryImage? logoImg;
      try {
        _cachedLogoBytes ??= (await rootBundle.load('assets/data/app_icon.png'))
            .buffer
            .asUint8List();
        logoImg = pw.MemoryImage(_cachedLogoBytes!);
      } catch (_) {}

      const accentHex = PdfColor.fromInt(0xFF7C3AED);
      const accentBg = PdfColor.fromInt(0xFFF5F3FF);
      const accentBorder = PdfColor.fromInt(0xFFC4B5FD);
      const cardBorder = PdfColor.fromInt(0xFFE5E7EB);
      const warnBg = PdfColor.fromInt(0xFFFFFBEB);
      const warnBorder = PdfColor.fromInt(0xFFF59E0B);

      pdf.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        footer: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Divider(color: cardBorder, thickness: 0.8),
            pw.SizedBox(height: 6),
            pw.Text(
              'DISCLAIMER: Hasil ini merupakan skrining awal berbasis sistem pakar dan BUKAN diagnosis medis. '
              'Segera konsultasikan dengan dokter atau tenaga medis profesional.',
              style: const pw.TextStyle(
                fontSize: 8.5,
                color: PdfColors.grey600,
              ),
            ),
          ],
        ),
        build: (ctx) => [
          // Header with App Icon
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (logoImg != null) ...[
                pw.ClipRRect(
                  horizontalRadius: 10,
                  verticalRadius: 10,
                  child: pw.Image(logoImg, width: 44, height: 44),
                ),
                pw.SizedBox(width: 12),
              ],
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'AlergiQ - Hasil Identifikasi',
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.grey900,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Laporan Skrining Sistem Pakar Alergi',
                      style: const pw.TextStyle(
                        fontSize: 10,
                        color: PdfColors.grey600,
                      ),
                    ),
                  ],
                ),
              ),
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: pw.BoxDecoration(
                  color: accentBg,
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: accentBorder, width: 0.8),
                ),
                child: pw.Text(
                  'Tanggal: $dateStr',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: accentHex,
                  ),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Divider(color: cardBorder, thickness: 1),
          pw.SizedBox(height: 14),

          pw.Text(
            'RINGKASAN KEMUNGKINAN',
            style: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.grey600,
              letterSpacing: 1.0,
            ),
          ),
          pw.SizedBox(height: 10),

          // Diagnosis Cards
          ...List.generate(results.length, (i) {
            final res = results[i];
            final isTop = i == 0;
            final prob =
                (res['probability'] as num? ?? 0).toInt().clamp(0, 100);
            final title = _cleanPdfText((res['type'] ?? '').toString());
            final reason = res['reason'] != null
                ? _cleanPdfText(res['reason'].toString())
                : '';

            return pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 10),
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: isTop ? accentBg : PdfColors.white,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(
                  color: isTop ? accentBorder : cardBorder,
                  width: isTop ? 1.2 : 0.8,
                ),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          '#${i + 1}  $title',
                          style: pw.TextStyle(
                            fontSize: isTop ? 13 : 11.5,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.grey900,
                          ),
                        ),
                      ),
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: pw.BoxDecoration(
                          color: isTop ? accentHex : PdfColors.grey200,
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text(
                          '$prob%',
                          style: pw.TextStyle(
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                            color: isTop ? PdfColors.white : PdfColors.grey800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 6),
                  pw.Container(
                    height: 5,
                    decoration: pw.BoxDecoration(
                      color: PdfColors.grey200,
                      borderRadius: pw.BorderRadius.circular(2),
                    ),
                    child: pw.Row(
                      children: [
                        if (prob > 0)
                          pw.Expanded(
                            flex: prob,
                            child: pw.Container(
                              decoration: pw.BoxDecoration(
                                color: isTop ? accentHex : PdfColors.grey500,
                                borderRadius: pw.BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        if (prob < 100)
                          pw.Expanded(
                            flex: 100 - prob,
                            child: pw.SizedBox(),
                          ),
                      ],
                    ),
                  ),
                  if (reason.isNotEmpty) ...[
                    pw.SizedBox(height: 6),
                    pw.Text(
                      reason,
                      style: const pw.TextStyle(
                        fontSize: 9.5,
                        color: PdfColors.grey700,
                        lineSpacing: 2,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),

          pw.SizedBox(height: 6),

          // Advice Box
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              color: warnBg,
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border.all(color: warnBorder, width: 0.9),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Saran & Tindak Lanjut',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.orange900,
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Text(
                  advice,
                  style: const pw.TextStyle(
                    fontSize: 9.5,
                    color: PdfColors.grey800,
                    lineSpacing: 2.5,
                  ),
                ),
              ],
            ),
          ),
          if (full['ai_summary']?.toString().trim().isNotEmpty ?? false) ...[
            pw.SizedBox(height: 16),
            pw.Text('Ringkasan AI', style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold, fontSize: 12, color: accentHex)),
            pw.SizedBox(height: 6),
            pw.Text(_cleanPdfText(full['ai_summary'].toString()),
                style: const pw.TextStyle(fontSize: 10, lineSpacing: 2)),
          ],
        ],
      ));
      await Printing.sharePdf(
          bytes: await pdf.save(), filename: 'alergiq-hasil.pdf');
      if (mounted) {
        showFloatingToast(context, 'PDF berhasil dibuat');
      }
    } catch (e) {
      if (mounted) {
        showFloatingToast(context, 'Gagal export PDF: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }
}

/// Render ulang hasil tersimpan (bacaan-only).
class SavedResultScreen extends StatelessWidget {
  final Map<String, dynamic> full;
  final VoidCallback? onExportPdf;
  const SavedResultScreen({super.key, required this.full, this.onExportPdf});

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final results = (full['results'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final top = results.isNotEmpty ? results.first : null;
    final others =
        results.length > 1 ? results.sublist(1) : <Map<String, dynamic>>[];

    return Scaffold(
      appBar: AppBar(
        title: const AnimatedItalicHeader(title: 'Detail Hasil'),
        actions: [
          if (onExportPdf != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 40,
                height: 40,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  style: IconButton.styleFrom(
                    shape: const CircleBorder(),
                  ),
                  icon: Icon(Icons.picture_as_pdf_outlined,
                      color: AppTheme.accent, size: 20),
                  tooltip: 'Export PDF',
                  onPressed: () {
                    AppHaptics.selection();
                    onExportPdf!();
                  },
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.all(20),
        children: [
          if (top != null) ...[
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.accent.withOpacity(.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.accent.withOpacity(.16),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      'Kemungkinan Tertinggi',
                      style: TextStyle(
                        color: AppTheme.accent,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          top['type']?.toString() ?? '-',
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${top['probability'] ?? 0}%',
                        style: TextStyle(
                          color: AppTheme.accent,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: ((top['probability'] as num?) ?? 0).clamp(0, 100) /
                          100,
                      minHeight: 6,
                      backgroundColor: AppTheme.surface2,
                      color: AppTheme.accent,
                    ),
                  ),
                  if (top['reason'] != null &&
                      top['reason'].toString().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      top['reason'].toString(),
                      style: TextStyle(
                          color: AppTheme.muted, fontSize: 12.5, height: 1.45),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          ...others.map((r) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(r['type']?.toString() ?? '-',
                                style: TextStyle(
                                    color: AppTheme.text,
                                    fontWeight: FontWeight.w600)),
                          ),
                          Text(
                            '${r['probability'] ?? 0}%',
                            style: TextStyle(
                              color: AppTheme.accent,
                              fontWeight: FontWeight.bold,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (r['reason'] != null &&
                          r['reason'].toString().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(r['reason'].toString(),
                              style: TextStyle(
                                  color: AppTheme.muted, fontSize: 12)),
                        ),
                    ],
                  ),
                ),
              )),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border.all(color: AppTheme.accent.withOpacity(.35)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text('Saran: ${full['advice'] ?? '-'}',
                style: TextStyle(
                    color: AppTheme.muted, fontSize: 12.5, height: 1.5)),
          ),
          if (full['ai_summary']?.toString().trim().isNotEmpty ?? false) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.accent.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('✦ Ringkasan AI', style: TextStyle(color: AppTheme.accent,
                    fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 8),
                SelectableText(full['ai_summary'].toString(),
                    style: TextStyle(color: AppTheme.text, fontSize: 14, height: 1.5)),
              ]),
            ),
          ],
          if (onExportPdf != null) ...[
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: onExportPdf,
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('Export PDF'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty(this.text);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(text,
          textAlign: TextAlign.center, style: TextStyle(color: AppTheme.muted)),
    );
  }
}
