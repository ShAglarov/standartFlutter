import 'dart:async';
import 'dart:developer' as dev;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/base_api_service.dart';
import '../services/file_export_helper.dart';
import '../services/realtime_service.dart';
import '../services/resident_chat_read_service.dart';
import '../utils/app_theme.dart';
import 'ios_ui.dart';

/// Чат по инциденту для жильца в стиле iOS 27.2.1 (сообщения жильца справа
/// в акцентном пузыре, ответы сотрудников слева, с отображением фото и файлов).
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

  /// Кэш загруженных байтов вложений (commentId -> bytes), чтобы не качать
  /// фото повторно при прокрутке и перерисовке чата.
  final Map<int, Uint8List> _attachmentBytesCache = {};
  final Map<int, Future<Uint8List?>> _attachmentFutures = {};

  static const _imageExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
    '.heic',
    '.bmp',
  };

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
      final lastOldId = _comments.isNotEmpty ? _comments.last['id'] : null;
      final lastNewId = newComments.isNotEmpty ? newComments.last['id'] : null;
      if ((newComments.length != _comments.length || lastOldId != lastNewId) &&
          mounted) {
        final grew = newComments.length > _comments.length;
        setState(() => _comments = newComments);
        _scrollToBottom();
        if (grew) {
          ref
              .read(residentUnreadCountsProvider.notifier)
              .markAsRead(widget.incidentId);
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

  int? _commentId(Map<String, dynamic> c) {
    final raw = c['id'];
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  bool _hasAttachment(Map<String, dynamic> c) {
    final url = c['attachment_url']?.toString() ?? '';
    final name = c['attachment_name']?.toString() ?? '';
    return url.isNotEmpty || name.isNotEmpty;
  }

  bool _isImageAttachment(Map<String, dynamic> c) {
    final ct = (c['attachment_content_type']?.toString() ?? '').toLowerCase();
    if (ct.startsWith('image/')) return true;
    final name = (c['attachment_name']?.toString() ?? '').toLowerCase();
    return _imageExtensions.any(name.endsWith);
  }

  Future<Uint8List?> _loadAttachmentBytes(int commentId) {
    final cached = _attachmentBytesCache[commentId];
    if (cached != null) return Future.value(cached);
    return _attachmentFutures.putIfAbsent(commentId, () async {
      try {
        final dio = ref.read(dioProvider);
        final resp = await dio.get<List<int>>(
          '/residents/me/incidents/${widget.incidentId}/comments/$commentId/attachment',
          options: Options(responseType: ResponseType.bytes),
        );
        final data = resp.data;
        if (data == null || data.isEmpty) return null;
        final bytes = Uint8List.fromList(data);
        _attachmentBytesCache[commentId] = bytes;
        return bytes;
      } catch (e) {
        dev.log('ResidentChat: Failed to load attachment $commentId: $e',
            name: 'Chat');
        _attachmentFutures.remove(commentId);
        return null;
      }
    });
  }

  Future<void> _downloadAttachmentFile(Map<String, dynamic> c) async {
    final cid = _commentId(c);
    if (cid == null) return;
    final name = (c['attachment_name']?.toString() ?? '').trim();
    final fileName = name.isNotEmpty ? name : 'attachment_$cid';
    final mime = c['attachment_content_type']?.toString();

    final bytes = await _loadAttachmentBytes(cid);
    if (!mounted) return;
    if (bytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Не удалось загрузить файл'),
          backgroundColor: AppTheme.red(context),
        ),
      );
      return;
    }
    try {
      await FileExportHelper.exportBytes(
        bytes: bytes,
        fileName: fileName,
        mimeType: mime,
        subject: fileName,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка сохранения файла: $e'),
            backgroundColor: AppTheme.red(context),
          ),
        );
      }
    }
  }

  void _openFullscreenPhoto(Uint8List bytes, String fileName, String? mime) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ResidentChatPhotoViewer(
          bytes: bytes,
          fileName: fileName,
          mimeType: mime,
        ),
      ),
    );
  }

  String _formatSize(dynamic rawSize) {
    final size = rawSize is int
        ? rawSize
        : (rawSize is num ? rawSize.toInt() : int.tryParse('$rawSize'));
    if (size == null || size <= 0) return '';
    if (size < 1024) return '$size Б';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(0)} КБ';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} МБ';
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
            height: 340,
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

  Widget _buildAttachmentWidget(
    BuildContext context,
    Map<String, dynamic> c, {
    required bool isResidentMsg,
  }) {
    final cid = _commentId(c);
    final name = (c['attachment_name']?.toString() ?? '').trim();
    final displayName = name.isNotEmpty ? name : 'Вложение';
    final sizeText = _formatSize(c['attachment_size']);
    final mime = c['attachment_content_type']?.toString();
    final isImage = _isImageAttachment(c);

    if (isImage && cid != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: FutureBuilder<Uint8List?>(
          future: _loadAttachmentBytes(cid),
          builder: (ctx, snap) {
            if (snap.connectionState == ConnectionState.waiting &&
                !_attachmentBytesCache.containsKey(cid)) {
              return Container(
                width: 210,
                height: 140,
                decoration: BoxDecoration(
                  color: Colors.black.withAlpha(22),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              );
            }
            final bytes = snap.data ?? _attachmentBytesCache[cid];
            if (bytes != null && bytes.isNotEmpty) {
              return GestureDetector(
                key: ValueKey('resident_chat_photo_$cid'),
                onTap: () => _openFullscreenPhoto(bytes, displayName, mime),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 120,
                      minHeight: 88,
                      maxWidth: 240,
                      maxHeight: 220,
                    ),
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _buildFileChip(
                        context,
                        c,
                        displayName: displayName,
                        sizeText: sizeText,
                        isImage: true,
                        isResidentMsg: isResidentMsg,
                      ),
                    ),
                  ),
                ),
              );
            }
            return _buildFileChip(
              context,
              c,
              displayName: displayName,
              sizeText: sizeText,
              isImage: true,
              isResidentMsg: isResidentMsg,
            );
          },
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _buildFileChip(
        context,
        c,
        displayName: displayName,
        sizeText: sizeText,
        isImage: isImage,
        isResidentMsg: isResidentMsg,
      ),
    );
  }

  Widget _buildFileChip(
    BuildContext context,
    Map<String, dynamic> c, {
    required String displayName,
    required String sizeText,
    required bool isImage,
    required bool isResidentMsg,
  }) {
    final cs = Theme.of(context).colorScheme;
    final fg = isResidentMsg ? Colors.white : cs.onSurface;
    return InkWell(
      onTap: () => _downloadAttachmentFile(c),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: isResidentMsg
              ? Colors.white.withAlpha(32)
              : AppTheme.subtleFill(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isResidentMsg
                ? Colors.white.withAlpha(50)
                : AppTheme.glassBorder(context),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isImage ? Icons.image_rounded : Icons.insert_drive_file_rounded,
              size: 18,
              color: fg,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (sizeText.isNotEmpty)
                    Text(
                      sizeText,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: fg.withAlpha(160),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.download_rounded, size: 16, color: fg.withAlpha(185)),
          ],
        ),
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
    final text = (c['text'] ?? '').toString().trim();
    final time = _formatTime(c['created_at'] as String?);
    final hasAttachment = _hasAttachment(c);
    final attName = (c['attachment_name']?.toString() ?? '').trim();
    final isAutoAttachmentPlaceholder = hasAttachment &&
        attName.isNotEmpty &&
        (text == '📎 $attName' || text == attName);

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
                  const SizedBox(height: 4),
                ],
                if (hasAttachment)
                  _buildAttachmentWidget(
                    context,
                    c,
                    isResidentMsg: isResidentMsg,
                  ),
                if (text.isNotEmpty && !isAutoAttachmentPlaceholder)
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

class _ResidentChatPhotoViewer extends StatelessWidget {
  final Uint8List bytes;
  final String fileName;
  final String? mimeType;

  const _ResidentChatPhotoViewer({
    required this.bytes,
    required this.fileName,
    this.mimeType,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        actions: [
          IconButton(
            tooltip: 'Сохранить фото',
            icon: const Icon(Icons.download_rounded, color: Colors.white),
            onPressed: () async {
              try {
                await FileExportHelper.exportBytes(
                  bytes: bytes,
                  fileName: fileName,
                  mimeType: mimeType,
                  subject: fileName,
                );
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Не удалось сохранить: $e')),
                  );
                }
              }
            },
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.7,
          maxScale: 5.0,
          child: Image.memory(bytes, fit: BoxFit.contain),
        ),
      ),
    );
  }
}
