import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'allergen_matcher.dart';
import 'allergy_detail_screen.dart';
import 'cat_mascot.dart';
import 'chat_screen.dart';
import 'history_screen.dart';
import 'local_db.dart';
import 'scan_label_screen.dart';
import 'dahl_service.dart';
import 'data_loader.dart';
import 'theme.dart';

void main() {
  runApp(const AlergiQApp());
}

class AlergiQApp extends StatelessWidget {
  const AlergiQApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AlergiQ',
      theme: AppTheme.dark,
      home: const MainNav(),
      routes: {'/login': (_) => const LoginScreen()},
      debugShowCheckedModeBanner: false,
    );
  }
}


// ══════════════════════════════ MAIN NAV (bottom nav) ══════════════════════════════
class MainNav extends StatefulWidget {
  const MainNav({super.key});

  @override
  State<MainNav> createState() => _MainNavState();
}

class _MainNavState extends State<MainNav> {
  bool? _accepted; // disclaimer onboarding

  @override
  void initState() {
    super.initState();
    // tampilkan disclaimer sekali per sesi pertama (bisa dipakai persisted nanti)
    _accepted = true; // default masuk langsung; disclaimer via showDisclaimer()
    WidgetsBinding.instance.addPostFrameCallback((_) => showDisclaimer(context));
  }

  int _idx = 0;
  final _pages = const [
    LoginScreen(),      // tab: Mulai (flow identifikasi)
    ScanLabelScreen(),  // tab: Scan Label
    ChatScreen(),       // tab: Tanya AI
    HistoryScreen(),    // tab: Riwayat
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _idx, children: _pages),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          backgroundColor: AppTheme.surface,
          indicatorColor: AppTheme.accent.withOpacity(.2),
          labelTextStyle: WidgetStateProperty.all(const TextStyle(
              color: AppTheme.muted, fontSize: 11)),
          iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? AppTheme.accent
                  : AppTheme.muted)),
        ),
        child: NavigationBar(
          selectedIndex: _idx,
          onDestinationSelected: (i) => setState(() => _idx = i),
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Mulai'),
            NavigationDestination(
                icon: Icon(Icons.document_scanner_outlined),
                selectedIcon: Icon(Icons.document_scanner),
                label: 'Scan Label'),
            NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline),
                selectedIcon: Icon(Icons.chat_bubble),
                label: 'Tanya AI'),
            NavigationDestination(
                icon: Icon(Icons.history),
                selectedIcon: Icon(Icons.history_rounded),
                label: 'Riwayat'),
          ],
        ),
      ),
    );
  }
}

/// Disclaimer wajib tampil (sekali per app-start).
void showDisclaimer(BuildContext context) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('Sebelum mulai 🐱',
          style: TextStyle(color: AppTheme.text, fontSize: 18)),
      content: Text(
        'AlergiQ adalah alat bantu identifikasi awal berbasis AI — '
        'BUKAN alat diagnosis medis.\n\n'
        'Hasil identifikasi tidak menggantikan pemeriksaan dokter. '
        'Untuk reaksi berat (sesak napas, bengkak tenggorokan), '
        'segera ke IGD.',
        style: TextStyle(color: AppTheme.muted, fontSize: 13, height: 1.5),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Saya mengerti',
              style: TextStyle(color: AppTheme.accent)),
        ),
      ],
    ),
  );
}

