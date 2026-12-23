import 'dart:async';

import '../services/request_trace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/incident_models.dart';
import '../providers/incident_providers.dart';
import '../services/realtime_service.dart';
import '../services/resident_auth_service.dart';
import '../services/resident_chat_read_service.dart';
import '../utils/app_theme.dart';
import '../utils/constants.dart';
import '../widgets/incident_detail/incident_description_card.dart';
import '../widgets/ios_ui.dart';
import '../widgets/resident_chat_card.dart';

/// Экран деталей инцидента для жильца (read-only) в стиле iOS 27.2.1.
class ResidentIncidentDetailScreen extends ConsumerStatefulWidget {
  final int incidentId;

  const ResidentIncidentDetailScreen({super.key, required this.incidentId});

  @override
  ConsumerState<ResidentIncidentDetailScreen> createState() =>
      _ResidentIncidentDetailScreenState();
}

class _ResidentIncidentDetailScreenState
    extends ConsumerState<ResidentIncidentDetailScreen> {
  IncidentResponse? _incident;
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _photos = [];
  StreamSubscription<Map<String, dynamic>>? _incidentWsSub;
  late final ResidentUnreadCountsNotifier _unreadNotifier;

  @override
  void initState() {
    super.initState();
    _unreadNotifier = ref.read(residentUnreadCountsProvider.notifier);
    // Помечаем чат как прочитанный сразу при входе в инцидент и держим
    // открытым на время просмотра (как в приложении УК).
    Future.microtask(() {
      _unreadNotifier.enterIncident(widget.incidentId);
    });
    _loadIncident();
    _listenIncidentWS();

    ref.listenManual(globalRefreshEventProvider, (_, _) {
      _loadIncident(silent: true);
    });
  }

  void _listenIncidentWS() {
    try {
      final realtime = ref.read(realtimeServiceProvider);
      _incidentWsSub = realtime.messages.listen((msg) {
        final data = msg['data'] as Map<String, dynamic>?;
        if (data == null) return;
        final entityType = data['entity_type'] ?? msg['entity_type'];
        if (entityType != 'incident') return;

        final entityId = data['entity_id'];
        if (entityId == widget.incidentId ||
            entityId?.toString() == widget.incidentId.toString()) {
          _loadIncident(silent: true);
        }
      });
    } catch (_) {}
  }

  Future<void> _loadIncident({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final authService = ref.read(residentAuthServiceProvider);
      final incidents = await authService.getMyIncidents();
      final matched = incidents
          .map((json) => IncidentResponse.fromJson(json))
          .where((inc) => inc.id == widget.incidentId)
          .toList();

      List<Map<String, dynamic>> photos = [];
      try {
        photos = await authService.getIncidentPhotos(widget.incidentId);
      } catch (_) {}

      if (mounted) {
        setState(() {
          _incident = matched.isNotEmpty ? matched.first : null;
          _photos = photos;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!silent && mounted) {
        setState(() {
          _error = serverErrorWithReference(e) ?? e.toString();
          _isLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _unreadNotifier.leaveIncident(widget.incidentId);
    _incidentWsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Инцидент №${widget.incidentId}'),
        actions: [
          IosCircleIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Обновить',
            onPressed: _loadIncident,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: IosAdaptiveBody(
        maxWidth: 780,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? IosEmptyState(
                    icon: Icons.error_outline_rounded,
                    iconColor: AppTheme.red(context),
                    title: 'Ошибка загрузки',
                    subtitle: _error!,
                    action: FilledButton.icon(
                      onPressed: _loadIncident,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Повторить'),
                    ),
                  )
                : _incident == null
                    ? const IosEmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'Инцидент не найден',
                      )
                    : RefreshIndicator(
                        onRefresh: _loadIncident,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                          physics: const AlwaysScrollableScrollPhysics(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _ResidentIncidentHeader(incident: _incident!),
                              const SizedBox(height: 14),
                              if (_incident!.description != null &&
                                  _incident!.description!.trim().isNotEmpty) ...[
                                IncidentDescriptionCard(
                                  description: _incident!.description!,
                                ),
                                const SizedBox(height: 14),
                              ],
                              _ResidentIncidentPhotos(
                                incidentId: widget.incidentId,
                                initialPhotos: _photos,
                              ),
                              if (_photos.isNotEmpty)
                                const SizedBox(height: 14),
                              ResidentChatCard(incidentId: widget.incidentId),
                            ],
                          ),
                        ),
                      ),
      ),
    );
  }
}

class _ResidentIncidentHeader extends StatelessWidget {
  final IncidentResponse incident;

  const _ResidentIncidentHeader({required this.incident});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isResolved = incident.status == IncidentStatus.resolved ||
        incident.status == IncidentStatus.closed;
    final isScheduled = incident.isScheduledLocal;

    final Color statusColor;
    final String statusText;
    if (isScheduled) {
      statusColor = AppTheme.accent(context);
      statusText = 'Запланирован';
    } else if (isResolved) {
      statusColor = AppTheme.green(context);
      statusText = 'Завершён';
    } else {
      statusColor = AppTheme.orange(context);
      statusText = 'Активен';
    }

    return IosGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IosStatusPill(
                label: statusText,
                color: statusColor,
                showDot: !isResolved && !isScheduled,
              ),
              const Spacer(),
              if (incident.createdAt != null)
                Text(
                  _formatDate(incident.createdAt!),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: cs.onSurface.withAlpha(135),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onLongPress: () {
              final title = incident.title ?? 'Инцидент №${incident.id}';
              Clipboard.setData(ClipboardData(text: title));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Заголовок скопирован'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
            child: Text(
              incident.title ?? 'Инцидент №${incident.id}',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: cs.onSurface,
              ),
            ),
          ),
          if (incident.startedAt != null || incident.finishedAt != null) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: cs.onSurface.withAlpha(16)),
            const SizedBox(height: 10),
            if (incident.startedAt != null)
              _dateRow(context, 'Начало работ', incident.startedAt!),
            if (incident.finishedAt != null)
              _dateRow(context, 'Окончание', incident.finishedAt!),
          ],
        ],
      ),
    );
  }

  Widget _dateRow(BuildContext context, String label, String isoDate) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(
            Icons.schedule_rounded,
            size: 14,
            color: cs.onSurface.withAlpha(120),
          ),
          const SizedBox(width: 6),
          Text(
            '$label:',
            style: TextStyle(
              fontSize: 13,
              color: cs.onSurface.withAlpha(140),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            _formatDate(isoDate),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: cs.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(String isoDate) {
    try {
      final dt = DateTime.parse(isoDate).toLocal();
      return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return isoDate;
    }
  }
}

class _ResidentIncidentPhotos extends ConsumerStatefulWidget {
  final int incidentId;
  final List<Map<String, dynamic>> initialPhotos;

  const _ResidentIncidentPhotos({
    required this.incidentId,
    required this.initialPhotos,
  });

  @override
  ConsumerState<_ResidentIncidentPhotos> createState() =>
      _ResidentIncidentPhotosState();
}

class _ResidentIncidentPhotosState
    extends ConsumerState<_ResidentIncidentPhotos> {
  late List<Map<String, dynamic>> _photos;
  StreamSubscription<Map<String, dynamic>>? _wsSub;

  @override
  void initState() {
    super.initState();
    _photos = List.from(widget.initialPhotos);
    _connectWS();
  }

  @override
  void didUpdateWidget(covariant _ResidentIncidentPhotos oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialPhotos != widget.initialPhotos) {
      setState(() => _photos = List.from(widget.initialPhotos));
    }
  }

  void _connectWS() {
    try {
      final realtime = ref.read(realtimeServiceProvider);
      _wsSub = realtime.messages.listen((msg) {
        final data = msg['data'] as Map<String, dynamic>?;
        if (data == null) return;
        final entityType = data['entity_type'] ?? msg['entity_type'];
        if (entityType != 'incident_photo') return;

        final actionType = data['action_type'] ?? msg['action_type'];
        final entityData = data['entity_data'] as Map<String, dynamic>? ?? data;

        if (actionType == 'create') {
          final photoIncidentId =
              entityData['entity_id'] ?? entityData['incident_id'];
          if (photoIncidentId == widget.incidentId ||
              photoIncidentId.toString() == widget.incidentId.toString()) {
            _addPhoto(entityData);
          }
        } else if (actionType == 'delete') {
          final deletedPhotoId = data['entity_id'] ?? entityData['id'];
          _removePhotoById(deletedPhotoId);
        }
      });
    } catch (_) {}
  }

  void _addPhoto(Map<String, dynamic> photoData) {
    final newId = photoData['id'];
    if (newId == null) return;
    if (_photos.any((p) => p['id'] == newId)) return;
    setState(() => _photos.add(photoData));
  }

  void _removePhotoById(dynamic removedId) {
    if (removedId == null) return;
    setState(() {
      _photos.removeWhere((p) =>
          p['id'] == removedId || p['id'].toString() == removedId.toString());
    });
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    super.dispose();
  }

  String _fullUrl(String? url) {
    if (url == null || url.isEmpty) return '';
    if (url.startsWith('http')) return url;
    final serverRoot = AppConstants.baseUrl.replaceAll('/api/v1', '');
    return '$serverRoot$url';
  }

  void _openFullscreen(BuildContext context, int index) {
    final urls = _photos
        .map((p) => _fullUrl(p['url'] as String?))
        .where((u) => u.isNotEmpty)
        .toList();
    if (urls.isEmpty) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _PhotoViewerScreen(urls: urls, initialIndex: index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_photos.isEmpty) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    return IosGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IosSquircleIcon(
                icon: Icons.photo_library_rounded,
                color: AppTheme.accent(context),
                size: 30,
              ),
              const SizedBox(width: 10),
              Text(
                'Фото (${_photos.length})',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 118,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _photos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final photo = _photos[index];
                final thumbUrl = _fullUrl(
                  photo['thumbnail_url'] as String? ?? photo['url'] as String?,
                );

                return GestureDetector(
                  onTap: () => _openFullscreen(context, index),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.network(
                      thumbUrl,
                      width: 118,
                      height: 118,
                      fit: BoxFit.cover,
                      loadingBuilder: (_, child, progress) {
                        if (progress == null) return child;
                        return Container(
                          width: 118,
                          height: 118,
                          color: AppTheme.subtleFill(context),
                          child: const Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        );
                      },
                      errorBuilder: (_, _, _) => Container(
                        width: 118,
                        height: 118,
                        color: AppTheme.subtleFill(context),
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: cs.onSurface.withAlpha(110),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoViewerScreen extends StatefulWidget {
  final List<String> urls;
  final int initialIndex;

  const _PhotoViewerScreen({required this.urls, required this.initialIndex});

  @override
  State<_PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<_PhotoViewerScreen> {
  late int _currentIndex;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          '${_currentIndex + 1} / ${widget.urls.length}',
          style: const TextStyle(color: Colors.white),
        ),
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.urls.length,
        onPageChanged: (i) => setState(() => _currentIndex = i),
        itemBuilder: (_, index) {
          return Center(
            child: InteractiveViewer(
              child: Image.network(
                widget.urls[index],
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.broken_image,
                  color: Colors.white,
                  size: 64,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
