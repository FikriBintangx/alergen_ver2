import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'local_db.dart';
import 'theme.dart';

/// Screen Riwayat: hasil identifikasi tersimpan + scan label.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab =
      TabController(length: 2, vsync: this);
  List<Map<String, dynamic>> _results = [];
  List<Map<String, dynamic>> _scans = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final r = await LocalDb.listResults();
    final s = await LocalDb.listScans();
    setState(() {
      _results = r;
      _scans = s;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat'),
        bottom: TabBar(
          controller: _tab,
          indicatorColor: AppTheme.accent,
          tabs: const [
            Tab(text: 'Hasil Identifikasi'),
            Tab(text: 'Scan Label'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(controller: _tab, children: [
              _results.isEmpty
                  ? const _Empty('Belum ada hasil tersimpan.\n'
                      'Identifikasi alergi dulu, lalu tekan Simpan Hasil.')
                  : RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _results.length,
                        itemBuilder: (context, i) =>
                            _resultCard(_results[i]),
                      ),
                    ),
              _scans.isEmpty
                  ? const _Empty('Belum ada scan label.\n'
                      'Coba fitur Scan Label di menu utama.')
                  : RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _scans.length,
                        itemBuilder: (context, i) => _scanCard(_scans[i]),
                      ),
                    ),
            ]),
    );
  }

  Widget _resultCard(Map<String, dynamic> r) {
    final full =
        jsonDecode(r['full_json'] as String) as Map<String, dynamic>;
    final results =
        (full['results'] as List? ?? []).cast<Map<String, dynamic>>();
    final topProb = r['top_prob'] as int? ?? 0;
    final date = DateTime.tryParse(r['created_at'] as String? ?? '');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        title: Text(r['top_type'] as String? ?? '-',
            style: const TextStyle(
                color: AppTheme.text, fontWeight: FontWeight.w600)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: topProb / 100,
                  minHeight: 5,
                  backgroundColor: AppTheme.bg,
                  valueColor:
                      const AlwaysStoppedAnimation(AppTheme.accent),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                date != null
                    ? '${date.day}/${date.month}/${date.year} · ${results.length} kemungkinan'
                    : '',
                style: const TextStyle(
                    color: AppTheme.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        trailing: Wrap(spacing: 4, children: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined,
                color: AppTheme.accent),
            onPressed: () => _exportPdf(r),
            tooltip: 'Export PDF',
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: AppTheme.muted),
            onPressed: () async {
              await LocalDb.deleteResult(r['id'] as int);
              _refresh();
            },
          ),
        ]),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => SavedResultScreen(full: full),
            ),
          );
        },
      ),
    );
  }

  Widget _scanCard(Map<String, dynamic> s) {
    final allergens =
        (jsonDecode(s['detected_allergens'] as String) as List)
            .cast<String>();
    final date = DateTime.tryParse(s['created_at'] as String? ?? '');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        title: Text(s['product_guess'] as String? ?? 'Hasil scan label',
            style: const TextStyle(
                color: AppTheme.text, fontWeight: FontWeight.w600)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '${allergens.isEmpty ? "Tidak ada alergen BPOM terdeteksi" : allergens.join(", ")}\n'
            '${date != null ? "${date.day}/${date.month}/${date.year}" : ""}',
            style: const TextStyle(color: AppTheme.muted, fontSize: 12),
          ),
        ),
        isThreeLine: true,
      ),
    );
  }

  Future<void> _exportPdf(Map<String, dynamic> r) async {
    final full =
        jsonDecode(r['full_json'] as String) as Map<String, dynamic>;
    final pdf = pw.Document();
    final results =
        (full['results'] as List? ?? []).cast<Map<String, dynamic>>();
    pdf.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      build: (ctx) => pw.Padding(
        padding: const pw.EdgeInsets.all(32),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('AlergiQ — Hasil Identifikasi',
                style: pw.TextStyle(
                    fontSize: 22, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            pw.Text(
                'Tanggal: ${r['created_at'].toString().split('T').first}',
                style:
                    const pw.TextStyle(fontSize: 11, color: PdfColors.grey600)),
            pw.SizedBox(height: 16),
            ...results.map((res) => pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 8),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                          '${res['type'] ?? ''} — ${res['probability'] ?? 0}%',
                          style: pw.TextStyle(
                              fontSize: 14,
                              fontWeight: pw.FontWeight.bold)),
                      if (res['reason'] != null)
                        pw.Text(res['reason'].toString(),
                            style: const pw.TextStyle(
                                fontSize: 10, color: PdfColors.grey700)),
                    ],
                  ),
                )),
            pw.SizedBox(height: 8),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.orange300)),
              child: pw.Text(
                'Saran: ${full['advice'] ?? '-'}\n\n'
                'DISCLAIMER: Hasil ini BUKAN diagnosis medis. '
                'Konsultasikan dengan dokter.',
                style: const pw.TextStyle(fontSize: 10),
              ),
            ),
          ],
        ),
      ),
    ));
    await Printing.sharePdf(
        bytes: await pdf.save(), filename: 'alergiq-hasil.pdf');
  }
}

/// Render ulang hasil tersimpan (bacaan-only).
class SavedResultScreen extends StatelessWidget {
  final Map<String, dynamic> full;
  const SavedResultScreen({super.key, required this.full});

  @override
  Widget build(BuildContext context) {
    final results =
        (full['results'] as List? ?? []).cast<Map<String, dynamic>>();
    return Scaffold(
      appBar: AppBar(title: const Text('Detail Hasil')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ...results.map((r) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(r['type'] ?? '-',
                              style: const TextStyle(
                                  color: AppTheme.text,
                                  fontWeight: FontWeight.w600)),
                          Text('${r['probability'] ?? 0}%',
                              style: const TextStyle(
                                  color: AppTheme.accent,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                      if (r['reason'] != null &&
                          r['reason'].toString().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(r['reason'],
                              style: const TextStyle(
                                  color: AppTheme.muted, fontSize: 12)),
                        ),
                    ],
                  ),
                ),
              )),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border:
                  Border.all(color: AppTheme.accent.withOpacity(.4)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text('Saran: ${full['advice'] ?? '-'}',
                style:
                    const TextStyle(color: AppTheme.muted, fontSize: 12)),
          ),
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
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppTheme.muted)),
    );
  }
}
