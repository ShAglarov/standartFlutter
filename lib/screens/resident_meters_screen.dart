/// Экран «Счётчики и показания» в кабинете жильца (`/jkh`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/resident_meter_models.dart';
import '../services/resident_meter_service.dart';
import '../utils/app_theme.dart';
import '../widgets/ios_ui.dart';
import '../widgets/resident_meter_card.dart';
import '../widgets/resident_meter_submit_sheet.dart';

class ResidentMetersScreen extends ConsumerStatefulWidget {
  const ResidentMetersScreen({super.key});

  @override
  ConsumerState<ResidentMetersScreen> createState() =>
      _ResidentMetersScreenState();
}

class _ResidentMetersScreenState extends ConsumerState<ResidentMetersScreen> {
  ResidentMetersOverview? _overview;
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
      final data = await ref.read(residentMeterServiceProvider).getMyMeters();
      if (!mounted) return;
      setState(() {
        _overview = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = extractResidentMeterError(e);
      });
    }
  }

  Future<void> _openSubmit(ResidentMeterItem meter) async {
    final saved = await showResidentMeterSubmitSheet(
      context,
      meter: meter,
      windowMessage: _overview?.windowMessage ?? '',
    );
    if (saved != null && mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final overview = _overview;
    final green = AppTheme.green(context);
    final orange = AppTheme.orange(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Счётчики и показания'),
        actions: [
          IosCircleIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Обновить',
            onPressed: _load,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: IosAdaptiveBody(
        maxWidth: 780,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? IosEmptyState(
                    icon: Icons.error_outline_rounded,
                    iconColor: AppTheme.red(context),
                    title: 'Не удалось загрузить счётчики',
                    subtitle: _error!,
                    action: FilledButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Повторить'),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                      children: [
                        if (overview != null &&
                            overview.windowMessage.isNotEmpty)
                          IosGlassCard(
                            key: const Key('resident_meters_window_banner'),
                            margin: const EdgeInsets.only(bottom: 14),
                            tintColor: (overview.isInWindow &&
                                    overview.residentSubmissionEnabled)
                                ? green
                                : orange,
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                IosSquircleIcon(
                                  icon: (overview.isInWindow &&
                                          overview.residentSubmissionEnabled)
                                      ? Icons.event_available_rounded
                                      : Icons.event_busy_rounded,
                                  color: (overview.isInWindow &&
                                          overview.residentSubmissionEnabled)
                                      ? green
                                      : orange,
                                  size: 36,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (overview.isInWindow &&
                                                overview.residentSubmissionEnabled)
                                            ? 'Приём показаний открыт'
                                            : 'Приём показаний закрыт',
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        overview.windowMessage,
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (overview == null || overview.items.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 32),
                            child: IosEmptyState(
                              icon: Icons.speed_rounded,
                              iconColor: Colors.blueGrey,
                              title: 'Счётчики не найдены',
                              subtitle:
                                  'По вашему лицевому счёту пока нет зарегистрированных индивидуальных приборов учёта.',
                            ),
                          )
                        else
                          for (final meter in overview.items)
                            ResidentMeterCard(
                              meter: meter,
                              onSubmitTap: meter.canSubmit
                                  ? () => _openSubmit(meter)
                                  : null,
                            ),
                      ],
                    ),
                  ),
      ),
    );
  }
}
