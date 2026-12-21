import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'adaptive.dart';
import 'cat_mascot.dart';
import 'chat_controller.dart';
import 'chat_store.dart';
import 'native_ui.dart';
import 'theme.dart';

String chatDate(DateTime value, DateTime today) {
  if (DateUtils.isSameDay(value, today)) return 'Hari ini';
  if (DateUtils.isSameDay(
      value, DateTime(today.year, today.month, today.day - 1))) {
    return 'Kemarin';
  }
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des'
  ];
  return '${value.day} ${months[value.month - 1]}${today.year == value.year ? '' : ' ${value.year}'}';
}

String chatTime(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}.${value.minute.toString().padLeft(2, '0')}';

Future<bool> confirmChatDelete(
    BuildContext context, ChatController chats, int id) async {
  final confirmed = await showAdaptiveConfirm(
    context,
    title: 'Hapus percakapan?',
    message:
        'Semua pesan di percakapan ini akan dihapus dari perangkat. Tindakan ini tidak bisa dibatalkan.',
    confirmLabel: 'Hapus',
    destructive: true,
  );
  if (!confirmed) return false;
  try {
    await chats.delete(id);
    if (context.mounted) showFloatingToast(context, 'Percakapan dihapus');
    return true;
  } catch (_) {
    if (context.mounted) showFloatingToast(context, 'Percakapan gagal dihapus');
    return false;
  }
}

class ChatHistoryList extends StatefulWidget {
  const ChatHistoryList(
      {super.key,
      required this.chats,
      required this.query,
      required this.onOpen});

  final ChatController chats;
  final String query;
  final ValueChanged<int?> onOpen;

  @override
  State<ChatHistoryList> createState() => _ChatHistoryListState();
}

class _ChatHistoryListState extends State<ChatHistoryList> {
  late Future<List<ChatThread>> _threads;

  @override
  void initState() {
    super.initState();
    _threads = widget.chats.store.search(widget.query);
    widget.chats.addListener(_refresh);
  }

