import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'cat_mascot.dart';
import 'local_db.dart';
import 'rag_service.dart';
import 'theme.dart';

/// Chatbot "Tanya AlergiQ" — Hybrid AI Online + Offline Local Dataset KB.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _Msg {
  final bool user;
  final String text;
  final List<String> sources;
  final String? engine; // 'ai' | 'dataset'
  _Msg({
    required this.user,
    required this.text,
    this.sources = const [],
    this.engine,
  });
}

class _StarterItem {
  final IconData icon;
  final String text;
  final String prompt;
  final String? answer;
  const _StarterItem(this.icon, this.text, [String? prompt, this.answer])
      : prompt = prompt ?? text;
}

class _ChatScreenState extends State<ChatScreen>
    with SingleTickerProviderStateMixin {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _rag = RagService();

  final List<_Msg> _msgs = [];
  bool _loading = false;
  bool _aiOnline = false;
  late final AnimationController _mascotAnim;

  static const List<_StarterItem> _defaultPrompts = [
    _StarterItem(
      Icons.warning_amber_rounded,
      'Apa tanda bahaya alergi berat?',
    ),
    _StarterItem(
      Icons.restaurant_outlined,
      'Beda alergi makanan dan intoleransi?',
    ),
    _StarterItem(
      Icons.healing_outlined,
      'Pertolongan pertama saat biduran?',
    ),
    _StarterItem(
      Icons.spa_outlined,
      'Bahan skincare apa yang sering memicu iritasi?',
    ),
  ];

  List<_StarterItem> _starterPrompts = List.of(_defaultPrompts);

  @override
  void initState() {
    super.initState();
    _mascotAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    _loadHistory();
    _loadFaq();
    _checkAiOnline();
  }

  Future<void> _checkAiOnline() async {
    try {
      final resp = await http
          .get(Uri.parse(
              'https://alergiq-backoffice.vercel.app/api/sheets-live?_cb=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body);
      final sheets = data is Map ? data['sheets'] : null;
      final apiTab = sheets is Map ? sheets['8_API_Keys'] : null;
      final rows = apiTab is Map ? apiTab['rows'] : null;
      final active = rows is List &&
          rows.any((r) =>
              r is List &&
              r.length > 6 &&
              r[5].toString().trim().isNotEmpty &&
              r[6].toString().trim().toLowerCase() == 'active');
      if (!mounted) return;
      setState(() => _aiOnline = active);
      if (active) {
        _mascotAnim.repeat(reverse: true);
      } else {
        _mascotAnim.stop();
      }
    } catch (_) {}
  }

  Future<void> _loadFaq() async {
    try {
      final resp = await http
          .get(Uri.parse(
              'https://alergiq-backoffice.vercel.app/api/faq?_cb=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body);
      final items = data is Map ? data['items'] : null;
      if (items is! List || items.isEmpty) return;
      const icons = [
        Icons.auto_awesome_outlined,
        Icons.spa_outlined,
        Icons.healing_outlined,
        Icons.warning_amber_rounded,
        Icons.restaurant_outlined,
      ];
      final loaded = <_StarterItem>[];
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        if (it is Map) {
          final label = (it['label'] ?? '').toString().trim();
          final prompt = (it['prompt'] ?? label).toString().trim();
          final answer = (it['answer'] ?? '').toString().trim();
          if (label.isNotEmpty) {
            loaded.add(_StarterItem(
              icons[i % icons.length],
              label,
              prompt,
              answer.isNotEmpty ? answer : null,
            ));
          }
        }
      }
      if (loaded.isNotEmpty && mounted) {
        setState(() => _starterPrompts = loaded);
      }
    } catch (_) {}
  }

  Future<void> _loadHistory() async {
    try {
      final rows = await LocalDb.listChatMessages(limit: 100);
      if (!mounted || rows.isEmpty) return;
      setState(() {
        _msgs
          ..clear()
          ..addAll(rows.map((r) {
            final isUser = (r['role'] as String?) == 'user';
            return _Msg(
              user: isUser,
              text: (r['text'] as String?) ?? '',
              engine: isUser ? null : 'dataset',
            );
          }));
      });
      _scrollDown();
    } catch (_) {}
  }

  Future<void> _clearHistory() async {
    HapticFeedback.lightImpact();
    await LocalDb.clearChatMessages();
    if (!mounted) return;
    setState(() => _msgs.clear());
  }

  @override
  void dispose() {
    _mascotAnim.dispose();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final q = (preset ?? _ctrl.text).trim();
    if (q.isEmpty || _loading) return;
    HapticFeedback.selectionClick();
    if (preset == null) _ctrl.clear();
    setState(() {
      _msgs.add(_Msg(user: true, text: q));
      _loading = true;
    });
    LocalDb.saveChatMessage('user', q);
    _scrollDown();
    try {
      final ans = await _rag.ask(q, forceOffline: !_aiOnline);
      LocalDb.saveChatMessage('assistant', ans.answer);
      if (!mounted) return;
      setState(() {
        _msgs.add(_Msg(
          user: false,
          text: ans.answer,
          engine: ans.engine,
          sources:
              ans.sources.map((s) => '${s['type']} / ${s['section']}').toList(),
        ));
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _msgs.add(_Msg(
          user: false,
          text: 'Maaf, gagal memproses pertanyaan. Coba lagi sebentar ya.',
          engine: 'dataset',
        ));
      });
    } finally {
      if (mounted) setState(() => _loading = false);
      _scrollDown();
    }
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Widget _buildWelcomeState() {
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 20),
      child: Column(
        children: [
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: AnimatedBuilder(
              animation: _mascotAnim,
              builder: (_, child) {
                if (!_aiOnline) return child!;
                final t = Curves.easeInOutSine.transform(_mascotAnim.value);
                final dy = (t - 0.5) * -10.0;
                final scale = 0.98 + t * 0.06;
                final angle = (t - 0.5) * 0.08;
                return Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.rotate(
                    angle: angle,
                    child: Transform.scale(scale: scale, child: child),
                  ),
                );
              },
              child: const CatMascot(size: 76),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Ada yang ingin ditanyakan?',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Text(
              'Tanya gejala kulit, makanan pemicu, atau bahan skincare — dijawab cepat dari AI & Dataset Lokal.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 24),
          ...List.generate(_starterPrompts.length, (i) {
            final item = _starterPrompts[i];
            return Padding(
              padding: EdgeInsets.only(
                  bottom: i == _starterPrompts.length - 1 ? 0 : 12),
              child: TapScale(
                onTap: () => _handleStarterTap(item),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppTheme.accent.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          item.icon,
                          size: 18,
                          color: AppTheme.accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          item.text,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 13,
                        color: AppTheme.muted,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildFormattedBody(String text, bool isUser) {
    if (isUser) {
      return Text(
        text,
        style: TextStyle(
          color: AppTheme.text,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          height: 1.5,
        ),
      );
    }

    const kvPrefixes = [
      'Penanganan awal:',
      'Ke dokter jika:',
      'Alias di label:',
      'Alternatif aman:',
      'Tindakan segera:',
      'Gejala:',
    ];

    final lines = text.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(lines.length, (idx) {
        final raw = lines[idx];
        final line = raw.trim();
        if (line.isEmpty) {
          return const SizedBox(height: 10);
        }
        if (line.startsWith('• ')) {
          return Padding(
            padding: EdgeInsets.only(top: idx == 0 ? 0 : 4, bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.accent,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    line.substring(2).trim(),
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        if (line.startsWith('⚠️')) {
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.danger.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.danger.withOpacity(0.28)),
            ),
            child: Text(
              line,
              style: TextStyle(
                color: AppTheme.danger,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
          );
        }
        for (final prefix in kvPrefixes) {
          if (line.startsWith(prefix)) {
            final rest = line.substring(prefix.length).trim();
            return Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$prefix ',
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: 1.55,
                      ),
                    ),
                    TextSpan(
                      text: rest,
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w400,
                        height: 1.55,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
        }
        return Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            line,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 13.8,
              height: 1.6,
              letterSpacing: 0.05,
            ),
          ),
        );
      }),
    );
  }

  Widget _buildMessageList(double screenW) {
    return ListView.builder(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      itemCount: _msgs.length + (_loading ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == _msgs.length) {
          return const Align(
            alignment: Alignment.centerLeft,
            child: _TypingBubble(),
          );
        }
        final m = _msgs[i];
        final maxW =
            (m.user ? screenW * 0.78 : screenW * 0.88).clamp(220.0, 560.0);
        return Align(
          alignment: m.user ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            constraints: BoxConstraints(maxWidth: maxW),
            decoration: BoxDecoration(
              color: m.user ? AppTheme.bubble : AppTheme.surface,
              border: Border.all(
                color: m.user
                    ? AppTheme.accent.withOpacity(.28)
                    : AppTheme.borderSubtle,
              ),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(m.user ? 18 : 4),
                bottomRight: Radius.circular(m.user ? 4 : 18),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildFormattedBody(m.text, m.user),
                if (!m.user && m.engine != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: AppTheme.borderSubtle),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              m.engine == 'ai'
                                  ? Icons.auto_awesome
                                  : Icons.menu_book_outlined,
                              size: 13,
                              color: m.engine == 'ai'
                                  ? AppTheme.accent
                                  : AppTheme.success,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                m.engine == 'ai'
                                    ? 'Dijawab oleh AI Online'
                                    : 'Sumber: Dataset Lokal AlergiQ',
                                style: TextStyle(
                                  color: m.engine == 'ai'
                                      ? AppTheme.accent
                                      : AppTheme.success,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (m.sources.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            m.sources.join(' · '),
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 11,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleStarterTap(_StarterItem item) async {
    if (item.answer != null && item.answer!.isNotEmpty) {
      HapticFeedback.lightImpact();
      setState(() {
        _msgs.add(_Msg(user: true, text: item.prompt));
        _msgs.add(_Msg(
          user: false,
          text: item.answer!,
          sources: const ['FAQ Instan Backoffice'],
          engine: 'dataset',
        ));
      });
      LocalDb.saveChatMessage('user', item.prompt);
      LocalDb.saveChatMessage('assistant', item.answer!);
      _scrollDown();
      return;
    }
    await _send(item.prompt);
  }

  Widget _buildComposer(double bottomPad) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_msgs.isNotEmpty && _starterPrompts.isNotEmpty && !_loading)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _starterPrompts.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final item = _starterPrompts[i];
                    return GestureDetector(
                      onTap: () => _handleStarterTap(item),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AppTheme.accent.withOpacity(0.35),
                          ),
                        ),
                        child: Text(
                          item.text,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(26),
          border: Border.all(color: AppTheme.borderSubtle),
          boxShadow: [
            BoxShadow(
              color: AppTheme.floatingShadow,
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                style: TextStyle(color: AppTheme.text, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Tanya soal alergi...',
                  hintStyle: TextStyle(color: AppTheme.muted, fontSize: 14),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _loading ? null : () => _send(),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _loading
                      ? AppTheme.accent.withOpacity(0.35)
                      : AppTheme.accent,
                ),
                child: Icon(
                  Icons.arrow_upward_rounded,
                  color: AppTheme.onAccent,
                  size: 20,
                ),
              ),
            ),
          ],
        ),
      ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final kbOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final bottomPad =
        kbOpen ? 12.0 : MediaQuery.paddingOf(context).bottom + 18.0;

    return Scaffold(
      appBar: AppBar(
        title: const AnimatedItalicHeader(title: 'Tanya AlergiQ'),
        actions: [
          if (_msgs.isNotEmpty)
            IconButton(
              icon: Icon(Icons.delete_sweep_outlined,
                  color: AppTheme.muted),
              tooltip: 'Bersihkan chat',
              onPressed: _clearHistory,
            ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: _msgs.isEmpty && !_loading
                  ? _buildWelcomeState()
                  : _buildMessageList(screenW),
            ),
            _buildComposer(bottomPad),
          ],
        ),
      ),
    );
  }
}

class _TypingBubble extends StatefulWidget {
  const _TypingBubble();

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border.all(color: AppTheme.borderSubtle),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(18),
          topRight: Radius.circular(18),
          bottomLeft: Radius.circular(4),
          bottomRight: Radius.circular(18),
        ),
      ),
      child: AnimatedBuilder(
        animation: _anim,
        builder: (_, __) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(3, (index) {
              final phase = (_anim.value * 3 - index) % 3;
              final active = phase >= 0 && phase < 1;
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active
                      ? AppTheme.accent
                      : AppTheme.muted.withOpacity(.4),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
