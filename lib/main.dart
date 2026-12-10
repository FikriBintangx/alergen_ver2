import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart:ui' show FontFeature, ImageFilter;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'rag_service.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'allergy_detail_screen.dart';
import 'cat_mascot.dart';
import 'chat_screen.dart';
import 'history_screen.dart';
import 'local_db.dart';
import 'native_ui.dart';
import 'scan_label_screen.dart';
import 'skin_vision_service.dart';
import 'backoffice_ai.dart';
import 'data_loader.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  try {
    final savedTheme = await LocalDb.getMeta('theme_mode');
    AppTheme.setDark(savedTheme == 'dark');
  } catch (_) {}
  _applySystemBars(AppTheme.isDark);
  runApp(const AlergiQApp());
}

void _applySystemBars(bool dark) {
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
  ));
}

Future<void> showAlergiQPopup(
  BuildContext context, {
  required String title,
  required String message,
  String buttonLabel = 'Mengerti',
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: AppTheme.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const RepaintBoundary(child: CatMascot(size: 56)),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(ctx).pop();
                },
                child: Text(buttonLabel),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _BouncingScrollBehavior extends NativeScrollBehavior {
  const _BouncingScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }
}

class AlergiQApp extends StatelessWidget {
  const AlergiQApp({super.key});

  static const PageTransitionsTheme _cupertinoTransitions =
      PageTransitionsTheme(
    builders: {
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    },
  );

