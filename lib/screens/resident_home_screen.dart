import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/incident_models.dart';
import '../models/resident_account_profile_models.dart';
import '../models/resident_models.dart';
import '../services/realtime_service.dart';
import '../services/resident_auth_service.dart';
import '../services/resident_cabinet_service.dart';
import '../services/token_refresh_service.dart';
import '../utils/app_theme.dart';
import '../utils/money_format.dart';
import '../widgets/ios_ui.dart';
import '../widgets/receipt_view.dart';
import 'fullscreen_announcement_screen.dart';
import 'resident_account_profile_screen.dart';
import 'resident_announcements_list_screen.dart';
import 'resident_debt_screen.dart';
import 'resident_incident_detail_screen.dart';
import 'resident_profile_screen.dart';

/// Провайдер для кэширования профиля жильца
class ResidentProfileNotifier extends Notifier<ResidentResponse?> {
  @override
  ResidentResponse? build() => null;
  void set(ResidentResponse? value) => state = value;
}

final residentProfileProvider =
    NotifierProvider<ResidentProfileNotifier, ResidentResponse?>(
  ResidentProfileNotifier.new,
);

/// Счётчик для принудительного обновления residentIncidentsProvider.
class _ResidentRefreshNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void increment() => state++;
}

final _residentRefreshTrigger = NotifierProvider<_ResidentRefreshNotifier, int>(
  _ResidentRefreshNotifier.new,
);

/// Провайдер для загрузки инцидентов жильца.
final residentIncidentsProvider =
    FutureProvider<List<IncidentResponse>>((ref) async {
  ref.watch(_residentRefreshTrigger);
  final authService = ref.watch(residentAuthServiceProvider);

  final rawList = await authService.getMyIncidents();
  return rawList.map((json) => IncidentResponse.fromJson(json)).toList();
});

/// Долг жильца. null — лицевой счёт не привязан.
final residentDebtProvider = FutureProvider<ResidentDebt?>((ref) async {
  ref.watch(_residentRefreshTrigger);
  return ref.watch(residentAuthServiceProvider).getMyDebt();
});

/// Экран жильца: при долге сначала красное предупреждение.
class ResidentGateScreen extends ConsumerStatefulWidget {
  const ResidentGateScreen({super.key});

  @override
  ConsumerState<ResidentGateScreen> createState() => _ResidentGateScreenState();
}

class _ResidentGateScreenState extends ConsumerState<ResidentGateScreen> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    final debtAsync = ref.watch(residentDebtProvider);

    final debt = debtAsync.asData?.value;
    if (_dismissed || debt == null || !debt.hasDebt) {
      return const ResidentHomeScreen();
    }
    return ResidentDebtScreen(
      debt: debt,
      onContinue: () => setState(() => _dismissed = true),
    );
  }
}

class ResidentHomeScreen extends ConsumerStatefulWidget {
  const ResidentHomeScreen({super.key});

  @override
  ConsumerState<ResidentHomeScreen> createState() => _ResidentHomeScreenState();
}