// ══════════════════════════════ SCREEN 1: LOGIN ══════════════════════════════
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final obscure = ValueNotifier<bool>(true);
    return Scaffold(
      body: SafeArea(
        child: Stack(children: [
          // lingkaran dekoratif ungu gelap di pojok
          Positioned(
              top: -40, right: -40, child: _decoCircle(140)),
          Positioned(
              bottom: -30, left: -50, child: _decoCircle(120)),
          SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                const Center(child: CatMascot(size: 150)),
                const SizedBox(height: 10),
                const Center(
                  child: Text.rich(
                    TextSpan(
                      text: 'Alergi',
                      style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.text),
                      children: [
                        TextSpan(
                            text: 'Q',
                            style: TextStyle(color: AppTheme.accentDeep)),
                      ],
                    ),
                  ),
                ),
                const Center(
                  child: Text(
                    'Kenali alergimu dengan AI',
                    style: TextStyle(color: AppTheme.muted, fontSize: 14),
                  ),
                ),
                const SizedBox(height: 36),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      hintText: 'Email / No. HP',
                      prefixIcon: Icon(Icons.mail_outline)),
                ),
                const SizedBox(height: 14),
                ValueListenableBuilder<bool>(
                  valueListenable: obscure,
                  builder: (context, obs, _) => TextField(
                    controller: passCtrl,
                    obscureText: obs,
                    decoration: InputDecoration(
                      hintText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(
                            obs ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => obscure.value = !obs,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                ElevatedButton(
                  onPressed: () => _goNext(context),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Masuk'),
                      SizedBox(width: 6),
                      Icon(Icons.arrow_forward, size: 18),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Expanded(child: Divider(color: AppTheme.surface2)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text('atau lanjut dengan',
                          style:
                              TextStyle(color: AppTheme.muted, fontSize: 12)),
                    ),
                    const Expanded(child: Divider(color: AppTheme.surface2)),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _SocialBtn(
                        icon: Icons.g_mobiledata,
                        label: 'Google',
                        onTap: () => _goNext(context)),
                    _SocialBtn(
                        icon: Icons.apple,
                        label: 'Apple',
                        onTap: () => _goNext(context)),
                    _SocialBtn(
                        icon: Icons.apps,
                        label: 'Lainnya',
                        onTap: () => _goNext(context)),
                  ],
                ),
                const SizedBox(height: 24),
                Center(
                  child: TextButton(
                    onPressed: () => _goNext(context),
                    child: Text.rich(
                      TextSpan(
                        text: 'Belum punya akun? ',
                        style: const TextStyle(color: AppTheme.muted),
                        children: const [
                          TextSpan(
                              text: 'Lewati',
                              style: TextStyle(color: AppTheme.accent)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  Widget _decoCircle(double d) => Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppTheme.bubble.withOpacity(.25),
        ),
      );

  void _goNext(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SymptomScreen()),
    );
  }
}

class _SocialBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _SocialBtn({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppTheme.text, size: 22),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(color: AppTheme.text)),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════ SCREEN 2: GEJALA ══════════════════════════════
class SymptomScreen extends StatefulWidget {
  const SymptomScreen({super.key});

  @override
  State<SymptomScreen> createState() => _SymptomScreenState();
}

class _SymptomScreenState extends State<SymptomScreen> {
  final Set<int> _selected = {};
  final _searchCtrl = TextEditingController();
  final _otherCtrl = TextEditingController();
  List<Map<String, dynamic>> _symptoms = [];
  List<Map<String, dynamic>> _filtered = [];

  @override
  void initState() {
    super.initState();
    AllergenData.load().then((d) => setState(() {
          _symptoms = d.symptoms;
          _filtered = d.symptoms;
        }));
    _searchCtrl.addListener(_applyFilter);
  }

  void _applyFilter() {
    final q = _searchCtrl.text.toLowerCase();
    setState(() {
      _filtered = _symptoms
          .where((s) =>
              (s['label'] as String).toLowerCase().contains(q))
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Memasukkan Gejala')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: const StepProgress(step: 2),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 20, 24, 6),
              child: Text(
                'Apa saja gejala yang sedang kamu rasakan?',
                style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.text),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: TextField(
                controller: _searchCtrl,
                decoration: const InputDecoration(
                    hintText: 'Cari gejala...',
                    prefixIcon: Icon(Icons.search),
                    contentPadding:
                        EdgeInsets.symmetric(vertical: 12, horizontal: 14)),
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(20),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 2.4,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10),
                itemCount: _filtered.length,
                itemBuilder: (context, i) {
                  final idx = _symptoms.indexOf(_filtered[i]);
                  final s = _filtered[i];
                  final sel = _selected.contains(idx);
                  return InkWell(
                    onTap: () => setState(() {
                      sel ? _selected.remove(idx) : _selected.add(idx);
                    }),
                    borderRadius: BorderRadius.circular(14),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      decoration: BoxDecoration(
                        color: sel
                            ? AppTheme.accent.withOpacity(.15)
                            : AppTheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: sel ? AppTheme.accent : Colors.transparent,
                          width: 1.4,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Icon(Icons.healing_rounded,
                              color: sel ? AppTheme.accent : AppTheme.muted,
                              size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              s['label'],
                              style: TextStyle(
                                color: AppTheme.text,
                                fontWeight:
                                    sel ? FontWeight.w600 : FontWeight.normal,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: TextField(
                controller: _otherCtrl,
                decoration: const InputDecoration(
                    hintText: 'Gejala lainnya (opsional)'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: ElevatedButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PhotoScreen(
                      selectedSymptoms: _selected
                          .map((i) => _symptoms[i]['label'] as String)
                          .toList(),
                      otherSymptom: _otherCtrl.text.trim(),
                    ),
                  ),
                ),
                child: const Text('Lanjut'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════ SCREEN 3: FOTO ══════════════════════════════
class PhotoScreen extends StatefulWidget {
  final List<String> selectedSymptoms;
  final String otherSymptom;
  const PhotoScreen({
    super.key,
    required this.selectedSymptoms,
    this.otherSymptom = '',
  });

  @override
  State<PhotoScreen> createState() => _PhotoScreenState();
}

class _PhotoScreenState extends State<PhotoScreen> {
  File? _image;
  final _descCtrl = TextEditingController();
  String _location = 'Belum dipilih';
  String _duration = 'Belum dipilih';
  final _picker = ImagePicker();
  final _dahl = DahlService();

  static const _locations = [
    'Wajah', 'Lengan', 'Tangan', 'Kaki', 'Badan', 'Leher', 'Lainnya'
  ];
  static const _durations = [
    'Baru hari ini', '1–3 hari', '3–7 hari', 'Lebih dari 1 minggu'
  ];

  Future<void> _pick(ImageSource src) async {
    final picked = await _picker.pickImage(
        source: src, imageQuality: 70, maxWidth: 1024);
    if (picked != null) setState(() => _image = File(picked.path));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Memasukkan Photo')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepProgress(step: 3),
              const SizedBox(height: 20),
              const Text(
                'Tambahkan foto (Opsional)',
                style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.text),
              ),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () => _pick(ImageSource.gallery),
                child: Container(
                  height: 200,
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: _image != null
                      ? Stack(children: [
                          ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.file(_image!,
                                  fit: BoxFit.cover,
                                  width: double.infinity)),
                          Positioned(
                            top: 8,
                            right: 8,
                            child: GestureDetector(
                              onTap: () => setState(() => _image = null),
                              child: const CircleAvatar(
                                radius: 14,
                                backgroundColor: Colors.black54,
                                child: Icon(Icons.close,
                                    size: 16, color: Colors.white),
                              ),
                            ),
                          ),
                        ])
                      : const Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_a_photo,
                                  size: 38, color: AppTheme.accent),
                              SizedBox(height: 8),
                              Text('Ambil / pilih foto',
                                  style: TextStyle(color: AppTheme.muted)),
                            ],
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              // Chat bubble ala design
              _bubble('Ini area apa ya?'),
              _bubble('Seberapa lama muncul?'),
              _bubble('Apakah terasa gatal atau sakit?'),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Informasi tambahan',
                          style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value:
                            _location == 'Belum dipilih' ? null : _location,
                        dropdownColor: AppTheme.surface2,
                        decoration:
                            const InputDecoration(labelText: 'Area tubuh'),
                        items: _locations
                            .map((l) => DropdownMenuItem(
                                value: l, child: Text(l)))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _location = v ?? _location),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value:
                            _duration == 'Belum dipilih' ? null : _duration,
                        dropdownColor: AppTheme.surface2,
                        decoration:
                            const InputDecoration(labelText: 'Durasi'),
                        items: _durations
                            .map((d) => DropdownMenuItem(
                                value: d, child: Text(d)))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _duration = v ?? _duration),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _descCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                            hintText: 'Deskripsi singkat (gatal? sakit?)'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => QuestionnaireScreen(
                      symptoms: [
                        ...widget.selectedSymptoms,
                        if (widget.otherSymptom.isNotEmpty)
                          widget.otherSymptom
                      ],
                      image: _image,
                      photoNote: [
                        if (_location != 'Belum dipilih') 'Area: $_location',
                        if (_duration != 'Belum dipilih') 'Durasi: $_duration',
                        if (_descCtrl.text.trim().isNotEmpty)
                          _descCtrl.text.trim(),
                      ].join('. '),
                    ),
                  ),
                ),
                child: const Text('Lanjut'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bubble(String text) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: AppTheme.bubble.withOpacity(.7),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(4),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(16),
          ),
        ),
        child: Text(text,
            style: const TextStyle(color: AppTheme.text, fontSize: 13)),
      ),
    );
  }
}

// ══════════════════════════════ SCREEN 4: KUESIONER ══════════════════════════════
class QuestionnaireScreen extends StatefulWidget {
  final List<String> symptoms;
  final File? image;
  final String? photoNote;
  const QuestionnaireScreen({
    super.key,
    required this.symptoms,
    this.image,
    this.photoNote,
  });

  @override
  State<QuestionnaireScreen> createState() => _QuestionnaireScreenState();
}

class _QuestionnaireScreenState extends State<QuestionnaireScreen> {
  final _ageCtrl = TextEditingController();
  String _gender = 'Laki-laki';
  String _history = 'no';
  final _historyCtrl = TextEditingController();
  final Set<String> _triggers = {};
  bool _loading = false;
  String? _error;

  static const _triggerOptions = [
    'Makanan', 'Debu', 'Cuaca', 'Obat-obatan', 'Lainnya'
  ];

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dahl = DahlService();
      String? photoNote = widget.photoNote;
      if (widget.image != null) {
        final autoNote = await dahl.photoNoteFromImage(widget.image!);
        photoNote = photoNote == null || photoNote.isEmpty
            ? autoNote
            : '$photoNote. $autoNote';
      }
      final historyText = _history == 'yes'
          ? 'Ya — ${_historyCtrl.text}'
          : 'Tidak ada';
      final result = await dahl.identify(
        symptoms:
            widget.symptoms.isEmpty ? ['tidak disebutkan'] : widget.symptoms,
        age: int.tryParse(_ageCtrl.text) ?? 25,
        gender: _gender,
        allergyHistory: historyText,
        triggers: _triggers.isEmpty ? ['tidak disebutkan'] : _triggers.toList(),
        photoNote: photoNote,
      );
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
            builder: (_) => ResultScreen(
                result: result,
                disclaimer:
                    'Hasil identifikasi ini BUKAN diagnosis medis. Konsultasikan dengan dokter.')),
      );
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Gagal identifikasi: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mengisi Kuisioner')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepProgress(step: 4),
              const SizedBox(height: 20),
              const Text('Mari isi beberapa pertanyaan lagi',
                  style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.text)),
              const SizedBox(height: 20),

              // Informasi Pribadi
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Informasi Pribadi',
                          style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: _ageCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Usia', hintText: 'cth: 25'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _gender,
                            dropdownColor: AppTheme.surface2,
                            decoration:
                                const InputDecoration(labelText: 'Gender'),
                            items: const [
                              DropdownMenuItem(
                                  value: 'Laki-laki',
                                  child: Text('Laki-laki')),
                              DropdownMenuItem(
                                  value: 'Perempuan',
                                  child: Text('Perempuan')),
                            ],
                            onChanged: (v) =>
                                setState(() => _gender = v ?? _gender),
                          ),
                        ),
                      ]),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Riwayat Alergi
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Riwayat Alergi',
                          style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: FontWeight.w600)),
                      Row(children: [
                        Expanded(
                          child: RadioListTile(
                            value: 'no',
                            groupValue: _history,
                            onChanged: (v) => setState(() => _history = v!),
                            title: const Text('Tidak ada',
                                style: TextStyle(
                                    color: AppTheme.text, fontSize: 14)),
                            activeColor: AppTheme.accent,
                          ),
                        ),
                        Expanded(
                          child: RadioListTile(
                            value: 'yes',
                            groupValue: _history,
                            onChanged: (v) => setState(() => _history = v!),
                            title: const Text('Ada',
                                style: TextStyle(
                                    color: AppTheme.text, fontSize: 14)),
                            activeColor: AppTheme.accent,
                          ),
                        ),
                      ]),
                      if (_history == 'yes')
                        TextField(
                          controller: _historyCtrl,
                          decoration: const InputDecoration(
                              hintText:
                                  'Alergi apa? (cth: seafood, debu, obat)'),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Pemicu
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Pemicu yang Dicurigai',
                          style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _triggerOptions.map((t) {
                          final sel = _triggers.contains(t);
                          return FilterChip(
                            label: Text(t,
                                style: TextStyle(
                                    color: sel
                                        ? Colors.black
                                        : AppTheme.text)),
                            selected: sel,
                            selectedColor: AppTheme.accent,
                            backgroundColor: AppTheme.surface2,
                            checkmarkColor: Colors.black,
                            onSelected: (v) => setState(() {
                              v ? _triggers.add(t) : _triggers.remove(t);
                            }),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!,
                    style: const TextStyle(color: Colors.redAccent)),
              ],
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _loading ? null : _submit,
                child: _loading
                    ? const SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Lihat Hasil'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════ SCREEN 5: HASIL ══════════════════════════════
class ResultScreen extends StatelessWidget {
  final IdentificationResult result;
  final String disclaimer;
  const ResultScreen(
      {super.key, required this.result, required this.disclaimer});

  Color _probColor(int p) => p >= 70
      ? AppTheme.accent
      : (p >= 40 ? AppTheme.accentDeep : AppTheme.muted);

  @override
  Widget build(BuildContext context) {
    final top = result.results.isNotEmpty ? result.results.first : null;
    final others = result.results.length > 1
        ? result.results.sublist(1)
        : <AllergyProb>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Hasil')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepProgress(step: 5),
              const SizedBox(height: 20),
              const Text('Hasil Identifikasi',
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.text)),
              const SizedBox(height: 16),

              // Hero card dengan border gradient ungu
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: const LinearGradient(colors: [
                    AppTheme.accent,
                    AppTheme.accentDeep
                  ]),
                ),
                padding: const EdgeInsets.all(1.6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(17),
                  onTap: () {
                    final typeId = switch (top?.type) {
                      'kontak' => 'kontak',
                      'makanan' => 'makanan',
                      'debu' => 'debu',
                      'obat' => 'obat',
                      _ => '',
                    };
                    if (typeId.isNotEmpty) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                AllergyDetailScreen(typeId: typeId)),
                      );
                    }
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(17),
                    ),
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color:
                                    AppTheme.accentDeep.withOpacity(.35),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Text('Kemungkinan Tertinggi',
                                  style: TextStyle(
                                      color: AppTheme.accent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600)),
                            ),
                            const SizedBox(height: 10),
                            if (top != null) ...[
                              Text(top.label,
                                  style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.text)),
                              const SizedBox(height: 2),
                              Text('${top.probability}%',
                                  style: TextStyle(
                                      fontSize: 38,
                                      fontWeight: FontWeight.w900,
                                      color: _probColor(top.probability))),
                              if (top.reason.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(top.reason,
                                    style: const TextStyle(
                                        color: AppTheme.muted,
                                        fontSize: 12)),
                              ],
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const CatMascot(size: 88, withMagnifier: false),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),

              // Kemungkinan Lain
              if (others.isNotEmpty) ...[
                const Text('Kemungkinan Lain',
                    style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                ...others.map((r) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.circle_outlined,
                            color: _probColor(r.probability), size: 22),
                        title: Text(r.label,
                            style: const TextStyle(
                                color: AppTheme.text, fontSize: 14)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${r.probability}%',
                                style: TextStyle(
                                    color: _probColor(r.probability),
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right,
                                color: AppTheme.muted, size: 20),
                          ],
                        ),
                        onTap: () {
                          final typeId = switch (r.type) {
                            'kontak' => 'kontak',
                            'makanan' => 'makanan',
                            'debu' => 'debu',
                            'obat' => 'obat',
                            _ => '',
                          };
                          if (typeId.isNotEmpty) {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => AllergyDetailScreen(
                                      typeId: typeId)),
                            );
                          }
                        },
                      ),
                    )),
              ],
              const SizedBox(height: 12),

              // Saran
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.bubble.withOpacity(.35),
                  border: Border.all(color: AppTheme.accent.withOpacity(.5)),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(children: [
                      Icon(Icons.lightbulb_outline,
                          color: AppTheme.accent, size: 18),
                      SizedBox(width: 6),
                      Text('Saran',
                          style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: FontWeight.w600)),
                    ]),
                    const SizedBox(height: 6),
                    Text(result.advice,
                        style: const TextStyle(
                            color: AppTheme.muted, fontSize: 13)),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(disclaimer,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: AppTheme.muted, fontSize: 11)),
              const SizedBox(height: 20),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await LocalDb.saveResult(
                        symptoms: [],
                        triggers: [],
                        topType: top?.label ?? '-',
                        topProb: top?.probability ?? 0,
                        fullJson: {
                          'results': result.results
                              .map((r) => {
                                    'type': r.label,
                                    'probability': r.probability,
                                    'reason': r.reason,
                                  })
                              .toList(),
                          'advice': result.advice,
                          'severity': result.severity,
                        },
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Hasil disimpan ke Riwayat ✅')),
                        );
                      }
                    },
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Simpan Hasil'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () =>
                        Navigator.popUntil(context, (r) => r.isFirst),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Mulai Lagi'),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