  static ThemeData _buildObsidianDarkTheme(ThemeData base) {
    const obsidianBg = Color(0xFF09090D);
    const obsidianSurface = Color(0xFF111118);
    return base.copyWith(
      scaffoldBackgroundColor: obsidianBg,
      colorScheme: base.colorScheme.copyWith(
        surface: obsidianSurface,
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: obsidianBg,
      ),
      pageTransitionsTheme: _cupertinoTransitions,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppTheme.isDarkNotifier,
      builder: (_, isDark, __) {
        _applySystemBars(isDark);
        return MaterialApp(
          title: 'AlergiQ',
          scrollBehavior: const _BouncingScrollBehavior(),
          theme: AppTheme.light.copyWith(
            pageTransitionsTheme: _cupertinoTransitions,
          ),
          darkTheme: _buildObsidianDarkTheme(AppTheme.dark),
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          home: const MainNav(),
          routes: {'/login': (_) => const LoginScreen()},
          debugShowCheckedModeBanner: false,
        );
      },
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final seen = await LocalDb.getMeta('disclaimer_accepted');
      if (seen != '1' && mounted) {
        showDisclaimer(context);
      }
    });
  }

  int _idx = 0;
  int _themeTapTick = 0;
  final List<int> _tapTicks = [0, 0, 0, 0];
  final Set<int> _visited = {0};
  final GlobalKey<HistoryScreenState> _historyKey =
      GlobalKey<HistoryScreenState>();

  Widget _buildTab(int index) {
    if (!_visited.contains(index)) return const SizedBox.shrink();
    return switch (index) {
      0 => const LoginScreen(),
      1 => const ScanLabelScreen(),
      2 => const ChatScreen(),
      3 => HistoryScreen(key: _historyKey),
      _ => const SizedBox.shrink(),
    };
  }

  void _selectTab(int i) {
    AppHaptics.selection();
    setState(() {
      _idx = i;
      _tapTicks[i]++;
      _visited.add(i);
    });
    if (i == 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _historyKey.currentState?.refresh();
      });
    }
  }

  void _toggleTheme() {
    AppHaptics.medium();
    AppTheme.toggle();
    LocalDb.setMeta('theme_mode', AppTheme.isDark ? 'dark' : 'light');
    setState(() => _themeTapTick++);
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    const navItems = [
      (
        icon: Icons.home_outlined,
        selectedIcon: Icons.home,
        label: 'Mulai',
      ),
      (
        icon: Icons.document_scanner_outlined,
        selectedIcon: Icons.document_scanner,
        label: 'Scan Label',
      ),
      (
        icon: Icons.chat_bubble_outline,
        selectedIcon: Icons.chat_bubble,
        label: 'Tanya AI',
      ),
      (
        icon: Icons.history,
        selectedIcon: Icons.history_rounded,
        label: 'Riwayat',
      ),
    ];

    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _idx,
        children: List.generate(4, (i) {
          final active = _idx == i;
          return AnimatedOpacity(
            opacity: active ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: AnimatedSlide(
              offset: active ? Offset.zero : const Offset(0, 0.015),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: _buildTab(i),
            ),
          );
        }),
      ),
      bottomNavigationBar: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.isDark
                  ? const Color(0xCC09090D)
                  : AppTheme.surface.withValues(alpha: 0.84),
              border: Border(
                top: BorderSide(
                  color: AppTheme.isDark
                      ? Colors.white.withValues(alpha: 0.12)
                      : Colors.black.withValues(alpha: 0.08),
                  width: 1,
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: Text(
                        navItems[_idx].label,
                        key: ValueKey(_idx),
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          height: 54,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            color: AppTheme.isDark
                                ? Colors.white.withValues(alpha: 0.05)
                                : Colors.black.withValues(alpha: 0.03),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppTheme.isDark
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : Colors.black.withValues(alpha: 0.08),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: List.generate(navItems.length, (i) {
                              final item = navItems[i];
                              final selected = _idx == i;
                              return Semantics(
                                button: true,
                                selected: selected,
                                label: item.label,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _selectTab(i),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 5),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      width: 44,
                                      height: 44,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: selected
                                            ? AppTheme.accent
                                                .withValues(alpha: 0.14)
                                            : Colors.transparent,
                                      ),
                                      child: _AnimatedNavIcon(
                                        icon: item.icon,
                                        selectedIcon: item.selectedIcon,
                                        selected: selected,
                                        tapTick: _tapTicks[i],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Semantics(
                          button: true,
                          label:
                              AppTheme.isDark ? 'Mode Terang' : 'Mode Gelap',
                          child: GestureDetector(
                            onTap: _toggleTheme,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              width: 54,
                              height: 54,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppTheme.isDark
                                    ? Colors.white.withValues(alpha: 0.05)
                                    : Colors.black.withValues(alpha: 0.03),
                                border: Border.all(
                                  color: AppTheme.isDark
                                      ? Colors.white.withValues(alpha: 0.12)
                                      : Colors.black.withValues(alpha: 0.08),
                                  width: 1,
                                ),
                              ),
                              child: _AnimatedThemeToggle(
                                isDark: AppTheme.isDark,
                                tapTick: _themeTapTick,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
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
      title: Text('Sebelum mulai 🐱',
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
          onPressed: () {
            HapticFeedback.selectionClick();
            LocalDb.setMeta('disclaimer_accepted', '1');
            Navigator.pop(ctx);
          },
          child: Text('Saya mengerti',
              style: TextStyle(color: AppTheme.accent)),
        ),
      ],
    ),
  );
}

// ══════════════════════════════ SCREEN 1: PROFIL KULIT & MULAI ══════════════════════════════
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _nameCtrl = TextEditingController();
  final _ageCtrl = TextEditingController();
  String _gender = 'Laki-laki';
  String _skinType = 'Normal';
  String _history = 'no';
  bool _editingProfile = false;
  bool _busy = false;
  Map<String, dynamic>? _savedProfile;

  static const _skinTypes = [
    'Normal',
    'Kering',
    'Berminyak',
    'Sensitif',
    'Eksim/Atopik',
  ];

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ageCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final raw = await LocalDb.getMeta('user_profile');
    if (raw == null || raw.isEmpty) {
      if (mounted) setState(() => _savedProfile = null);
      return;
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _savedProfile = map;
        _nameCtrl.text = (map['name'] ?? '').toString();
        _ageCtrl.text = (map['age'] ?? '').toString();
        final g = (map['gender'] ?? 'Laki-laki').toString();
        _gender = (g == 'Laki-laki' || g == 'Perempuan') ? g : 'Laki-laki';
        final s = (map['skin_type'] ?? 'Normal').toString();
        _skinType = _skinTypes.contains(s) ? s : 'Normal';
        _history = (map['history'] ?? 'no').toString() == 'yes' ? 'yes' : 'no';
      });
    } catch (_) {
      if (mounted) setState(() => _savedProfile = null);
    }
  }

  Future<void> _saveProfileAndStart() async {
    setState(() => _busy = true);
    try {
      final profile = <String, dynamic>{
        'name': _nameCtrl.text.trim(),
        'age': _ageCtrl.text.trim(),
        'gender': _gender,
        'skin_type': _skinType,
        'history': _history,
      };
      await LocalDb.setMeta('user_profile', jsonEncode(profile));
      if (!mounted) return;
      setState(() {
        _savedProfile = profile;
        _editingProfile = false;
      });
      _goNext(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearProfile() async {
    await LocalDb.setMeta('user_profile', '');
    if (!mounted) return;
    setState(() {
      _savedProfile = null;
      _editingProfile = false;
      _nameCtrl.clear();
      _ageCtrl.clear();
      _gender = 'Laki-laki';
      _skinType = 'Normal';
      _history = 'no';
    });
    showAlergiQPopup(
      context,
      title: 'Profil Dihapus',
      message: 'Profil data diri kamu berhasil dihapus.',
    );
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final hasProfile = _savedProfile != null && !_editingProfile;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(children: [
          Positioned(top: -40, right: -40, child: _decoCircle(140)),
          Positioned(bottom: -30, left: -50, child: _decoCircle(120)),
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
                24, 20, 24, AppTheme.navBarClearance),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                const Center(child: RepaintBoundary(child: CatMascot(size: 132))),
                const SizedBox(height: 8),
                Center(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.0, end: 1.0),
                    duration: const Duration(milliseconds: 820),
                    curve: const Cubic(0.16, 1.0, 0.3, 1.0),
                    child: RepaintBoundary(
                      child: Text.rich(
                        TextSpan(
                          text: 'Alergi',
                          style: TextStyle(
                            fontSize: 30.0,
                            fontStyle: FontStyle.italic,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: AppTheme.text,
                          ),
                          children: [
                            TextSpan(
                              text: 'Q',
                              style: TextStyle(color: AppTheme.accentDeep),
                            ),
                          ],
                        ),
                      ),
                    ),
                    builder: (_, t, child) => Opacity(
                      opacity: (0.6 + 0.4 * t).clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: 1.0 + 0.24 * (1.0 - t),
                        alignment: Alignment.center,
                        filterQuality: FilterQuality.medium,
                        child: child,
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Text(
                    'Kenali alergi & kondisi kulitmu secara offline',
                    style: TextStyle(color: AppTheme.muted, fontSize: 13.5),
                  ),
                ),
                const SizedBox(height: 24),
                if (hasProfile) ...[
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: AppTheme.accent.withOpacity(.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.person_outline,
                                color: AppTheme.accent, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                (_savedProfile!['name']?.toString().isNotEmpty ??
                                        false)
                                    ? 'Halo, ${_savedProfile!['name']} 👋'
                                    : 'Profil Kulit Tersimpan',
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if ((_savedProfile!['age']?.toString().isNotEmpty ??
                                false))
                              _profileChip('${_savedProfile!['age']} thn'),
                            _profileChip(
                                (_savedProfile!['gender'] ?? 'Laki-laki')
                                    .toString()),
                            _profileChip(
                                'Kulit: ${_savedProfile!['skin_type'] ?? 'Normal'}'),
                            _profileChip(
                                (_savedProfile!['history'] == 'yes')
                                    ? 'Ada riwayat alergi'
                                    : 'Tanpa riwayat alergi'),
                          ],
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            _goNext(context);
                          },
                          icon: const Icon(Icons.arrow_forward, size: 18),
                          label: const Text('Mulai Skrining'),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _editingProfile = true);
                                },
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                label: const Text('Ubah Profil'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            TextButton.icon(
                              onPressed: _clearProfile,
                              icon: Icon(Icons.delete_outline,
                                  size: 16, color: AppTheme.danger),
                              label: Text('Hapus',
                                  style: TextStyle(color: AppTheme.danger)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  // Opsi 1: Isi Data Diri (Sinkron ke Skrining Kulit)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.tune_rounded,
                                color: AppTheme.accent, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Opsi 1: Isi Data Diri (Opsional)',
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (_editingProfile)
                              TextButton(
                                onPressed: () =>
                                    setState(() => _editingProfile = false),
                                child: Text('Batal',
                                    style: TextStyle(color: AppTheme.muted)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Otomatis sinkron ke skrining penyakit kulit & alergi.',
                          style:
                              TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _nameCtrl,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Nama panggilan (opsional)',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: _ageCtrl,
                                keyboardType: TextInputType.number,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Umur',
                                  hintText: 'cth: 22',
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String>(
                                value: _gender,
                                dropdownColor: AppTheme.surface2,
                                decoration: const InputDecoration(
                                    labelText: 'Jenis Kelamin'),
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
                          ],
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          value: _skinType,
                          dropdownColor: AppTheme.surface2,
                          decoration: const InputDecoration(
                            labelText: 'Tipe Kulit',
                            prefixIcon: Icon(Icons.spa_outlined),
                          ),
                          items: _skinTypes
                              .map((t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(t),
                                  ))
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _skinType = v ?? _skinType),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Riwayat Alergi',
                          style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(child: Text('Tidak ada')),
                                selected: _history == 'no',
                                selectedColor: AppTheme.accent,
                                backgroundColor: AppTheme.surface2,
                                labelStyle: TextStyle(
                                  color: _history == 'no'
                                      ? AppTheme.onAccent
                                      : AppTheme.text,
                                  fontWeight: FontWeight.w600,
                                ),
                                onSelected: (_) =>
                                    setState(() => _history = 'no'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(child: Text('Ada')),
                                selected: _history == 'yes',
                                selectedColor: AppTheme.accent,
                                backgroundColor: AppTheme.surface2,
                                labelStyle: TextStyle(
                                  color: _history == 'yes'
                                      ? AppTheme.onAccent
                                      : AppTheme.text,
                                  fontWeight: FontWeight.w600,
                                ),
                                onSelected: (_) =>
                                    setState(() => _history = 'yes'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: _busy
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  _saveProfileAndStart();
                                },
                          icon: const Icon(Icons.arrow_forward, size: 18),
                          label: const Text('Simpan & Mulai Skrining'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Opsi 2: Langsung Mulai Tanpa Isi Data
                  OutlinedButton.icon(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      _goNext(context);
                    },
                    icon: const Icon(Icons.flash_on_outlined, size: 18),
                    label: const Text('Langsung Mulai Tanpa Isi Data'),
                  ),
                ],
                const SizedBox(height: 140),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  Widget _profileChip(String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppTheme.surface2,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: AppTheme.borderSubtle),
        ),
        child: Text(
          label,
          style: TextStyle(color: AppTheme.text, fontSize: 11.5),
        ),
      );

  Widget _decoCircle(double d) => Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppTheme.bubble.withOpacity(.25),
        ),
      );

  void _goNext(BuildContext context) {
    HapticFeedback.lightImpact();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SymptomScreen()),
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
  Timer? _debounce;
  List<Map<String, dynamic>> _symptoms = [];
  List<({int index, Map<String, dynamic> data})> _filtered = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    AllergenData.load().then((d) {
      if (!mounted) return;
      setState(() {
        _symptoms = d.symptoms;
        _filtered = List.generate(
            d.symptoms.length, (i) => (index: i, data: d.symptoms[i]));
        _loading = false;
      });
    });
    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _otherCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), _applyFilter);
  }

  void _applyFilter() {
    if (!mounted) return;
    final q = _searchCtrl.text.trim().toLowerCase();
    setState(() {
      _filtered = [
        for (int i = 0; i < _symptoms.length; i++)
          if (q.isEmpty ||
              (_symptoms[i]['label'] as String).toLowerCase().contains(q))
            (index: i, data: _symptoms[i]),
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const AnimatedItalicHeader(title: 'Pilih Gejala')),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: const StepProgress(step: 2),
            ),
            Padding(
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
                decoration: InputDecoration(
                  hintText: 'Cari gejala...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          tooltip: 'Hapus pencarian',
                          onPressed: () {
                            _searchCtrl.clear();
                            _applyFilter();
                          },
                        )
                      : null,
                  contentPadding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: IosActivitySpinner(size: 24))
                  : _filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Gejala tidak ditemukan.\nCoba kata kunci lain atau tulis di kolom bawah.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppTheme.muted),
                            ),
                          ),
                        )
                      : GridView.builder(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.all(20),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  childAspectRatio: 2.4,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10),
                          itemCount: _filtered.length,
                          itemBuilder: (context, i) {
                            final item = _filtered[i];
                            final idx = item.index;
                            final s = item.data;
                            final sel = _selected.contains(idx);
                            return InkWell(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  sel
                                      ? _selected.remove(idx)
                                      : _selected.add(idx);
                                });
                              },
                              borderRadius: BorderRadius.circular(14),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? AppTheme.accent.withOpacity(.15)
                                      : AppTheme.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: sel
                                        ? AppTheme.accent
                                        : Colors.transparent,
                                    width: 1.4,
                                  ),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  children: [
                                    Icon(Icons.healing_rounded,
                                        color: sel
                                            ? AppTheme.accent
                                            : AppTheme.muted,
                                        size: 20),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        s['label'],
                                        style: TextStyle(
                                          color: AppTheme.text,
                                          fontWeight: sel
                                              ? FontWeight.w600
                                              : FontWeight.normal,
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
                onPressed: () {
                  if (_selected.isEmpty && _otherCtrl.text.trim().isEmpty) {
                    HapticFeedback.mediumImpact();
                    showAlergiQPopup(
                      context,
                      title: 'Pilih Minimal 1 Gejala',
                      message:
                          'Pilih minimal 1 gejala yang kamu rasakan atau tulis di kolom gejala lainnya sebelum lanjut.',
                    );
                    return;
                  }
                  HapticFeedback.lightImpact();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PhotoScreen(
                        selectedSymptoms: _selected
                            .map((i) => _symptoms[i]['label'] as String)
                            .toList(),
                        otherSymptom: _otherCtrl.text.trim(),
                      ),
                    ),
                  );
                },
                child: Text(_selected.isEmpty
                    ? 'Lanjut'
                    : 'Lanjut (${_selected.length} dipilih)'),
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
  SkinVisionResult? _visionResult;
  bool _analyzingPhoto = false;
  final _descCtrl = TextEditingController();
  String _location = 'Belum dipilih';
  String _duration = 'Belum dipilih';
  final _picker = ImagePicker();

  static const _locations = [
    'Wajah', 'Lengan', 'Tangan', 'Kaki', 'Badan', 'Leher', 'Lainnya'
  ];
  static const _durations = [
    'Baru hari ini', '1–3 hari', '3–7 hari', 'Lebih dari 1 minggu'
  ];

  Future<void> _pick(ImageSource src) async {
    HapticFeedback.lightImpact();
    final picked = await _picker.pickImage(
        source: src, imageQuality: 75, maxWidth: 1024);
    if (picked == null) return;
    final file = File(picked.path);
    setState(() {
      _image = file;
      _visionResult = null;
      _analyzingPhoto = true;
    });
    final res = await SkinVisionService.analyze(file);
    if (mounted) {
      setState(() {
        _visionResult = res;
        _analyzingPhoto = false;
      });
    }
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    super.dispose();
  }

  void _goNext(BuildContext context) {
    HapticFeedback.lightImpact();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => QuestionnaireScreen(
          symptoms: [
            ...widget.selectedSymptoms,
            if (widget.otherSymptom.isNotEmpty) widget.otherSymptom
          ],
          image: _image,
          photoNote: [
            if (_location != 'Belum dipilih') 'Area: $_location',
            if (_duration != 'Belum dipilih') 'Durasi: $_duration',
            if (_descCtrl.text.trim().isNotEmpty) _descCtrl.text.trim(),
          ].join('. '),
          visionPredictions: _visionResult?.predictions,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const AnimatedItalicHeader(title: 'Foto Ruam (Opsional)'),
        actions: [
          TextButton(
            onPressed: () => _goNext(context),
            child: Text('Lewati',
                style: TextStyle(color: AppTheme.accent)),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepProgress(step: 3),
              const SizedBox(height: 20),
              Text(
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
                                  cacheHeight: 400,
                                  width: double.infinity)),
                          Positioned(
                            top: 4,
                            right: 4,
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: IconButton(
                                tooltip: 'Hapus foto',
                                onPressed: () => setState(() {
                                  _image = null;
                                  _visionResult = null;
                                }),
                                icon: const CircleAvatar(
                                  radius: 15,
                                  backgroundColor: Colors.black54,
                                  child: Icon(Icons.close,
                                      size: 16, color: Colors.white),
                                ),
                              ),
                            ),
                          ),
                        ])
                      : Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_a_photo,
                                  size: 38, color: AppTheme.accent),
                              SizedBox(height: 8),
                              Text('Ketuk untuk pilih foto ruam',
                                  style: TextStyle(color: AppTheme.muted)),
                            ],
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pick(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt_outlined, size: 16),
                    label: const Text('Kamera'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pick(ImageSource.gallery),
                    icon: const Icon(Icons.photo_outlined, size: 16),
                    label: const Text('Galeri'),
                  ),
                ),
              ]),
              if (_analyzingPhoto) ...[
                const SizedBox(height: 12),
                Row(children: [
                  const IosActivitySpinner(size: 16),
                  SizedBox(width: 10),
                  Text('Menganalisis ciri visual foto...',
                      style: TextStyle(color: AppTheme.muted, fontSize: 12.5)),
                ]),
              ] else if (_visionResult != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: !_visionResult!.qualityOk
                          ? AppTheme.warning.withOpacity(.55)
                          : AppTheme.accent.withOpacity(.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(
                          !_visionResult!.qualityOk
                              ? Icons.warning_amber_rounded
                              : Icons.auto_awesome,
                          color: !_visionResult!.qualityOk
                              ? AppTheme.warning
                              : AppTheme.accent,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            !_visionResult!.qualityOk
                                ? 'Kualitas Foto Perlu Ditingkatkan'
                                : _visionResult!.engine == 'gemini_vision'
                                    ? 'Analisis Visual AI'
                                    : _visionResult!.engine == 'low_confidence'
                                        ? 'Kepercayaan Visual Rendah'
                                        : 'Pra-pemrosesan Visual Lokal',
                            style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        if (_visionResult!.preprocessed)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.accent.withOpacity(.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Normalized',
                              style: TextStyle(
                                color: AppTheme.accent,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 6),
                      Text(
                        _visionResult!.summary,
                        style: TextStyle(
                            color: AppTheme.muted, fontSize: 12, height: 1.4),
                      ),
                      if (_visionResult!.filteredOutCount > 0) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${_visionResult!.filteredOutCount} kandidat <35% disaring oleh confidence filter.',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.tips_and_updates_outlined,
                            color: AppTheme.accent, size: 18),
                        SizedBox(width: 8),
                        Text(
                          'Tips foto yang jelas',
                          style: TextStyle(
                            color: AppTheme.text,
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 8),
                    Text(
                      '• Gunakan cahaya terang/alami, hindari flash terlalu dekat.\n'
                      '• Ambil jarak 15–20 cm agar tekstur ruam terlihat fokus.\n'
                      '• Lengkapi area tubuh & durasi di bawah agar analisis lebih akurat.',
                      style: TextStyle(
                          color: AppTheme.muted, fontSize: 12.5, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Informasi tambahan',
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
                onPressed: () {
                  HapticFeedback.selectionClick();
                  _goNext(context);
                },
                child: const Text('Lanjut'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════ SCREEN 4: KUESIONER ══════════════════════════════
class QuestionnaireScreen extends StatefulWidget {
  final List<String> symptoms;
  final File? image;
  final String? photoNote;
  final List<VisionPrediction>? visionPredictions;
  const QuestionnaireScreen({
    super.key,
    required this.symptoms,
    this.image,
    this.photoNote,
    this.visionPredictions,
  });

  @override
  State<QuestionnaireScreen> createState() => _QuestionnaireScreenState();
}

class _QuestionnaireScreenState extends State<QuestionnaireScreen> {
  final _ageCtrl = TextEditingController();
  String _gender = 'Laki-laki';
  String _history = 'no';
  String? _skinType;
  final _historyCtrl = TextEditingController();
  final Set<String> _triggers = {};
  bool _loading = false;
  String? _error;

  static const _triggerOptions = [
    'Makanan', 'Skincare', 'Debu', 'Cuaca', 'Obat-obatan', 'Lainnya'
  ];

  @override
  void initState() {
    super.initState();
    _prefillFromProfile();
  }

  Future<void> _prefillFromProfile() async {
    final raw = await LocalDb.getMeta('user_profile');
    if (raw == null || raw.isEmpty) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        final age = (map['age'] ?? '').toString().trim();
        if (age.isNotEmpty) _ageCtrl.text = age;
        final g = (map['gender'] ?? '').toString();
        if (g == 'Laki-laki' || g == 'Perempuan') _gender = g;
        final h = (map['history'] ?? '').toString();
        if (h == 'yes' || h == 'no') _history = h;
        final s = (map['skin_type'] ?? '').toString().trim();
        if (s.isNotEmpty) _skinType = s;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _ageCtrl.dispose();
    _historyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    HapticFeedback.lightImpact();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      String? photoNote = widget.photoNote;
      if (_skinType != null && _skinType!.isNotEmpty) {
        final skinNote = 'Tipe kulit: $_skinType';
        photoNote = photoNote == null || photoNote.isEmpty
            ? skinNote
            : '$photoNote. $skinNote';
      }
      if (widget.image != null) {
        final autoNote = await BackofficeAi.photoNoteFromImage(widget.image!);
        photoNote = photoNote == null || photoNote.isEmpty
            ? autoNote
            : '$photoNote. $autoNote';
      }
      final historyText = _history == 'yes'
          ? 'Ya — ${_historyCtrl.text}'
          : 'Tidak ada';
      final result = await BackofficeAi.identify(
        symptoms:
            widget.symptoms.isEmpty ? ['tidak disebutkan'] : widget.symptoms,
        age: int.tryParse(_ageCtrl.text) ?? 25,
        gender: _gender,
        allergyHistory: historyText,
        triggers: _triggers.isEmpty ? ['tidak disebutkan'] : _triggers.toList(),
        photoNote: photoNote,
        visionPredictions: widget.visionPredictions,
      );
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
            builder: (_) => ResultScreen(
                result: result,
                symptoms: widget.symptoms,
                triggers: _triggers.toList(),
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
    Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const AnimatedItalicHeader(title: 'Kuesioner Singkat')),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepProgress(step: 4),
              const SizedBox(height: 20),
              Text('Mari isi beberapa pertanyaan lagi',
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
                      Text('Informasi Pribadi',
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
                      Text('Riwayat Alergi',
                          style: TextStyle(
                              color: AppTheme.text,
                              fontWeight: FontWeight.w600)),
                      Row(children: [
                        Expanded(
                          child: RadioListTile(
                            value: 'no',
                            groupValue: _history,
                            onChanged: (v) => setState(() => _history = v!),
                            title: Text('Tidak ada',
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
                            title: Text('Ada',
                                style: TextStyle(
                                    color: AppTheme.text, fontSize: 14)),
                            activeColor: AppTheme.accent,
                          ),
                        ),
                      ]),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: _history == 'yes'
                            ? Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: TextField(
                                  controller: _historyCtrl,
                                  decoration: const InputDecoration(
                                      hintText:
                                          'Alergi apa? (cth: seafood, debu, obat)'),
                                ),
                              )
                            : const SizedBox.shrink(),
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
                      Text('Pemicu yang Dicurigai',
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
                                        ? AppTheme.onAccent
                                        : AppTheme.text)),
                            selected: sel,
                            selectedColor: AppTheme.accent,
                            backgroundColor: AppTheme.surface2,
                            checkmarkColor: AppTheme.onAccent,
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
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.danger.withOpacity(.10),
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: AppTheme.danger.withOpacity(.45)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline,
                          color: AppTheme.danger, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Gagal memproses identifikasi. Periksa data atau coba lagi.',
                          style: TextStyle(
                              color: AppTheme.text, fontSize: 12.5),
                        ),
                      ),
                      TextButton(
                        onPressed: _loading ? null : _submit,
                        child: Text('Coba lagi',
                            style: TextStyle(color: AppTheme.accent)),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _loading
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        _submit();
                      },
                child: _loading
                    ? const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IosActivitySpinner(size: 18, color: Colors.white),
                          SizedBox(width: 10),
                          Text('Menganalisis gejala...'),
                        ],
                      )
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
class ResultScreen extends StatefulWidget {
  final IdentificationResult result;
  final String disclaimer;
  final List<String> symptoms;
  final List<String> triggers;
  const ResultScreen({
    super.key,
    required this.result,
    required this.disclaimer,
    this.symptoms = const [],
    this.triggers = const [],
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  bool _saved = false;
  bool _aiValidating = false;
  bool _aiValidated = false;
  String? _aiSummary;

  IdentificationResult get result => widget.result;
  String get disclaimer => widget.disclaimer;

  Future<void> _runAiValidation() async {
    if (_aiValidating || _aiValidated) return;
    setState(() => _aiValidating = true);
    try {
      final top = result.results.isNotEmpty ? result.results.first : null;
      final othersText = result.results
          .skip(1)
          .map((e) => '${e.label} (${e.probability}%): ${e.reason}')
          .join('; ');
      final prompt =
          'Validasi hasil skrining AlergiQ berikut dan rangkum dengan singkat tanpa simbol Markdown:\n'
          'Kondisi utama: ${top?.label ?? '-'} (${top?.probability ?? 0}%) - ${top?.reason ?? ''}\n'
          'Tingkat keparahan: ${result.severity}\n'
          'Kemungkinan lain: $othersText\n'
          'Saran awal: ${result.advice}\n\n'
          'Tugasmu: 1) Cek apakah ringkasan sudah tepat atau ada yang perlu diluruskan, 2) Jelaskan singkat kenapa kondisi ini paling mungkin, 3) Berikan ringkasan tindakan paling penting.';
      final res = await RagService().ask(prompt);
      if (!mounted) return;
      setState(() {
        _aiSummary = res.answer;
        _aiValidated = true;
        _aiValidating = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _aiValidating = false);
    }
  }

  void _showOtherDetail(AllergyProb r, int rank) {
    final pColor = _probColor(r.probability);
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: pColor.withOpacity(.14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    'Kemungkinan #$rank · ${r.probability}%',
                    style: TextStyle(
                      color: pColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              r.label,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Kenapa kemungkinan ini muncul?',
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              r.reason.isNotEmpty
                  ? r.reason
                  : 'Beberapa gejala dan pemicu yang kamu pilih memiliki kecocokan parsial dengan pola kondisi ini.',
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (result.advice.contains('⚠️')) {
      HapticFeedback.heavyImpact();
    }
  }

  Color _probColor(int p) => p >= 70
      ? AppTheme.accent
      : (p >= 40 ? AppTheme.accentDeep : AppTheme.muted);

  Color _severityColor(String sev) => switch (sev.toLowerCase()) {
        'berat' => AppTheme.danger,
        'sedang' => AppTheme.warning,
        _ => AppTheme.success,
      };

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final top = result.results.isNotEmpty ? result.results.first : null;
    final others = result.results.length > 1
        ? result.results.sublist(1)
        : <AllergyProb>[];
    final adviceLines = result.advice
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final redFlagLines =
        adviceLines.where((l) => l.startsWith('⚠️')).toList();
    final normalAdviceLines =
        adviceLines.where((l) => !l.startsWith('⚠️')).toList();
    final sevColor = _severityColor(result.severity);

    return Scaffold(
      appBar: AppBar(title: const AnimatedItalicHeader(title: 'Hasil Identifikasi')),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StepProgress(step: 5),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ringkasan Skrining',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: AppTheme.text,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: (_aiValidated || _aiValidating) ? null : _runAiValidation,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: _aiValidated
                            ? AppTheme.success.withOpacity(.14)
                            : AppTheme.accent.withOpacity(.14),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: _aiValidated
                              ? AppTheme.success.withOpacity(.45)
                              : AppTheme.accent.withOpacity(.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _aiValidated
                                ? Icons.verified_rounded
                                : Icons.auto_awesome_rounded,
                            size: 12,
                            color: _aiValidated
                                ? AppTheme.success
                                : AppTheme.accent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _aiValidated
                                ? 'Validated by AI'
                                : (_aiValidating ? 'Validating...' : 'Ask AI'),
                            style: TextStyle(
                              color: _aiValidated
                                  ? AppTheme.success
                                  : AppTheme.accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: sevColor.withOpacity(.14),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: sevColor.withOpacity(.45)),
                    ),
                    child: Text(
                      'Tingkat: ${result.severity[0].toUpperCase()}${result.severity.substring(1)}',
                      style: TextStyle(
                        color: sevColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Hero card (clean 1px hairline border + TapScale + Hero transition)
              Builder(builder: (context) {
                final topTypeId = switch (top?.type) {
                  'kontak' => 'kontak',
                  'makanan' => 'makanan',
                  'debu' => 'debu',
                  'obat' => 'obat',
                  _ => '',
                };
                return TapScale(
                  onTap: topTypeId.isEmpty
                      ? null
                      : () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    AllergyDetailScreen(typeId: topTypeId)),
                          ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(18),
                      border:
                          Border.all(color: AppTheme.accent.withOpacity(.45)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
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
                                    if (top != null) ...[
                                      Hero(
                                        tag: 'allergy_$topTypeId',
                                        child: Material(
                                          color: Colors.transparent,
                                          child: Text(
                                            top.label,
                                            style: TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w800,
                                              height: 1.2,
                                              color: AppTheme.text,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '${top.probability}%',
                                        style: TextStyle(
                                          fontSize: 34,
                                          fontWeight: FontWeight.w900,
                                          color: _probColor(top.probability),
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              const RepaintBoundary(
                                child: CatMascot(size: 76, withMagnifier: false),
                              ),
                            ],
                          ),
                          if (top != null) ...[
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(
                                    begin: 0.0,
                                    end: (top.probability / 100).clamp(0.0, 1.0)),
                                duration: const Duration(milliseconds: 400),
                                curve: Curves.easeOutCubic,
                                builder: (_, val, __) => LinearProgressIndicator(
                                  value: val,
                                  minHeight: 6,
                                  backgroundColor: AppTheme.surface2,
                                  color: _probColor(top.probability),
                                ),
                              ),
                            ),
                            if (top.reason.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                top.reason,
                                style: TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12.5,
                                  height: 1.45,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  'Lihat panduan lengkap',
                                  style: TextStyle(
                                    color: AppTheme.accent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(Icons.chevron_right,
                                    color: AppTheme.accent, size: 16),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 20),

              // Kemungkinan Lain
              if (_aiSummary != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 18),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withOpacity(.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.success.withOpacity(.32)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.verified_rounded,
                              size: 16, color: AppTheme.success),
                          const SizedBox(width: 6),
                          Text(
                            'Ringkasan & Validasi AI',
                            style: TextStyle(
                              color: AppTheme.success,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _aiSummary!,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 13.5,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (others.isNotEmpty) ...[
                Text(
                  'Kemungkinan Lain',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 10),
                ...others.asMap().entries.map((entry) {
                  final rank = entry.key + 2;
                  final r = entry.value;
                  final pColor = _probColor(r.probability);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: AppTheme.surface2.withOpacity(.9)),
                    ),
                    child: ListTile(
                      onTap: () => _showOtherDetail(r, rank),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 4),
                      leading: Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: pColor.withOpacity(.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '#$rank',
                          style: TextStyle(
                            color: pColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      title: Text(
                        r.label,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: r.reason.isNotEmpty
                          ? Text(
                              r.reason,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.muted,
                                fontSize: 11.5,
                              ),
                            )
                          : null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: pColor.withOpacity(.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${r.probability}%',
                              style: TextStyle(
                                color: pColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.chevron_right,
                              color: AppTheme.muted, size: 18),
                        ],
                      ),
                    ),
                  );
                }),
              ],

              // Peringatan Darurat (hanya tampil jika benar-benar ada Red Flag)
              if (redFlagLines.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.danger.withOpacity(.08),
                    border:
                        Border.all(color: AppTheme.danger.withOpacity(.45)),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.emergency_outlined,
                            color: AppTheme.danger, size: 18),
                        SizedBox(width: 8),
                        Text(
                          'Peringatan Darurat (IGD)',
                          style: TextStyle(
                            color: AppTheme.danger,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      ...redFlagLines.map((line) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              line,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 12.5,
                                height: 1.45,
                              ),
                            ),
                          )),
                    ],
                  ),
                ),
              ],

              // Saran Penanganan
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  border: Border.all(color: AppTheme.accent.withOpacity(.3)),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(Icons.lightbulb_outline,
                          color: AppTheme.accent, size: 18),
                      SizedBox(width: 8),
                      Text(
                        'Saran Penanganan',
                        style: TextStyle(
                          color: AppTheme.text,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    ...normalAdviceLines.map((line) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            line,
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 13,
                              height: 1.5,
                            ),
                          ),
                        )),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(disclaimer,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: AppTheme.muted, fontSize: 11, height: 1.4)),
              const SizedBox(height: 20),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saved
                        ? null
                        : () async {
                            HapticFeedback.mediumImpact();
                            await LocalDb.saveResult(
                              symptoms: widget.symptoms,
                              triggers: widget.triggers,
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
                            if (mounted) {
                              setState(() => _saved = true);
                              showAlergiQPopup(
                                context,
                                title: 'Tersimpan ke Riwayat',
                                message:
                                    'Hasil skrining kamu berhasil disimpan ke tab Riwayat.',
                              );
                            }
                          },
                    icon: Icon(
                        _saved ? Icons.check_circle_outline : Icons.download_outlined,
                        size: 18),
                    label: Text(_saved ? 'Tersimpan ✓' : 'Simpan Hasil'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      Navigator.popUntil(context, (r) => r.isFirst);
                    },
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

class _AnimatedNavIcon extends StatefulWidget {
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final int tapTick;

  const _AnimatedNavIcon({
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.tapTick,
  });

  @override
  State<_AnimatedNavIcon> createState() => _AnimatedNavIconState();
}

class _AnimatedNavIconState extends State<_AnimatedNavIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.80), weight: 20),
    TweenSequenceItem(tween: Tween(begin: 0.80, end: 1.22), weight: 45),
    TweenSequenceItem(tween: Tween(begin: 1.22, end: 1.0), weight: 35),
  ]).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));

  late final Animation<double> _tilt = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: -0.09), weight: 25),
    TweenSequenceItem(tween: Tween(begin: -0.09, end: 0.06), weight: 45),
    TweenSequenceItem(tween: Tween(begin: 0.06, end: 0.0), weight: 30),
  ]).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));

  @override
  void didUpdateWidget(covariant _AnimatedNavIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tapTick != oldWidget.tapTick ||
        (widget.selected && !oldWidget.selected)) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) => Transform.rotate(
        angle: _tilt.value,
        child: Transform.scale(
          scale: _scale.value,
          child: child,
        ),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        transitionBuilder: (child, anim) =>
            ScaleTransition(scale: anim, child: child),
        child: Icon(
          widget.selected ? widget.selectedIcon : widget.icon,
          key: ValueKey('${widget.selected}_${widget.selectedIcon.codePoint}'),
          size: 22,
          color: widget.selected ? AppTheme.accent : AppTheme.muted,
        ),
      ),
    );
  }
}

class _AnimatedThemeToggle extends StatefulWidget {
  final bool isDark;
  final int tapTick;

  const _AnimatedThemeToggle({required this.isDark, required this.tapTick});

  @override
  State<_AnimatedThemeToggle> createState() => _AnimatedThemeToggleState();
}

class _AnimatedThemeToggleState extends State<_AnimatedThemeToggle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.78), weight: 25),
    TweenSequenceItem(tween: Tween(begin: 0.78, end: 1.18), weight: 45),
    TweenSequenceItem(tween: Tween(begin: 1.18, end: 1.0), weight: 30),
  ]).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));

  @override
  void didUpdateWidget(covariant _AnimatedThemeToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tapTick != oldWidget.tapTick) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        transitionBuilder: (child, anim) => RotationTransition(
          turns: Tween(begin: 0.75, end: 1.0).animate(anim),
          child: ScaleTransition(scale: anim, child: child),
        ),
        child: Icon(
          widget.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          key: ValueKey(widget.isDark),
          size: 22,
          color: AppTheme.accent,
        ),
      ),
    );
  }
}
