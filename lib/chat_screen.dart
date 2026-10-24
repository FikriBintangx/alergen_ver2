import 'package:flutter/material.dart';

import 'rag_service.dart';
import 'theme.dart';

/// Chatbot "Tanya AlergiQ" — RAG via backend.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _Msg {
  final bool user;
  final String text;
  final List<String> sources;
  _Msg({required this.user, required this.text, this.sources = const []});
}

class _ChatScreenState extends State<ChatScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _rag = RagService();
  final List<_Msg> _msgs = [
    _Msg(
      user: false,
      text:
          'Hai! Aku kucing detektif AlergiQ 🐱\nTanya apa aja soal alergi — '
          'aku jawab berdasarkan knowledge base terkurasi ya.',
    ),
  ];
  bool _loading = false;

  Future<void> _send() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty || _loading) return;
    _ctrl.clear();
    setState(() {
      _msgs.add(_Msg(user: true, text: q));
      _loading = true;
    });
    _scrollDown();
    try {
      final ans = await _rag.ask(q);
      setState(() {
        _msgs.add(_Msg(
          user: false,
          text: ans.answer,
          sources:
              ans.sources.map((s) => '${s['type']} / ${s['section']}').toList(),
        ));
      });
    } catch (e) {
      setState(() {
        _msgs.add(_Msg(user: false, text: 'Waduh, gagal jawab: $e'));
      });
    } finally {
      setState(() => _loading = false);
      _scrollDown();
    }
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tanya AlergiQ')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                itemCount: _msgs.length + (_loading ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i == _msgs.length) {
                    return const Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                            width: 22,
                            height: 22,
                            child:
                                CircularProgressIndicator(strokeWidth: 2)),
                      ),
                    );
                  }
                  final m = _msgs[i];
                  return Align(
                    alignment:
                        m.user ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      constraints: BoxConstraints(
                          maxWidth:
                              MediaQuery.of(context).size.width * .78),
                      decoration: BoxDecoration(
                        color: m.user
                            ? AppTheme.accentDeep.withOpacity(.55)
                            : AppTheme.surface,
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(m.user ? 16 : 4),
                          topRight: Radius.circular(m.user ? 4 : 16),
                          bottomLeft: const Radius.circular(16),
                          bottomRight: const Radius.circular(16),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.text,
                              style: const TextStyle(
                                  color: AppTheme.text, fontSize: 14)),
                          if (m.sources.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text('Sumber: ${m.sources.join(' · ')}',
                                style: const TextStyle(
                                    color: AppTheme.muted, fontSize: 11)),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                          hintText: 'Tanya soal alergi...',
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: AppTheme.accent,
                    child: IconButton(
                      icon: const Icon(Icons.send,
                          color: Color(0xFF17131F), size: 20),
                      onPressed: _send,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
