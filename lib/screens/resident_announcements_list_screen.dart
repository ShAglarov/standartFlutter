import '../services/request_trace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/resident_account_profile_models.dart';
import '../services/resident_cabinet_service.dart';
import '../utils/app_theme.dart';
import '../widgets/ios_ui.dart';
import 'fullscreen_announcement_screen.dart';

/// Раздел «Объявления» (Колокольчик): позволяет жильцу в любой момент перечитать
/// все активные сообщения от управляющей компании.
class ResidentAnnouncementsListScreen extends ConsumerStatefulWidget {
  const ResidentAnnouncementsListScreen({super.key});

  @override
  ConsumerState<ResidentAnnouncementsListScreen> createState() =>
      _ResidentAnnouncementsListScreenState();
}

class _ResidentAnnouncementsListScreenState
    extends ConsumerState<ResidentAnnouncementsListScreen> {
  ResidentAnnouncementsFeed? _feed;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final f = await ref
          .read(residentCabinetServiceProvider)
          .getActiveAnnouncements();
      if (!mounted) return;
      setState(() {
        _feed = f;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = serverErrorWithReference(e) ?? '$e';
        _loading = false;
      });
    }
  }

  Color _priorityColor(String priority) {
    switch (priority) {
      case 'urgent':
        return const Color(0xFFFF3B30);
      case 'warning':
        return const Color(0xFFFF9500);
      default:
        return const Color(0xFF007AFF);
    }
  }

  String _priorityLabel(String priority) {
    switch (priority) {
      case 'urgent':
        return 'Срочное';
      case 'warning':
        return 'Важное';
      default:
        return 'Сообщение';
    }
  }

  String _fmtDate(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    return '$dd.$mm.${dt.year} $hh:$mi';
  }

  Future<void> _openDetail(ResidentAnnouncementItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => FullscreenAnnouncementScreen(
          items: [item],
          onAck: (it) async {
            await ref
                .read(residentCabinetServiceProvider)
                .ackAnnouncement(it.id);
          },
        ),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final items = _feed?.items ?? const <ResidentAnnouncementItem>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Объявления УК'),
        actions: [
          IosCircleIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Обновить',
            onPressed: _load,
          ),
          const SizedBox(width: 10),
        ],
      ),
      body: Center(
        child: IosAdaptiveBody(
          maxWidth: 780,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? IosEmptyState(
                      icon: Icons.error_outline_rounded,
                      iconColor: AppTheme.red(context),
                      title: 'Не удалось загрузить объявления',
                      subtitle: _error!,
                      action: FilledButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Повторить'),
                      ),
                    )
                  : items.isEmpty
                      ? const IosEmptyState(
                          icon: Icons.notifications_none_rounded,
                          title: 'Активных объявлений нет',
                          subtitle:
                              'Когда управляющая компания опубликует важное сообщение, оно появится здесь.',
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                            itemCount: items.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (_, idx) {
                              final item = items[idx];
                              final color = _priorityColor(item.priority);
                              return IosGlassCard(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => _openDetail(item),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            IosSquircleIcon(
                                              icon: item.priority == 'urgent'
                                                  ? Icons.campaign_rounded
                                                  : Icons
                                                      .notifications_active_rounded,
                                              color: color,
                                              size: 36,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                item.title,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 16,
                                                ),
                                              ),
                                            ),
                                            IosStatusPill(
                                              label: _priorityLabel(
                                                  item.priority),
                                              color: color,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          item.body,
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            height: 1.4,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Row(
                                          children: [
                                            if (item.isPersonal) ...[
                                              const IosStatusPill(
                                                label: 'Личное',
                                                color: Color(0xFF5856D6),
                                              ),
                                              const SizedBox(width: 6),
                                            ],
                                            Expanded(
                                              child: Text(
                                                'Действует до ${_fmtDate(item.expiresAt)}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: cs.onSurface
                                                      .withAlpha(140),
                                                ),
                                              ),
                                            ),
                                            Text(
                                              'Открыть',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: AppTheme.accent(context),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ),
    );
  }
}
