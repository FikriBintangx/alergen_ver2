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

  @override
  void initState() {
    super.initState();
    AllergenData.load().then((d) {
      final t = d.allergenTypes
          .where((x) => x['id'] == widget.typeId)
          .toList();
      setState(() => _type = t.isNotEmpty ? t.first : null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = _type;
    if (t == null) {
      return const Scaffold(
          body: Center(child: CircularProgressIndicator()));
    }
    final mitigation = (t['mitigation'] as List? ?? []).cast<String>();
    final triggers = (t['common_triggers'] as List? ?? []).cast<String>();
    return Scaffold(
      appBar: AppBar(title: Text(t['name'] as String? ?? '')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(t['description'] ?? '',
              style: const TextStyle(color: AppTheme.text, fontSize: 15)),
          const SizedBox(height: 16),

          _section('Gejala', t['symptoms_detail']),
          const SizedBox(height: 16),

          const Text('Pemicu umum',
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
                          style: const TextStyle(
                              color: AppTheme.text, fontSize: 12)),
                      backgroundColor: AppTheme.surface2,
                      side: BorderSide.none,
                    ))
                .toList(),
          ),
          const SizedBox(height: 16),

          const Text('Cara menghindari / mitigasi',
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
                    const Icon(Icons.check_circle_outline,
                        color: AppTheme.accent, size: 17),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(m,
                            style: const TextStyle(
                                color: AppTheme.text, fontSize: 13))),
                  ],
                ),
              )),
          const SizedBox(height: 16),

          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.redAccent.withOpacity(.08),
              border: Border.all(color: Colors.redAccent.withOpacity(.4)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.local_hospital_outlined,
                    color: Colors.redAccent, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Kapan harus ke dokter',
                          style: TextStyle(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.w600,
                              fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(t['see_doctor_when'] ?? '',
                          style: const TextStyle(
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

  Widget _section(String title, String? body) {
    if (body == null || body.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(
                color: AppTheme.accent,
                fontWeight: FontWeight.w600,
                fontSize: 14)),
        const SizedBox(height: 6),
        Text(body,
            style: const TextStyle(color: AppTheme.text, fontSize: 13)),
      ],
    );
  }
}