class _ResidentHomeScreenState extends ConsumerState<ResidentHomeScreen>
    with WidgetsBindingObserver {
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  int _selectedTab = 0; // 0 = Активные, 1 = Завершённые
  bool _openingReceipt = false;

  // Статус профиля лицевого счёта (для карточки «Мои данные и документы»)
  String? _ownerProfileStatus;
  String? _ownerProfileComment;

  // Координатор срочных объявлений: гарантированный показ на каждом входе/запуске
  // и при возврате из фона (с анти-спам интервалом 45 секунд).
  int _activeAnnouncementsCount = 0;
  bool _announcementDialogOpen = false;
  DateTime? _lastAnnouncementCheckAt;
  static const _resumeCooldown = Duration(seconds: 45);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadProfile();
    _loadOwnerProfileStatus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAndShowAnnouncements(force: true);
    });

    ref.read(tokenRefreshServiceProvider).start();
    ref.read(realtimeServiceProvider).connect();

    final realtime = ref.read(realtimeServiceProvider);
    _wsSub = realtime.messages.listen((msg) {
      final data = msg['data'] as Map<String, dynamic>?;
      if (data == null) return;
      final entityType = data['entity_type'] ?? msg['entity_type'];
      if (entityType == 'incident') {
        ref.read(_residentRefreshTrigger.notifier).increment();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _wsSub?.cancel();
    ref.read(tokenRefreshServiceProvider).stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(realtimeServiceProvider).reconnectNow();
      ref.invalidate(residentIncidentsProvider);
      ref.invalidate(residentDebtProvider);
      _loadProfile();
      _checkAndShowAnnouncements(force: false);
    }
  }

  Future<void> _checkAndShowAnnouncements({required bool force}) async {
    if (_announcementDialogOpen || !mounted) return;
    final now = DateTime.now();
    if (!force &&
        _lastAnnouncementCheckAt != null &&
        now.difference(_lastAnnouncementCheckAt!) < _resumeCooldown) {
      return;
    }
    _lastAnnouncementCheckAt = now;

    try {
      final svc = ref.read(residentCabinetServiceProvider);
      final feed = await svc.getActiveAnnouncements();
      if (!mounted) return;
      setState(() => _activeAnnouncementsCount = feed.totalActiveCount);

      final queue = feed.fullscreenQueue;
      if (queue.isEmpty || _announcementDialogOpen || !mounted) return;

      _announcementDialogOpen = true;
      try {
        await showGeneralDialog<bool>(
          context: context,
          barrierDismissible: false,
          barrierColor: Colors.black87,
          transitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (ctx, _, _) => FullscreenAnnouncementScreen(
            items: queue,
            onAck: (item) => svc.ackAnnouncement(item.id),
          ),
        );
      } finally {
        _announcementDialogOpen = false;
        _lastAnnouncementCheckAt = DateTime.now();
      }

      // Обновляем счётчик колокольчика после ознакомления.
      if (mounted) {
        try {
          final updated = await svc.getActiveAnnouncements();
          if (mounted) {
            setState(() => _activeAnnouncementsCount = updated.totalActiveCount);
          }
        } catch (_) {}
      }
    } catch (_) {
      // Тихий пропуск при отсутствии сети — не мешаем открытию главного экрана.
    }
  }

  Future<void> _loadProfile() async {
    try {
      final authService = ref.read(residentAuthServiceProvider);
      final profile = await authService.getMyProfile();
      ref.read(residentProfileProvider.notifier).set(profile);
    } catch (_) {}
  }

  Future<void> _loadOwnerProfileStatus() async {
    try {
      final bundle = await ref
          .read(residentCabinetServiceProvider)
          .getProfileBundle();
      if (!mounted) return;
      setState(() {
        _ownerProfileStatus = bundle?.profile.reviewStatus;
        _ownerProfileComment = bundle?.profile.adminComment;
      });
    } catch (_) {}
  }

  Future<void> _refreshAll() async {
    ref.invalidate(residentIncidentsProvider);
    ref.invalidate(residentDebtProvider);
    await _loadProfile();
    await _loadOwnerProfileStatus();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(residentProfileProvider);
    final incidentsAsync = ref.watch(residentIncidentsProvider);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Мой дом',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            if (profile != null && profile.displayAddress.isNotEmpty)
              Text(
                profile.displayAddress,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: cs.onSurface.withAlpha(145),
                ),
              ),
          ],
        ),
        actions: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              IosCircleIconButton(
                icon: Icons.notifications_outlined,
                iconColor: _activeAnnouncementsCount > 0
                    ? AppTheme.orange(context)
                    : null,
                tooltip: 'Объявления УК',
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ResidentAnnouncementsListScreen(),
                    ),
                  );
                  if (mounted) {
                    try {
                      final f = await ref
                          .read(residentCabinetServiceProvider)
                          .getActiveAnnouncements();
                      if (mounted) {
                        setState(
                            () => _activeAnnouncementsCount = f.totalActiveCount);
                      }
                    } catch (_) {}
                  }
                },
              ),
              if (_activeAnnouncementsCount > 0)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppTheme.red(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$_activeAnnouncementsCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 8),
          IosCircleIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Обновить',
            onPressed: _refreshAll,
          ),
          const SizedBox(width: 8),
          IosCircleIconButton(
            icon: Icons.person_outline_rounded,
            iconColor: AppTheme.accent(context),
            tooltip: 'Мой профиль',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const ResidentProfileScreen(),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: IosAdaptiveBody(
        maxWidth: 780,
        child: incidentsAsync.when(
          data: (incidents) {
            final active = incidents
                .where((inc) =>
                    inc.status != IncidentStatus.resolved &&
                    inc.status != IncidentStatus.closed)
                .toList();
            final completed = incidents
                .where((inc) =>
                    inc.status == IncidentStatus.resolved ||
                    inc.status == IncidentStatus.closed)
                .toList();
            final visibleList = _selectedTab == 0 ? active : completed;

            return RefreshIndicator(
              onRefresh: _refreshAll,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
                children: [
                  _buildDebtCard(),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: IosGlassCard(
                      child: IosNavTile(
                        icon: Icons.badge_rounded,
                        iconColor: _ownerProfileStatus == 'needs_correction'
                            ? AppTheme.red(context)
                            : AppTheme.accent(context),
                        title: 'Мои данные и документы',
                        subtitle: (_ownerProfileStatus == 'needs_correction' &&
                                _ownerProfileComment != null &&
                                _ownerProfileComment!.isNotEmpty)
                            ? 'Уточнение от УК: $_ownerProfileComment'
                            : 'Профиль лицевого счёта для начислений, справок и ГИС ЖКХ',
                        trailing: _ownerProfileStatus != null
                            ? IosStatusPill(
                                label: residentProfileStatusLabel(
                                    _ownerProfileStatus!),
                                color: residentProfileStatusColor(
                                    _ownerProfileStatus!),
                                showDot: _ownerProfileStatus == 'needs_correction' ||
                                    _ownerProfileStatus == 'draft',
                              )
                            : null,
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  const ResidentAccountProfileScreen(),
                            ),
                          );
                          if (mounted) _loadOwnerProfileStatus();
                        },
                      ),
                    ),
                  ),

                  // Нативный iOS Segmented Control вместо старого Material TabBar
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 14),
                    child: IosSegmentedControl<int>(
                      segments: {
                        0: 'Активные (${active.length})',
                        1: 'Завершённые (${completed.length})',
                      },
                      selected: _selectedTab,
                      onChanged: (v) => setState(() => _selectedTab = v),
                    ),
                  ),

                  if (visibleList.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 32),
                      child: IosEmptyState(
                        icon: _selectedTab == 0
                            ? Icons.check_circle_outline_rounded
                            : Icons.history_rounded,
                        iconColor: _selectedTab == 0
                            ? AppTheme.green(context)
                            : cs.onSurface.withAlpha(120),
                        title: _selectedTab == 0
                            ? 'Нет активных инцидентов'
                            : 'Нет завершённых инцидентов',
                        subtitle: _selectedTab == 0
                            ? 'Всё работает в штатном режиме'
                            : 'Завершённые заявки по вашему дому появятся здесь',
                      ),
                    )
                  else
                    for (final inc in visibleList)
                      _ResidentIncidentCard(
                        incident: inc,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ResidentIncidentDetailScreen(
                              incidentId: inc.id,
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => IosEmptyState(
            icon: Icons.error_outline_rounded,
            iconColor: AppTheme.red(context),
            title: 'Не удалось загрузить данные',
            subtitle: '$err',
            action: FilledButton.icon(
              onPressed: _refreshAll,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Повторить'),
            ),
          ),
        ),
      ),
    );
  }

  /// Карточка баланса (долг / переплата / оплачено) в стиле iOS 27.2.1.
  Widget _buildDebtCard() {
    final debt = ref.watch(residentDebtProvider).asData?.value;
    if (debt == null) return const SizedBox.shrink();
    if (!debt.hasDebt && debt.overpayment < 0.01 && debt.history.isEmpty) {
      return const SizedBox.shrink();
    }

    final cs = Theme.of(context).colorScheme;
    final hasDebt = debt.hasDebt;
    final hasOver = !hasDebt && debt.overpayment >= 0.01;
    final statusColor = hasDebt
        ? AppTheme.red(context)
        : (hasOver ? AppTheme.systemMint : AppTheme.green(context));
    final badgeLabel = hasDebt
        ? 'Задолженность'
        : (hasOver ? 'Переплата' : 'Оплачено');
    final amount = hasDebt ? debt.debt : (hasOver ? debt.overpayment : 0.0);

    return IosGlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      tintColor: statusColor,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IosSquircleIcon(
                icon: hasDebt
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_rounded,
                color: statusColor,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IosStatusPill(
                          label: badgeLabel,
                          color: statusColor,
                          showDot: hasDebt,
                        ),
                        if ((debt.accountNumber ?? '').isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Л/С ${debt.accountNumber}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurface.withAlpha(140),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      amount >= 0.01
                          ? formatRub(amount)
                          : 'Задолженности нет',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: hasDebt ? statusColor : cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (debt.debtPeriodLabel.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'За периоды: ${debt.debtPeriodLabel}',
              style: TextStyle(
                fontSize: 12.5,
                color: cs.onSurface.withAlpha(155),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: debt.history.isEmpty
                      ? null
                      : () => _showPaymentHistory(debt),
                  icon: const Icon(Icons.history_rounded, size: 18),
                  label: const Text('История'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: (debt.lastDocId == null || _openingReceipt)
                      ? null
                      : () => _openReceipt(debt.lastDocId!),
                  style: FilledButton.styleFrom(backgroundColor: statusColor),
                  icon: _openingReceipt
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.receipt_long_rounded, size: 18),
                  label: const Text(
                    'Чек',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// История платежей по периодам — iOS 27.2.1 modal bottom sheet.
  void _showPaymentHistory(ResidentDebt debt) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        return Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 640,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.82,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: theme.scaffoldBackgroundColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppTheme.sheetCornerRadius),
                ),
                border: Border(
                  top: BorderSide(
                    color: AppTheme.glassBorder(ctx),
                    width: 0.9,
                  ),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IosSheetHeader(
                    title: 'История платежей',
                    subtitle: 'Нажмите на месяц, чтобы открыть чек',
                    icon: Icons.history_rounded,
                    iconColor: AppTheme.accent(ctx),
                    onClose: () => Navigator.pop(ctx),
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      itemCount: debt.history.length,
                      itemBuilder: (ctx, index) {
                        final row = debt.history[index];
                        final isDebt = row.isDebt;
                        final pillColor = isDebt
                            ? AppTheme.red(ctx)
                            : (row.isOverpayment
                                ? AppTheme.systemMint
                                : AppTheme.green(ctx));
                        final statusLabel = isDebt
                            ? 'Долг ${formatRub(row.balance)}'
                            : (row.isOverpayment
                                ? 'Переплата ${formatRub(row.balance.abs())}'
                                : 'Закрыт');
                        final details = [
                          if (row.charged >= 0.01)
                            'Начисл.: ${formatRub(row.charged)}',
                          if (row.paid >= 0.01) 'Оплач.: ${formatRub(row.paid)}',
                        ].join(' · ');

                        return IosGlassCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          onTap: row.docId == null
                              ? null
                              : () {
                                  Navigator.pop(ctx);
                                  _openReceipt(row.docId!);
                                },
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              IosSquircleIcon(
                                icon: Icons.receipt_long_rounded,
                                color: pillColor,
                                size: 36,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      row.periodLabel,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: cs.onSurface,
                                      ),
                                    ),
                                    if (details.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        details,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: cs.onSurface.withAlpha(140),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              IosStatusPill(
                                label: statusLabel,
                                color: pillColor,
                              ),
                              if (row.docId != null) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: cs.onSurface.withAlpha(90),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Открывает единый чек по документу — точно такой же, как у кассира.
  Future<void> _openReceipt(int docId) async {
    if (_openingReceipt) return;
    setState(() => _openingReceipt = true);
    try {
      final data =
          await ref.read(residentAuthServiceProvider).getMyReceipt(docId);
      if (!mounted) return;
      setState(() => _openingReceipt = false);
      await ReceiptView.show(context, receiptData: data);
    } catch (e) {
      if (!mounted) return;
      setState(() => _openingReceipt = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Не удалось получить чек: $e'),
          backgroundColor: AppTheme.red(context),
        ),
      );
    }
  }
}

class _ResidentIncidentCard extends StatelessWidget {
  final IncidentResponse incident;
  final VoidCallback onTap;

  const _ResidentIncidentCard({required this.incident, required this.onTap});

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
      margin: const EdgeInsets.only(bottom: 10),
      onTap: onTap,
      padding: const EdgeInsets.all(15),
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
                    fontSize: 12,
                    color: cs.onSurface.withAlpha(135),
                  ),
                ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: cs.onSurface.withAlpha(90),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            incident.title ?? 'Инцидент №${incident.id}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: cs.onSurface,
            ),
          ),
          if (incident.boilerHouse?.address != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 15,
                  color: cs.onSurface.withAlpha(135),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Организация: ${incident.boilerHouse!.address}',
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurface.withAlpha(165),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          if (incident.description != null &&
              incident.description!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              incident.description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.35,
                color: cs.onSurface.withAlpha(155),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatDate(String isoDate) {
    try {
      final dt = DateTime.parse(isoDate).toLocal();
      final diff = DateTime.now().difference(dt);
      if (diff.inMinutes < 1) return 'только что';
      if (diff.inMinutes < 60) return '${diff.inMinutes} мин назад';
      if (diff.inHours < 24) return '${diff.inHours} ч назад';
      if (diff.inDays < 7) return '${diff.inDays} дн назад';
      return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year}';
    } catch (_) {
      return isoDate;
    }
  }
}
