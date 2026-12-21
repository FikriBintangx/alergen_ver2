import 'package:flutter/foundation.dart';

import 'chat_store.dart';

/// Dimiliki MainNav agar chat yang sedang dibuka tetap sama saat pindah tab.
class ChatController extends ChangeNotifier {
  ChatController(this.store);

  final ChatStore store;
  final _pending = <int>{};
  int? _id;
  int? get id => _id;
  List<ChatMessage> _messages = [];
  List<ChatMessage> get messages => _messages;
  // Snapshot before appending the question, scoped to the open thread.
  List<Map<String, String>> get recentHistory {
    if (_opening || _id == null) return const [];
    return _messages
        .skip(_messages.length > 6 ? _messages.length - 6 : 0)
        .map((m) => {
              'role': m.user ? 'user' : 'assistant',
              'content': String.fromCharCodes(m.text.runes.take(300)),
            })
        .toList(growable: false);
  }

  bool _saving = false;
  bool _opening = false;
  bool _disposed = false;
  int _selection = 0;
  bool get opening => _opening;
  bool get waiting => _saving || _pending.contains(_id);
  bool get canSend => !_opening && !waiting;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> restore() async {
    if (_selection != 0) return;
    _opening = true;
    try {
      final last = await store.latest();
      if (_selection == 0) await open(last);
    } catch (_) {
      if (_selection == 0) {
        _opening = false;
        _changed();
      }
      rethrow;
    }
  }

  Future<void> open(int? next) async {
    final request = ++_selection;
    _opening = true;
    _changed();
    try {
      final rows = next == null ? <ChatMessage>[] : await store.messages(next);
      if (request != _selection) return;
      _id = rows.isEmpty ? null : next;
      _messages = rows;
    } finally {
      if (request == _selection) {
        _opening = false;
        _changed();
      }
    }
  }

  Future<void> send(String text, Future<ChatMessage> Function() reply) async {
    if (!canSend || text.trim().isEmpty) return;
    final selection = _selection;
    final question = ChatMessage(user: true, text: text.trim());
    _saving = true;
    _changed();
    int? target;
    try {
      target = await store.append(_id, question);
      if (target == null) return;
      _pending.add(target);
      if (selection == _selection) {
        _id = target;
        _messages.add(question);
      }
    } finally {
      _saving = false;
      _changed();
    }

    // Simpan jawaban ke percakapan asal meski pengguna berpindah chat.
    try {
      ChatMessage answer;
      try {
        answer = await reply();
      } catch (_) {
        answer = ChatMessage(
            user: false,
            text:
                'Maaf, pertanyaan belum bisa diproses. Coba lagi sebentar ya.');
      }
      final saved = await store.append(target, answer);
      if (saved != null && _id == target) _messages.add(answer);
    } finally {
      _pending.remove(target);
      _changed();
    }
  }

  Future<void> edit(int thread, {String? title, bool? pinned}) async {
    await store.edit(thread, title: title, pinned: pinned);
    _changed();
  }

  Future<void> delete(int thread) async {
    await store.delete(thread);
    if (_id == thread) {
      await open(null);
    } else {
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
