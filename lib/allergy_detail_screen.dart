import 'package:flutter/material.dart';

import 'data_loader.dart';
import 'theme.dart';

/// Screen edukasi per jenis alergi (dari KB lokal).
class AllergyDetailScreen extends StatefulWidget {
  final String typeId;
  const AllergyDetailScreen({super.key, required this.typeId});

  @override
  State<AllergyDetailScreen> createState() => _AllergyDetailScreenState();
}

class _AllergyDetailScreenState extends State<AllergyDetailScreen> {
  Map<String, dynamic>? _type;
  List<Map<String, dynamic>> _visualPatterns = [];
  bool _loading = true;

  static const Map<String, List<String>> _typeToDiseaseIds = {
    'kontak': ['D02', 'D03', 'D04', 'D11'],
    'makanan': ['D01', 'D05', 'D06'],
    'debu': ['D01', 'D04', 'D12'],
    'obat': ['D07', 'D08', 'D09'],
  };

  @override
  void initState() {
    super.initState();
    Future.wait([
      AllergenData.load(),
      AllergenData.loadVisualPatterns(),
    ]).then((res) {
      final d = res[0] as AllergenData;
      final patterns = res[1] as Map<String, Map<String, dynamic>>;
      final t = d.allergenTypes
          .where((x) => x['id'] == widget.typeId)
          .toList();
      final ids = _typeToDiseaseIds[widget.typeId] ?? [widget.typeId];
      final matchedPatterns = <Map<String, dynamic>>[];
      for (final id in ids) {
        final p = patterns[id];
        if (p != null) {
          matchedPatterns.add({'id': id, ...p});
        }
      }
      if (!mounted) return;
      setState(() {
        _type = t.isNotEmpty ? t.first : null;
        _visualPatterns = matchedPatterns;
        _loading = false;
      });
    }).catchError((_) {
      if (!mounted) return;
      setState(() => _loading = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final t = _type;
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const AnimatedItalicHeader(title: 'Detail Alergi')),
        body: ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: 4,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, i) => SkeletonCard(height: i == 0 ? 72 : 120),
        ),
      );
    }
    if (t == null) {
      return Scaffold(
        appBar: AppBar(title: const AnimatedItalicHeader(title: 'Detail Alergi')),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.info_outline, color: AppTheme.muted, size: 42),
                SizedBox(height: 12),
                Text(
                  'Data edukasi tidak ditemukan untuk kategori ini.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.muted, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final mitigation = (t['mitigation'] as List? ?? []).cast<String>();
    final triggers = (t['common_triggers'] as List? ?? []).cast<String>();
    return Scaffold(
      appBar: AppBar(
          title: AnimatedItalicHeader(title: t['name'] as String? ?? 'Detail')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Hero(
            tag: 'allergy_${widget.typeId}',
            child: Material(
              color: Colors.transparent,
              child: Text(
                t['name'] as String? ?? '',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(t['description'] ?? '',
              style: TextStyle(color: AppTheme.text, fontSize: 15)),
          const SizedBox(height: 16),

          _section('Gejala', t['symptoms_detail']),
          if (_visualPatterns.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Ciri Visual Khas',
                style: TextStyle(
                    color: AppTheme.accent,
                    fontWeight: FontWeight.w600,
                    fontSize: 14)),
            const SizedBox(height: 8),
            ..._visualPatterns.map(_visualPatternCard),
          ],
          const SizedBox(height: 16),

          Text('Pemicu umum',
              style: TextStyle(
                  color: AppTheme.accent,
                  fontWeight: FontWeight.w600,
                  fontSize: 14)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: triggers
                .map((s) => Chip(
                      label: Text(s,
                          style: TextStyle(
                              color: AppTheme.text, fontSize: 12)),
                      backgroundColor: AppTheme.surface2,
                      side: BorderSide.none,
                    ))
                .toList(),
          ),
          const SizedBox(height: 16),

          Text('Cara menghindari / mitigasi',
              style: TextStyle(
                  color: AppTheme.accent,
                  fontWeight: FontWeight.w600,
                  fontSize: 14)),
          const SizedBox(height: 8),
          ...mitigation.map((m) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_circle_outline,
                        color: AppTheme.accent, size: 17),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(m,
                            style: TextStyle(
                                color: AppTheme.text, fontSize: 13))),
                  ],
                ),
              )),
          const SizedBox(height: 16),

          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.danger.withOpacity(.08),
              border: Border.all(color: AppTheme.danger.withOpacity(.4)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.local_hospital_outlined,
                    color: AppTheme.danger, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Kapan harus ke dokter',
                          style: TextStyle(
                              color: AppTheme.danger,
                              fontWeight: FontWeight.w600,
                              fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(t['see_doctor_when'] ?? '',
                          style: TextStyle(
                              color: AppTheme.text, fontSize: 13)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          _section('Info tambahan', t['educational']),
        ],
      ),
    );
  }

  Widget _visualPatternCard(Map<String, dynamic> p) {
    final lesion = (p['primary_lesion'] ?? '').toString();
    final surface = (p['surface_features'] ?? '').toString();
    final colorMed = (p['color_medium_dark_skin'] ?? '').toString();
    final colorLight = (p['color_light_skin'] ?? '').toString();
    final dist = (p['typical_distribution'] ?? '').toString();
    final redFlag = (p['visual_red_flags'] ?? '').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lesion.isNotEmpty)
            Text(
              'Lesi utama: $lesion',
              style: TextStyle(
                  color: AppTheme.text,
                  fontWeight: FontWeight.w600,
                  fontSize: 13),
            ),
          if (surface.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Permukaan: $surface',
                style: TextStyle(color: AppTheme.muted, fontSize: 12)),
          ],
          if (colorMed.isNotEmpty || colorLight.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Warna kulit sawo matang/gelap: ${colorMed.isNotEmpty ? colorMed : colorLight}',
              style: TextStyle(color: AppTheme.muted, fontSize: 12),
            ),
          ],
          if (dist.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Area umum: $dist',
                style: TextStyle(color: AppTheme.muted, fontSize: 12)),
          ],
          if (redFlag.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Tanda bahaya visual: $redFlag',
                style: TextStyle(
                    color: AppTheme.danger,
                    fontSize: 12,
                    fontWeight: FontWeight.w500)),
          ],
        ],
      ),
    );
  }

  Widget _section(String title, String? body) {
    if (body == null || body.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: TextStyle(
                color: AppTheme.accent,
                fontWeight: FontWeight.w600,
                fontSize: 14)),
        const SizedBox(height: 6),
        Text(body,
            style: TextStyle(color: AppTheme.text, fontSize: 13)),
      ],
    );
  }
}