  @override
  void didUpdateWidget(ChatHistoryList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chats != widget.chats) {
      oldWidget.chats.removeListener(_refresh);
      widget.chats.addListener(_refresh);
    }
    if (oldWidget.query != widget.query || oldWidget.chats != widget.chats) {
      _threads = widget.chats.store.search(widget.query);
    }
  }

  void _refresh() {
    final threads = widget.chats.store.search(widget.query);
    setState(() {
      _threads = threads;
    });
  }

  @override
  void dispose() {
    widget.chats.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _edit(ChatThread thread, {bool rename = false}) async {
    FocusScope.of(context).unfocus();
    String? title;
    if (rename) {
      var draft = thread.title;
      title = await showDialog<String>(
        context: context,
        builder: (ctx) {
          void submit() {
            if (draft.trim().isNotEmpty) Navigator.pop(ctx, draft.trim());
          }

          return AlertDialog(
            title: const Text('Ubah judul',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            content: TextFormField(
              initialValue: draft,
              autofocus: true,
              maxLength: 80,
              onChanged: (value) => draft = value,
              onFieldSubmitted: (_) => submit(),
              decoration: const InputDecoration(hintText: 'Judul percakapan'),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Batal')),
              TextButton(
                  onPressed: submit,
                  child:
                      Text('Simpan', style: TextStyle(color: AppTheme.brand))),
            ],
          );
        },
      );
      if (title == null || !mounted) return;
    }
    try {
      await widget.chats.edit(thread.id,
          title: title, pinned: rename ? null : !thread.pinned);
    } catch (_) {
      if (mounted) showFloatingToast(context, 'Perubahan belum tersimpan');
    }
  }

  Widget _menu(ChatThread thread) {
    final style =
        Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.text);
    return GlassMenu(
      autoAdjustToScreen: true,
      menuWidth: 212,
      menuBorderRadius: 22,
      menuPadding: const EdgeInsets.all(12),
      semanticLabel: 'Opsi percakapan ${thread.title}',
      menuSemanticLabel: 'Opsi percakapan',
      trigger: SizedBox.square(
          dimension: 44,
          child: Center(
              child: Icon(Icons.more_horiz_rounded,
                  size: 21, color: AppTheme.muted))),
      items: [
        GlassMenuItem(
          title: thread.pinned ? 'Lepas sematan' : 'Sematkan',
          titleStyle: style,
          icon: Icon(thread.pinned ? Icons.push_pin : Icons.push_pin_outlined),
          onTap: () => _edit(thread),
        ),
        GlassMenuItem(
            title: 'Ubah judul',
            titleStyle: style,
            icon: const Icon(Icons.edit_outlined),
            onTap: () => _edit(thread, rename: true)),
        GlassMenuItem(
            title: 'Hapus',
            isDestructive: true,
            titleStyle: style?.copyWith(color: AppTheme.danger),
            icon: const Icon(Icons.delete_outline_rounded),
            onTap: () => confirmChatDelete(context, widget.chats, thread.id)),
      ],
    );
  }

  Widget _entry(ChatThread thread, DateTime now) {
    final active = thread.id == widget.chats.id;
    final date = chatDate(thread.updated, now);
    final time =
        thread.pinned && date != 'Hari ini' ? date : chatTime(thread.updated);
    final accent = AppTheme.brand;
    return Container(
      key: ValueKey(thread.id),
      decoration: BoxDecoration(
        color: active
            ? Color.alphaBlend(accent.withValues(alpha: .09), AppTheme.surface)
            : AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color:
                active ? accent.withValues(alpha: .38) : AppTheme.borderSubtle),
      ),
      child: Row(children: [
        Expanded(
            child: Semantics(
          button: true,
          selected: active,
          child: TapScale(
            onTap: () => widget.onOpen(thread.id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 0, 12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(thread.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(thread.preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: AppTheme.text.withValues(alpha: .68),
                            fontSize: 12.5)),
                    const SizedBox(height: 7),
                    Row(children: [
                      Icon(
                          thread.pinned
                              ? Icons.push_pin_rounded
                              : Icons.chat_bubble_outline_rounded,
                          size: 13,
                          color: active || thread.pinned
                              ? accent
                              : AppTheme.muted),
                      const SizedBox(width: 5),
                      Expanded(
                          child: Text('${thread.count} pesan  ·  $time',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: AppTheme.muted, fontSize: 11.5))),
                      if (active)
                        Text('Aktif',
                            style: TextStyle(
                                color: accent,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600)),
                    ]),
                  ]),
            ),
          ),
        )),
        _menu(thread),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ChatThread>>(
      future: _threads,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
              child: TextButton(
                  onPressed: _refresh,
                  child: const Text('Muat ulang percakapan')));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        final threads = snapshot.data!;
        if (threads.isEmpty) {
          final searching = widget.query.trim().isNotEmpty;
          return ListView(
            padding:
                const EdgeInsets.fromLTRB(32, 40, 32, AppTheme.navBarClearance),
            children: [
              Center(child: CatMascot(size: 68, withMagnifier: searching)),
              Text(searching ? 'Chat tidak ditemukan' : 'Belum ada percakapan',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 16,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                  searching
                      ? 'Coba kata lain dari judul atau isi pesan.'
                      : 'Percakapan akan tersimpan di perangkat ini setelah kamu mengirim pesan pertama.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: AppTheme.muted, fontSize: 13, height: 1.4)),
            ],
          );
        }
        final now = DateTime.now();
        String group(ChatThread t) =>
            t.pinned ? 'Disematkan' : chatDate(t.updated, now);
        final bottom = MediaQuery.paddingOf(context).bottom;
        return Stack(children: [
          ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottom + 16),
            itemCount: threads.length,
            itemBuilder: (context, i) {
              final item = threads[i];
              final section = group(item);
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (i == 0 || group(threads[i - 1]) != section)
                      Padding(
                          padding: const EdgeInsets.only(
                              top: 16, bottom: 10, left: 3),
                          child: Text(section,
                              style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700)))
                    else
                      const SizedBox(height: 8),
                    _entry(item, now),
                  ]);
            },
          ),
          if (bottom > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: bottom + 14,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppTheme.bg.withValues(alpha: 0),
                        AppTheme.bg.withValues(alpha: .92),
                        AppTheme.bg
                      ],
                      stops: const [0, .48, 1],
                    ),
                  ),
                ),
              ),
            ),
        ]);
      },
    );
  }
}
