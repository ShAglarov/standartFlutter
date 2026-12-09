/// Карточка счётчика жильца в стиле iOS Liquid Glass:
/// иконка ресурса, заводской номер, «Поверка до …» со светофором,
/// последнее показание, раскрываемая мини-история и кнопка «Передать показания».
library;

import 'package:flutter/material.dart';

import '../models/resident_meter_models.dart';
import '../utils/app_theme.dart';
import 'ios_ui.dart';

class ResidentMeterCard extends StatefulWidget {
  final ResidentMeterItem meter;
  final VoidCallback? onSubmitTap;

  const ResidentMeterCard({
    super.key,
    required this.meter,
    this.onSubmitTap,
  });

  @override
  State<ResidentMeterCard> createState() => _ResidentMeterCardState();
}

class _ResidentMeterCardState extends State<ResidentMeterCard> {
  bool _historyExpanded = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.meter;
    final cs = Theme.of(context).colorScheme;
    final res = m.primaryResource;
    final resCode = res?.resource ?? 'cold_water';
    final resColor = ResidentMeterUiHelper.resourceColor(resCode);
    final unit = res?.shortUnit ?? '';
    final tariffCount = res != null ? m.effectiveTariffCountFor(res) : 1;

    final (verColor, verLabel) = _verificationBadge(context, m);

    final latest = res?.latestValue;
    final String latestText;
    final String latestDateText;
    if (latest != null) {
      latestText = '${latest.formatValues(tariffCount: tariffCount)} $unit';
      latestDateText =
          'от ${ResidentMeterUiHelper.formatDateRu(latest.readingDate)}';
    } else if (res?.baseValueT1 != null) {
      latestText =
          '${ResidentMeterUiHelper.displayNumber(res!.baseValueT1)} $unit';
      latestDateText = 'стартовое';
    } else {
      latestText = 'Нет показаний';
      latestDateText = '';
    }

    return IosGlassCard(
      key: Key('resident_meter_card_${m.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IosSquircleIcon(
                icon: ResidentMeterUiHelper.resourceIcon(resCode),
                color: resColor,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      res?.resourceLabel ??
                          ResidentMeterUiHelper.resourceLabel(resCode),
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '№ ${m.serialNumber}'
                      '${m.brand.isNotEmpty ? ' · ${m.brand} ${m.model}' : ''}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: cs.onSurface.withAlpha(155),
                      ),
                    ),
                    if (m.accountNumber != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        'Л/С ${m.accountNumber}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurface.withAlpha(130),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // ── Светофор поверки ──
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              IosStatusPill(
                label: verLabel,
                color: verColor,
                showDot: m.verificationStatus == 'expired' ||
                    m.verificationStatus == 'expiring',
              ),
              if (tariffCount > 1)
                IosStatusPill(
                  label: '$tariffCount тарифа',
                  color: AppTheme.accent(context),
                ),
            ],
          ),

          const SizedBox(height: 12),

          // ── Последнее показание ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: cs.onSurface.withAlpha(10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Последнее показание',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurface.withAlpha(140),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        latestText,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ],
                  ),
                ),
                if (latestDateText.isNotEmpty)
                  Text(
                    latestDateText,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withAlpha(150),
                    ),
                  ),
              ],
            ),
          ),

          if (m.verificationWarning != null) ...[
            const SizedBox(height: 8),
            Text(
              m.verificationWarning!,
              style: TextStyle(
                fontSize: 12,
                color: AppTheme.orange(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],

          const SizedBox(height: 12),

          // ── Кнопка передачи или причина блокировки ──
          if (m.canSubmit)
            FilledButton.icon(
              key: Key('resident_meter_submit_btn_${m.id}'),
              onPressed: widget.onSubmitTap,
              style: FilledButton.styleFrom(
                backgroundColor: resColor,
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              icon: const Icon(Icons.edit_note_rounded, size: 19),
              label: const Text(
                'Передать показания',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            )
          else if (m.cannotSubmitReason != null)
            Container(
              key: Key('resident_meter_blocked_reason_${m.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.orange(context).withAlpha(20),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: AppTheme.orange(context).withAlpha(80),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.lock_clock_rounded,
                    size: 16,
                    color: AppTheme.orange(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      m.cannotSubmitReason!,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withAlpha(210),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // ── Мини-история ──
          if (m.recentValues.isNotEmpty) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: () => setState(() => _historyExpanded = !_historyExpanded),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 15,
                      color: cs.onSurface.withAlpha(140),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'История показаний (${m.recentValues.length})',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface.withAlpha(165),
                        ),
                      ),
                    ),
                    Icon(
                      _historyExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: cs.onSurface.withAlpha(140),
                    ),
                  ],
                ),
              ),
            ),
            if (_historyExpanded)
              Column(
                children: [
                  for (final v in m.recentValues)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              ResidentMeterUiHelper.formatPeriodRu(v.period),
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurface.withAlpha(160),
                              ),
                            ),
                          ),
                          Text(
                            '${v.formatValues(tariffCount: tariffCount)} $unit',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (v.totalDelta != null) ...[
                            const SizedBox(width: 8),
                            Text(
                              '+${v.totalDelta!.toDisplayString()}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.green(context),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  (Color, String) _verificationBadge(BuildContext context, ResidentMeterItem m) {
    final dateRu = ResidentMeterUiHelper.formatDateRu(m.nextVerificationDate);
    switch (m.verificationStatus) {
      case 'ok':
        return (
          AppTheme.green(context),
          m.nextVerificationDate != null ? 'Поверка до $dateRu' : 'Поверка ОК',
        );
      case 'expiring':
        return (
          AppTheme.orange(context),
          m.nextVerificationDate != null
              ? 'Поверка скоро: до $dateRu'
              : 'Истекает поверка',
        );
      case 'expired':
        return (
          AppTheme.red(context),
          m.nextVerificationDate != null
              ? 'Поверка истекла $dateRu'
              : 'Поверка просрочена',
        );
      default:
        return (Colors.blueGrey, 'Дата поверки не указана');
    }
  }
}
