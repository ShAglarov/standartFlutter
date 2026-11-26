import 'dart:async';
import 'dart:developer' as dev;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/base_api_service.dart';
import '../services/realtime_service.dart';
import '../services/resident_chat_read_service.dart';
import '../utils/app_theme.dart';
import 'ios_ui.dart';

/// Чат по инциденту для жильца в стиле iOS 27.2.1 (сообщения жильца справа
/// в акцентном пузыре, ответы сотрудников слева).
class ResidentChatCard extends ConsumerStatefulWidget {
  final int incidentId;

  const ResidentChatCard({super.key, required this.incidentId});

  @override
  ConsumerState<ResidentChatCard> createState() => _ResidentChatCardState();
}

class _ResidentChatCardState extends ConsumerState<ResidentChatCard> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<Map<String, dynamic>> _comments = [];
  bool _isLoading = true;
  String? _error;
  bool _isSending = false;
  Timer? _pollTimer;
  StreamSubscription<Map<String, dynamic>>? _wsSub;

  @override
  void initState() {
    super.initState();
    _loadComments();
    final realtime = ref.read(realtimeServiceProvider);
    realtime.connect();
    _wsSub = realtime.messages.listen(_handleWsMessage);
    _pollTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _silentRefresh(),
    );
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _pollTimer?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleWsMessage(Map<String, dynamic> message) {
    final type = message['type'];
    if (type == 'action_sync') {
      final data = message['data'] as Map<String, dynamic>?;
      if (data != null &&
          data['entity_type'] == 'incident_comment' &&
          data['action_type'] == 'create') {
        final entityData = data['entity_data'] as Map<String, dynamic>?;
        final rawIncId = entityData?['incident_id'] ?? data['incident_id'];
        final msgIncId = rawIncId is int
            ? rawIncId
            : int.tryParse(rawIncId?.toString() ?? '');
        if (msgIncId == null || msgIncId == widget.incidentId) {
          _silentRefresh();
        }
      }
    }
  }

  Future<void> _loadComments() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final dio = ref.read(dioProvider);
      final response = await dio
          .get('/residents/me/incidents/${widget.incidentId}/comments');
      final data = response.data as List;
      if (mounted) {
        setState(() {
          _comments =
              data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          _isLoading = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      dev.log('ResidentChat: Error loading comments: $e', name: 'Chat');
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _silentRefresh() async {
    if (!mounted) return;
    try {
      final dio = ref.read(dioProvider);
      final response = await dio
          .get('/residents/me/incidents/${widget.incidentId}/comments');
      final data = response.data as List;
      final newComments =
          data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (newComments.length != _comments.length && mounted) {
        final grew = newComments.length > _comments.length;
        setState(() => _comments = newComments);
        _scrollToBottom();
        if (grew) {
          ref.read(residentUnreadCountsProvider.notifier).markAsRead(widget.incidentId);
        }
      }
    } catch (_) {}
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _isSending) return;

    _controller.clear();
    setState(() => _isSending = true);

    try {
      final dio = ref.read(dioProvider);
      final response = await dio.post(
        '/residents/me/incidents/${widget.incidentId}/comments',
        data: {'text': text},
      );
      final newComment = Map<String, dynamic>.from(response.data as Map);
      if (mounted) {
        setState(() {
          final newId = newComment['id'];
          final alreadyExists = newId != null &&
              _comments.any((c) =>
                  c['id'] == newId || c['id'].toString() == newId.toString());
          if (!alreadyExists) {
            _comments.add(newComment);
          }
          _isSending = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      dev.log('ResidentChat: Error sending comment: $e', name: 'Chat');
      if (mounted) {
        setState(() => _isSending = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка отправки: $e'),
            backgroundColor: AppTheme.red(context),
          ),
        );
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _formatTime(String? createdAt) {
    if (createdAt == null) return '';
    try {
      final dt = DateTime.parse(createdAt).toLocal();
      return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = AppTheme.accent(context);

    return IosGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IosSquircleIcon(
                icon: Icons.chat_bubble_rounded,
                color: accent,
                size: 30,
              ),
              const SizedBox(width: 10),
              Text(
                'Чат по заявке',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
              if (_comments.isNotEmpty) ...[
                const SizedBox(width: 8),
                IosStatusPill(label: '${_comments.length}', color: accent),
              ],
              const Spacer(),
              IosCircleIconButton(
                icon: Icons.refresh_rounded,
                tooltip: 'Обновить чат',
                size: 30,
                iconSize: 16,
                onPressed: _loadComments,
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Область сообщений
          Container(
            height: 310,
            decoration: BoxDecoration(
              color: AppTheme.subtleFill(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.glassBorder(context)),
            ),
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Ошибка загрузки чата',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextButton(
                                onPressed: _loadComments,
                                child: const Text('Повторить'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _comments.isEmpty
                        ? Center(
                            child: Text(
                              'Сообщений пока нет.\nНапишите, если есть вопросы.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: cs.onSurface.withAlpha(115),
                                fontSize: 13.5,
                                height: 1.4,
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(10),
                            itemCount: _comments.length,
                            itemBuilder: (context, index) =>
                                _buildBubble(context, _comments[index]),
                          ),
          ),
          const SizedBox(height: 12),

          // Поле ввода (iOS capsule composer)
          Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.subtleFill(context),
                    borderRadius:
                        BorderRadius.circular(AppTheme.pillCornerRadius),
                    border: Border.all(color: AppTheme.glassBorder(context)),
                  ),
                  child: TextField(
                    controller: _controller,
                    style: TextStyle(color: cs.onSurface, fontSize: 14.5),
                    decoration: InputDecoration(
                      filled: false,
                      hintText: 'Написать сообщение...',
                      hintStyle: TextStyle(
                        color: cs.onSurface.withAlpha(105),
                        fontSize: 14.5,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: accent,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _isSending ? null : _send,
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: Center(
                      child: _isSending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.arrow_upward_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBubble(BuildContext context, Map<String, dynamic> c) {
    final cs = Theme.of(context).colorScheme;
    final accent = AppTheme.accent(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final author = c['author'] as Map<String, dynamic>?;
    final residentAuthor = c['resident_author'] as Map<String, dynamic>?;
    final senderName = c['sender_name'] as String?;
    final isResidentMsg =
        c['resident_id'] != null || residentAuthor != null;
    final isSystem = c['is_system_message'] == true;

    final rawName = (residentAuthor?['full_name'] ??
            author?['full_name'] ??
            senderName ??
            'Сотрудник')
        .toString();
    final text = (c['text'] ?? '').toString();
    final time = _formatTime(c['created_at'] as String?);

    if (isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: cs.onSurface.withAlpha(18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                color: cs.onSurface.withAlpha(150),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Align(
        alignment:
            isResidentMsg ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: isResidentMsg
                  ? accent
                  : (isDark ? AppTheme.tertiaryDarkBackground : Colors.white),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                topRight: const Radius.circular(16),
                bottomLeft: Radius.circular(isResidentMsg ? 16 : 4),
                bottomRight: Radius.circular(isResidentMsg ? 4 : 16),
              ),
              border: isResidentMsg
                  ? null
                  : Border.all(color: AppTheme.glassBorder(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isResidentMsg) ...[
                  Text(
                    rawName,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    color: isResidentMsg ? Colors.white : cs.onSurface,
                  ),
                ),
                if (time.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Text(
                      time,
                      style: TextStyle(
                        fontSize: 10,
                        color: isResidentMsg
                            ? Colors.white.withAlpha(190)
                            : cs.onSurface.withAlpha(115),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
