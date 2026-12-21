import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'backoffice_ai.dart';
import 'cat_mascot.dart';
import 'chat_controller.dart';
import 'chat_history.dart';
import 'chat_store.dart';
import 'data_loader.dart';
import 'dot_ui.dart';
import 'native_ui.dart';
import 'rag_service.dart';
import 'theme.dart';

/// Chatbot "Tanya AlergiQ" — Hybrid AI Online + Offline Local Dataset KB.
class ChatScreen extends StatefulWidget {
  const ChatScreen(
      {super.key,
      required this.chats,
      required this.onHistory,
      this.active = true});
  final bool active;
  final ChatController chats;
  final VoidCallback onHistory;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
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
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _rag = RagService();

  List<ChatMessage> get _msgs => widget.chats.messages;
  bool get _loading => widget.chats.waiting;
  int? _shownId;
  int _shownCount = 0;
  bool _aiOnline = false;
  bool _showScrollToBottom = false;
  late final AnimationController _mascotAnim;

  int _followUpMsgIndex = -1;
  bool _followUpDismissed = false;
  final Map<int, String> _selectedFollowUps = {};
  final Map<int, TextEditingController> _otherFollowUpCtrls = {};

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
    _scroll.addListener(_onScroll);
    widget.chats.addListener(_onConversation);
    _shownId = widget.chats.id;
    _shownCount = _msgs.length;
    if (_msgs.isNotEmpty) _scrollDown(immediate: true);
    _restore();
    WidgetsBinding.instance.addObserver(this);
    _refreshChat();
  }

  @override
  void didUpdateWidget(ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _refreshChat();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.active) _refreshChat();
  }

  bool _syncing = false;
  Future<void> _refreshChat() async {
    if (_syncing || !widget.active) return;
    _syncing = true;
    try {
      await Future.wait([_loadFaq(), _checkAiOnline(), AllergenData.load()]);
    } catch (_) {
      // Retain existing prompts and local data during network failures.
    } finally {
      _syncing = false;
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final distFromBottom =
        _scroll.position.maxScrollExtent - _scroll.position.pixels;
    final shouldShow = distFromBottom > 140;
    if (shouldShow != _showScrollToBottom && mounted) {
      setState(() => _showScrollToBottom = shouldShow);
    }
  }

  Future<void> _checkAiOnline() async {
    final active = await BackofficeAi.isAiReady();
    if (!mounted) return;
    setState(() => _aiOnline = active);
    if (active) {
      _mascotAnim.repeat(reverse: true);
    } else {
      _mascotAnim.stop();
    }
  }

  Future<void> _loadFaq() async {
    try {
      final resp = await http
          .get(Uri.parse(
              '${BackofficeAi.baseUrl}/api/faq?_cb=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      final items = data is Map && data['ok'] == true ? data['items'] : null;
      if (items is! List) return;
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
              prompt.isEmpty ? label : prompt,
              answer.isNotEmpty ? answer : null,
            ));
          }
        }
      }
      if (loaded.length == items.length && mounted) {
        setState(() => _starterPrompts = loaded);
      }
    } catch (_) {}
  }

  Future<void> _restore() async {
    try {
      await widget.chats.restore();
    } catch (_) {
      if (mounted) showFloatingToast(context, 'Riwayat belum bisa dimuat');
    }
  }

  void _onConversation() {
    final switched = _shownId != widget.chats.id;
    final changed = _shownCount != _msgs.length;
    if (switched) {
      _shownId = widget.chats.id;
      _ctrl.clear();
      _resetFollowUpState();
      _showScrollToBottom = false;
    }
    _shownCount = _msgs.length;
    setState(() {});
    if ((switched || changed) && _msgs.isNotEmpty) {
      _scrollDown(immediate: switched);
    }
  }

  void _startChat() {
    FocusScope.of(context).unfocus();
    AppHaptics.selection();
    _ctrl.clear();
    widget.chats.open(null);
    _refreshChat();
  }

  void _clearHistory() {
    final id = widget.chats.id;
    if (id != null) confirmChatDelete(context, widget.chats, id);
  }

  void _resetFollowUpState() {
    _followUpMsgIndex = -1;
    _followUpDismissed = false;
    _selectedFollowUps.clear();
    for (final c in _otherFollowUpCtrls.values) {
      c.dispose();
    }
    _otherFollowUpCtrls.clear();
  }

  @override
  void dispose() {
    widget.chats.removeListener(_onConversation);
    _scroll.removeListener(_onScroll);
    WidgetsBinding.instance.removeObserver(this);
    _mascotAnim.dispose();
    _ctrl.dispose();
    _scroll.dispose();
    for (final c in _otherFollowUpCtrls.values) {
      c.dispose();
    }
    _otherFollowUpCtrls.clear();
    super.dispose();
  }

  Future<void> _send([String? preset, String? instantAnswer]) async {
    final q = (preset ?? _ctrl.text).trim();
    if (q.isEmpty || !widget.chats.canSend) return;
    AppHaptics.light();
    final offline = !_aiOnline;
    final history = offline || (instantAnswer?.isNotEmpty ?? false)
        ? null
        : widget.chats.recentHistory;
    if (preset == null) _ctrl.clear();
    _resetFollowUpState();
    try {
      await widget.chats.send(q, () async {
        if (instantAnswer != null && instantAnswer.isNotEmpty) {
          return ChatMessage(
            user: false,
            text: instantAnswer,
            sources: const [ChatSource(title: 'FAQ Instan Backoffice')],
            engine: 'faq',
            animate: true,
          );
        }
        final ans = await _rag.ask(q, forceOffline: offline, history: history);
        final parsedSources = ans.sources.map((s) {
          final type = (s['type'] ?? '').toString().trim();
          final section = (s['section'] ?? '').toString().trim();
          final title = (s['title'] ?? '').toString().trim();
          final url = (s['url'] ?? '').toString().trim();
          final label = title.isNotEmpty
              ? title
              : [type, section].where((e) => e.isNotEmpty).join(' / ');
          final sub =
              title.isNotEmpty && (type.isNotEmpty || section.isNotEmpty)
                  ? [type, section].where((e) => e.isNotEmpty).join(' · ')
                  : null;
          return ChatSource(
            title: label.isNotEmpty ? label : 'Dataset Lokal AlergiQ',
            url: url.isNotEmpty ? url : null,
            subtitle: sub,
          );
        }).toList();
        return ChatMessage(
          user: false,
          text: ans.answer,
          engine: ans.engine,
          sources: parsedSources,
          animate: true,
        );
      });
    } catch (_) {
      if (mounted) showFloatingToast(context, 'Pesan belum bisa disimpan');
    }
  }

  void _scrollDown({bool immediate = false, int retries = 3}) {
    final id = widget.chats.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.chats.id == id && _scroll.hasClients) {
        if (immediate) {
          // ListView memperkirakan tinggi pesan yang belum selesai dirender.
          if (_scroll.position.extentAfter > 1) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
            if (retries > 0) _scrollDown(immediate: true, retries: retries - 1);
          }
          return;
        }
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Widget _buildWelcomeState(double topInset) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(18, topInset + 20, 18, 12),
      child: Column(
        children: [
          Text(
            'Ada yang ingin ditanyakan?',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Text(
              'Tanya gejala kulit, makanan pemicu, atau bahan skincare — dijawab cepat dari AI & Dataset Lokal.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 16),
          ...List.generate(_starterPrompts.length, (i) {
            final item = _starterPrompts[i];
            return Padding(
              padding: EdgeInsets.only(
                  bottom: i == _starterPrompts.length - 1 ? 0 : 8),
              child: TapScale(
                onTap: () => _handleStarterTap(item),
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppTheme.surface2,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          item.icon,
                          size: 15,
                          color: AppTheme.accent,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          item.text,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 11,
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

  Widget _buildFormattedBody(ChatMessage msg, int msgIdx) {
    if (msg.user) {
      return Text(
        msg.text,
        style: TextStyle(
          color: AppTheme.onBrand,
          fontSize: 14,
          fontWeight: FontWeight.w400,
          height: 1.35,
        ),
      );
    }

    return _TypewriterRichAnswer(
      key: ValueKey('ans_${widget.chats.id}_$msgIdx'),
      text: msg.text,
      animate: msg.animate,
    );
  }

  void _showMessageContextMenu(ChatMessage msg) {
    AppHaptics.medium();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final bottomInset = MediaQuery.paddingOf(sheetCtx).bottom;
        return Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: AppTheme.borderSubtle),
          ),
          padding: EdgeInsets.fromLTRB(16, 10, 16, bottomInset + 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.muted.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 12),
              TactilePress(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: msg.text));
                  Navigator.of(sheetCtx).pop();
                  if (!mounted) return;
                  showFloatingToast(context, 'Teks disalin ke clipboard');
                },
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(
                    color: AppTheme.bg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.copy_rounded,
                        size: 18,
                        color: AppTheme.accent,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Salin teks',
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<String> _extractBulletQuestions(String text) {
    final questions = <String>[];
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final bulletRe = RegExp(r'^(?:•|-|\*|\d+[.)])\s+(.+\?)\s*$');
    for (final raw in lines) {
      final line = raw.trim();
      final match = bulletRe.firstMatch(line);
      if (match != null) {
        final q = match.group(1)!.replaceAll(RegExp(r'\*\*|__|`'), '').trim();
        if (q.isNotEmpty) {
          questions.add(q);
        }
      }
    }
    return questions.take(3).toList();
  }

  List<String> _choicesForQuestion(String question) {
    final lower = question.toLowerCase();

    // Extract explicit parenthetical options like "(wajah, tangan, atau badan)"
    final parenMatch = RegExp(r'\(([^)]{4,60})\)').firstMatch(question);
    if (parenMatch != null) {
      final rawOpts = parenMatch
          .group(1)!
          .replaceFirst(
              RegExp(r'^(?:misal(?:nya)?|seperti|contoh)\s*:?\s*',
                  caseSensitive: false),
              '')
          .split(RegExp(r',|\s+atau\s+|/'))
          .map((e) => e.trim())
          .where((e) => e.length >= 2 && e.length <= 24)
          .toList();
      if (rawOpts.length >= 2) {
        return rawOpts.take(4).toList();
      }
    }

    if (lower.contains('di mana') ||
        lower.contains('bagian') ||
        lower.contains('area') ||
        lower.contains('lokasi') ||
        lower.contains('muncul di')) {
      return const ['Wajah', 'Tangan / Lengan', 'Badan', 'Seluruh tubuh'];
    }
    if (lower.contains('berapa lama') ||
        lower.contains('sejak kapan') ||
        lower.contains('sudah berapa') ||
        lower.contains('durasi') ||
        lower.contains('kapan mulai')) {
      return const ['Baru hari ini', '1–3 hari', '> 1 minggu', 'Sering kambuh'];
    }
    if (lower.contains('makanan') ||
        lower.contains('minuman') ||
        lower.contains('produk') ||
        lower.contains('skincare') ||
        lower.contains('pemicu') ||
        lower.contains('konsumsi') ||
        lower.contains('setelah')) {
      return const ['Makanan', 'Skincare / Produk', 'Obat', 'Debu / Cuaca'];
    }
    if (lower.contains('parah') ||
        lower.contains('gejala lain') ||
        lower.contains('keluhan lain') ||
        lower.contains('sesak') ||
        lower.contains('bengkak') ||
        lower.contains('demam')) {
      return const ['Ringan', 'Sedang', 'Cukup parah', 'Ada bengkak / sesak'];
    }
    return const ['Ya', 'Tidak', 'Kurang yakin'];
  }

  void _syncFollowUpToInput(List<String> questions) {
    final parts = <String>[];
    for (var i = 0; i < questions.length; i++) {
      final sel = _selectedFollowUps[i];
      if (sel == null) continue;
      final val = sel == '__other__'
          ? (_otherFollowUpCtrls[i]?.text.trim() ?? '')
          : sel;
      if (val.isEmpty) continue;
      if (questions.length == 1) {
        parts.add(val);
      } else {
        parts.add('${i + 1}) $val');
      }
    }
    final combined = parts.join('; ');
    _ctrl.value = TextEditingValue(
      text: combined,
      selection: TextSelection.collapsed(offset: combined.length),
    );
  }

  Widget _buildFollowUpCard(List<String> questions) {
    final currentIdx = _msgs.length - 1;
    if (_followUpMsgIndex != currentIdx) {
      _followUpMsgIndex = currentIdx;
      _followUpDismissed = false;
      _selectedFollowUps.clear();
      for (final c in _otherFollowUpCtrls.values) {
        c.dispose();
      }
      _otherFollowUpCtrls.clear();
    }
    if (_followUpDismissed) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.tune_rounded,
                size: 14,
                color: AppTheme.brand,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Jawab cepat pertanyaan di atas',
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () {
                  AppHaptics.selection();
                  setState(() => _followUpDismissed = true);
                },
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.close_rounded,
                    size: 15,
                    color: AppTheme.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Flexible(
            child: SingleChildScrollView(
              primary: false,
              child: _buildFollowUpChoices(questions),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFollowUpChoices(List<String> questions) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var qi = 0; qi < questions.length; qi++) ...[
          if (qi > 0) const SizedBox(height: 10),
          Text(
            questions.length > 1
                ? '${qi + 1}. ${questions[qi]}'
                : questions[qi],
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ..._choicesForQuestion(questions[qi]).map((choice) {
                final selected = _selectedFollowUps[qi] == choice;
                return GestureDetector(
                  onTap: () {
                    AppHaptics.selection();
                    setState(() {
                      if (selected) {
                        _selectedFollowUps.remove(qi);
                      } else {
                        _selectedFollowUps[qi] = choice;
                      }
                    });
                    _syncFollowUpToInput(questions);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: AppTheme.surface2,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected ? AppTheme.brand : Colors.transparent,
                      ),
                    ),
                    child: Text(
                      choice,
                      style: TextStyle(
                        color: selected ? AppTheme.brand : AppTheme.text,
                        fontSize: 11.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              }),
              Builder(
                builder: (_) {
                  final isOther = _selectedFollowUps[qi] == '__other__';
                  return GestureDetector(
                    onTap: () {
                      AppHaptics.selection();
                      setState(() {
                        if (isOther) {
                          _selectedFollowUps.remove(qi);
                        } else {
                          _selectedFollowUps[qi] = '__other__';
                          _otherFollowUpCtrls.putIfAbsent(
                            qi,
                            () => TextEditingController(),
                          );
                        }
                      });
                      _syncFollowUpToInput(questions);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        color: AppTheme.surface2,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isOther ? AppTheme.brand : Colors.transparent,
                        ),
                      ),
                      child: Text(
                        'Lainnya...',
                        style: TextStyle(
                          color: isOther ? AppTheme.brand : AppTheme.muted,
                          fontSize: 11.5,
                          fontWeight:
                              isOther ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          if (_selectedFollowUps[qi] == '__other__') ...[
            const SizedBox(height: 6),
            TextField(
              controller: _otherFollowUpCtrls.putIfAbsent(
                qi,
                () => TextEditingController(),
              ),
              onChanged: (_) => _syncFollowUpToInput(questions),
              style: TextStyle(color: AppTheme.text, fontSize: 12.5),
              decoration: InputDecoration(
                hintText: 'Tulis jawaban singkat...',
                hintStyle: TextStyle(color: AppTheme.muted, fontSize: 12),
                isDense: true,
                filled: true,
                fillColor: AppTheme.bg,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppTheme.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppTheme.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppTheme.accent),
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  void _showSourcesSheet(List<ChatSource> sources) {
    HapticFeedback.lightImpact();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final bottomInset = MediaQuery.paddingOf(sheetCtx).bottom;
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.62,
          ),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            border: Border.all(color: AppTheme.borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.muted.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
                child: Row(
                  children: [
                    Icon(
                      Icons.menu_book_outlined,
                      size: 18,
                      color: AppTheme.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Sumber Referensi (${sources.length})',
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.of(sheetCtx).pop(),
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.borderSubtle.withOpacity(0.5),
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: AppTheme.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: AppTheme.borderSubtle),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 20),
                  itemCount: sources.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final src = sources[idx];
                    final copyValue = src.url ?? src.title;
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        Clipboard.setData(ClipboardData(text: copyValue));
                        Navigator.of(sheetCtx).pop();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              src.url != null
                                  ? 'URL sumber disalin ke clipboard'
                                  : 'Referensi disalin ke clipboard',
                            ),
                            duration: const Duration(seconds: 2),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: AppTheme.bg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppTheme.accent.withOpacity(0.14),
                              ),
                              child: Text(
                                '${idx + 1}',
                                style: TextStyle(
                                  color: AppTheme.accent,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    src.title,
                                    style: TextStyle(
                                      color: AppTheme.text,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      height: 1.35,
                                    ),
                                  ),
                                  if (src.subtitle != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      src.subtitle!,
                                      style: TextStyle(
                                        color: AppTheme.muted,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                  if (src.url != null) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      src.url!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppTheme.accent,
                                        fontSize: 11.5,
                                        decoration: TextDecoration.underline,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.copy_rounded,
                              size: 15,
                              color: AppTheme.muted,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMessageList(double screenW, double topInset) {
    return Stack(
      children: [
        ListView.builder(
          controller: _scroll,
          physics: const BouncingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(16, topInset + 10, 16, 10),
          itemCount: 1 + _msgs.length + (_loading ? 1 : 0),
          itemBuilder: (context, i) {
            if (i == 0) {
              return Center(
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12, top: 4),
                  child: Text(
                    chatDate(_msgs.first.time, DateTime.now()),
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
              );
            }
            final msgIdx = i - 1;
            if (msgIdx == _msgs.length) {
              return const Align(
                alignment: Alignment.centerLeft,
                child: _TypingBubble(),
              );
            }
            final m = _msgs[msgIdx];
            final showDate = msgIdx > 0 &&
                !DateUtils.isSameDay(m.time, _msgs[msgIdx - 1].time);
            final maxW =
                (m.user ? screenW * 0.75 : screenW * 0.84).clamp(220.0, 560.0);
            final bubble = Align(
              alignment: m.user ? Alignment.centerRight : Alignment.centerLeft,
              child: GestureDetector(
                onLongPress: () => _showMessageContextMenu(m),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: m.user
                      ? const EdgeInsets.symmetric(horizontal: 14, vertical: 9)
                      : const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 11),
                  constraints: BoxConstraints(maxWidth: maxW),
                  decoration: BoxDecoration(
                    color: m.user ? AppTheme.bubble : AppTheme.surface,
                    // Bubble bulat penuh ala Dot, tanpa border.
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildFormattedBody(m, msgIdx),
                      if (!m.user && m.engine != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.only(top: 6),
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
                                        ? AppTheme.brand
                                        : AppTheme.muted,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      switch (m.engine) {
                                        'ai' => 'Dijawab oleh AI Online',
                                        'faq' => 'FAQ AlergiQ',
                                        'smalltalk' => 'AlergiQ',
                                        'web_dataset' => 'Dataset online',
                                        _ => 'Dataset lokal',
                                      },
                                      style: TextStyle(
                                        color: AppTheme.muted,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (m.sources.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                GestureDetector(
                                  onTap: () => _showSourcesSheet(m.sources),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: AppTheme.surface2,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'cc · ${m.sources.length} sumber',
                                          style: TextStyle(
                                            color: AppTheme.accent,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 3),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 14,
                                          color: AppTheme.accent,
                                        ),
                                      ],
                                    ),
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
              ),
            );
            if (!showDate) return bubble;
            return Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(chatDate(m.time, DateTime.now()),
                    style: TextStyle(color: AppTheme.muted, fontSize: 12)),
              ),
              bubble,
            ]);
          },
        ),
        Positioned(
          right: 16,
          bottom: 14,
          child: IgnorePointer(
            ignoring: !_showScrollToBottom,
            child: AnimatedScale(
              scale: _showScrollToBottom ? 1.0 : 0.75,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: _showScrollToBottom ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    _scrollDown();
                  },
                  child: Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.surface,
                      border: Border.all(color: AppTheme.borderSubtle),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.floatingShadow,
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 22,
                      color: AppTheme.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _handleStarterTap(_StarterItem item) =>
      _send(item.prompt, item.answer);

  void _showStarterSheet() {
    AppHaptics.selection();
    FocusScope.of(context).unfocus();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        final bottomInset = MediaQuery.paddingOf(sheetCtx).bottom;
        return Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(16, 10, 16, bottomInset + 16),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.muted.withOpacity(0.4),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 10),
                child: Text(
                  _starterPrompts.isEmpty
                      ? 'Belum ada pertanyaan cepat'
                      : 'Pertanyaan cepat',
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ..._starterPrompts.map((item) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: DotChoice(
                      label: item.text,
                      selected: false,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        _handleStarterTap(item);
                      },
                    ),
                  )),
              if (_msgs.isNotEmpty)
                TextButton.icon(
                  onPressed: _loading
                      ? null
                      : () {
                          Navigator.of(sheetCtx).pop();
                          _clearHistory();
                        },
                  style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('Hapus percakapan ini'),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildComposer(double bottomPad, double maxFollowUpHeight) {
    final followUpQuestions =
        (_msgs.isNotEmpty && !_msgs.last.user && !_loading)
            ? _extractBulletQuestions(_msgs.last.text)
            : const <String>[];

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (followUpQuestions.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxFollowUpHeight),
              child: _buildFollowUpCard(followUpQuestions),
            ),
          if (_msgs.isNotEmpty &&
              _starterPrompts.isNotEmpty &&
              !_loading &&
              followUpQuestions.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: _starterPrompts.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final item = _starterPrompts[i];
                    return GestureDetector(
                      onTap: () => _handleStarterTap(item),
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          item.text,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          GlassContainer(
            useOwnLayer: true,
            shape: const LiquidRoundedRectangle(borderRadius: 24),
            padding: const EdgeInsets.all(2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // "+" ala Dot: buka daftar pertanyaan cepat.
                GestureDetector(
                  onTap: _showStarterSheet,
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.add_rounded,
                      size: 24,
                      color: AppTheme.text,
                      semanticLabel: 'Menu chat',
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    cursorColor: AppTheme.brand,
                    style: TextStyle(color: AppTheme.text, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Tanya AlergiQ',
                      hintStyle: TextStyle(color: AppTheme.muted, fontSize: 14),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 9),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _ctrl,
                  builder: (_, value, __) {
                    final hasText = value.text.trim().isNotEmpty;
                    return GestureDetector(
                      onTap: (!widget.chats.canSend || !hasText)
                          ? null
                          : () => _send(),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hasText && !_loading
                              ? AppTheme.accent
                              : Colors.transparent,
                        ),
                        child: _loading
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppTheme.muted,
                                ),
                              )
                            : Icon(
                                Icons.arrow_upward_rounded,
                                color: hasText
                                    ? AppTheme.onAccent
                                    : AppTheme.muted,
                                size: 20,
                              ),
                      ),
                    );
                  },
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
        kbOpen ? 8.0 : MediaQuery.paddingOf(context).bottom + 10.0;

    return Scaffold(
      body: SafeArea(
        top: false,
        bottom: false,
        child: LayoutBuilder(
          builder: (context, bounds) => Column(
            children: [
              Expanded(
                child: DotChatViewport(
                  onHistory: widget.onHistory,
                  onNew: _startChat,
                  header: DotHeader(
                    name: 'AlergiQ',
                    status: _loading
                        ? 'Lagi mikir…'
                        : (_aiOnline ? 'AI online' : 'Mode dataset lokal'),
                    mascot: AnimatedBuilder(
                      animation: _mascotAnim,
                      builder: (_, child) {
                        final t =
                            Curves.easeInOutSine.transform(_mascotAnim.value);
                        return Transform.translate(
                          offset: Offset(0, (t - 0.5) * -4),
                          child: child,
                        );
                      },
                      child: const RepaintBoundary(
                        child: CatMascot(
                          size: DotHeader.mascotSize,
                          withMagnifier: false,
                        ),
                      ),
                    ),
                  ),
                  contentBuilder: (topInset) => widget.chats.opening
                      ? const Center(child: CupertinoActivityIndicator())
                      : _msgs.isEmpty
                          ? _buildWelcomeState(topInset)
                          : _buildMessageList(screenW, topInset),
                ),
              ),
              _buildComposer(bottomPad, bounds.maxHeight * .28),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypewriterRichAnswer extends StatefulWidget {
  final String text;
  final bool animate;

  const _TypewriterRichAnswer({
    super.key,
    required this.text,
    required this.animate,
  });

  @override
  State<_TypewriterRichAnswer> createState() => _TypewriterRichAnswerState();
}

class _TypewriterRichAnswerState extends State<_TypewriterRichAnswer> {
  Timer? _timer;
  int _visibleChars = 0;

  @override
  void initState() {
    super.initState();
    if (!widget.animate || widget.text.isEmpty) {
      _visibleChars = widget.text.length;
    } else {
      _startReveal();
    }
  }

  @override
  void didUpdateWidget(covariant _TypewriterRichAnswer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _timer?.cancel();
      if (!widget.animate || widget.text.isEmpty) {
        _visibleChars = widget.text.length;
      } else {
        _visibleChars = 0;
        _startReveal();
      }
    }
  }

  void _startReveal() {
    final total = widget.text.length;
    // 4-6 chars per 16ms tick for typical replies; scales up smoothly for long replies (~0.8-2.5s).
    final step = (total / 140).ceil().clamp(4, 14);
    _timer = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      var next = _visibleChars + step;
      if (next >= total) {
        next = total;
        timer.cancel();
      } else if (next > 0) {
        final cu = widget.text.codeUnitAt(next - 1);
        if (cu >= 0xD800 && cu <= 0xDBFF && next < total) {
          next++;
        }
      }
      setState(() => _visibleChars = next);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _visibleChars >= widget.text.length
        ? widget.text
        : widget.text.substring(0, _visibleChars);
    return RichAnswerText(
      text: shown,
      textColor: AppTheme.text,
      secondaryColor: AppTheme.muted,
      accentColor: AppTheme.text,
      fontSize: 13,
    );
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 4, bottom: 14),
      child: CupertinoActivityIndicator(
        radius: 10,
        color: AppTheme.muted,
      ),
    );
  }
}
