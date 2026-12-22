/// Модальная форма передачи показаний жильцом (`/jkh`).
///
/// Поддерживает Т1/Т2/Т3 по тарифности, живой расчёт расхода Δ на [MeterNumber]
/// (без `double`), строгий запрет ввода меньше предыдущего (без rollover),
/// баннер окна приёма и success-анимацию после успешной отправки.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/resident_meter_models.dart';
import '../services/resident_meter_service.dart';
import '../utils/app_theme.dart';
import '../utils/meter_number.dart';

Future<ResidentMeterValue?> showResidentMeterSubmitSheet(
  BuildContext context, {
  required ResidentMeterItem meter,
  required String windowMessage,
}) {
  return showModalBottomSheet<ResidentMeterValue>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTheme.sheetCornerRadius),
      ),
    ),
    builder: (_) => ResidentMeterSubmitSheet(
      meter: meter,
      windowMessage: windowMessage,
    ),
  );
}

class ResidentMeterSubmitSheet extends ConsumerStatefulWidget {
  final ResidentMeterItem meter;
  final String windowMessage;

  const ResidentMeterSubmitSheet({
    super.key,
    required this.meter,
    required this.windowMessage,
  });

  @override
  ConsumerState<ResidentMeterSubmitSheet> createState() =>
      _ResidentMeterSubmitSheetState();
}

class _ResidentMeterSubmitSheetState
    extends ConsumerState<ResidentMeterSubmitSheet> {
  late ResidentMeterResource _resource;
  final _t1Ctrl = TextEditingController();
  final _t2Ctrl = TextEditingController();
  final _t3Ctrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  bool _submitting = false;
  String? _submitError;
  ResidentMeterValue? _savedValue;

  @override
  void initState() {
    super.initState();
    _resource = widget.meter.primaryResource ??
        const ResidentMeterResource(
          id: 0,
          resource: 'cold_water',
          resourceLabel: 'Холодная вода',
        );
    _t1Ctrl.addListener(_onChanged);
    _t2Ctrl.addListener(_onChanged);
    _t3Ctrl.addListener(_onChanged);
  }

  @override
  void dispose() {
    _t1Ctrl.dispose();
    _t2Ctrl.dispose();
    _t3Ctrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) {
      setState(() => _submitError = null);
    }
  }

  int get _tariffCount => widget.meter.effectiveTariffCountFor(_resource);

  MeterNumber? get _coeff => _resource.resource == 'electricity'
      ? MeterNumber.tryParse(widget.meter.transformationCoeff, maxFrac: 2)
      : null;

  ({MeterNumber? parsed, MeterNumber? delta, String? error, bool empty}) _eval(
    String raw,
    String? prevRaw,
    String label,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (parsed: null, delta: null, error: null, empty: true);
    }
    final parsed = MeterNumber.tryParse(trimmed);
    if (parsed == null) {
      return (
        parsed: null,
        delta: null,
        error: '$label: введите корректное число',
        empty: false,
      );
    }
    try {
      final delta = MeterNumber.computeResidentDelta(
        previous: MeterNumber.tryParse(prevRaw),
        current: parsed,
        coeff: _coeff,
        volumeMode: widget.meter.autoCalcVolume,
      );
      return (parsed: parsed, delta: delta, error: null, empty: false);
    } on MeterDeltaError catch (e) {
      return (parsed: parsed, delta: null, error: '$label: ${e.message}', empty: false);
    }
  }

  Future<void> _submit(
    MeterNumber v1,
    MeterNumber? v2,
    MeterNumber? v3,
  ) async {
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      final saved = await ref.read(residentMeterServiceProvider).submitValue(
            widget.meter.id,
            meterResourceId: _resource.id > 0 ? _resource.id : null,
            resource: _resource.resource,
            valueT1: v1.toApiString(),
            valueT2: v2?.toApiString(),
            valueT3: v3?.toApiString(),
            note: _noteCtrl.text,
          );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _savedValue = saved;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = extractResidentMeterError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_savedValue != null) {
      return _buildSuccessView(context, _savedValue!);
    }

    final cs = Theme.of(context).colorScheme;
    final green = AppTheme.green(context);
    final orange = AppTheme.orange(context);
    final red = AppTheme.red(context);
    final unit = _resource.shortUnit;
    final previous = _resource.previousReading(
      DateTime.now(),
      history: widget.meter.recentValues,
    );

    final e1 = _eval(
      _t1Ctrl.text,
      previous.t1,
      _tariffCount > 1 ? 'Т1' : 'Показание',
    );
    final e2 = _tariffCount >= 2
        ? _eval(_t2Ctrl.text, previous.t2, 'Т2')
        : (parsed: null, delta: null, error: null, empty: false);
    final e3 = _tariffCount >= 3
        ? _eval(_t3Ctrl.text, previous.t3, 'Т3')
        : (parsed: null, delta: null, error: null, empty: false);

    final errors = <String>[
      if (e1.error != null) e1.error!,
      if (e2.error != null) e2.error!,
      if (e3.error != null) e3.error!,
    ];

    final missing = e1.empty ||
        (_tariffCount >= 2 && e2.empty) ||
        (_tariffCount >= 3 && e3.empty);

    MeterNumber? totalDelta;
    for (final d in [e1.delta, e2.delta, e3.delta]) {
      if (d != null) {
        totalDelta = totalDelta == null ? d : totalDelta + d;
      }
    }

    final canSend = !_submitting && !missing && errors.isEmpty && e1.parsed != null;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: cs.onSurface.withAlpha(45),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _resource.resourceLabel,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Счётчик № ${widget.meter.serialNumber}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurface.withAlpha(155),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),

            if (widget.meter.resources.length > 1) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final r in widget.meter.resources)
                    ChoiceChip(
                      label: Text(r.resourceLabel),
                      selected: r.id == _resource.id,
                      onSelected: (_) => setState(() => _resource = r),
                    ),
                ],
              ),
            ],

            if (widget.windowMessage.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.accent(context).withAlpha(18),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_month_rounded,
                      size: 16,
                      color: AppTheme.accent(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.windowMessage,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurface.withAlpha(200),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (widget.meter.verificationWarning != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: orange.withAlpha(22),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(
                  widget.meter.verificationWarning!,
                  style: TextStyle(
                    fontSize: 12,
                    color: orange,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],

            const SizedBox(height: 12),

            if (previous.t1 != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Предыдущее (${ResidentMeterUiHelper.formatDateRu(previous.date)}): '
                  '${ResidentMeterUiHelper.displayNumber(previous.t1)}'
                  '${_tariffCount >= 2 && previous.t2 != null ? ' · Т2 ${ResidentMeterUiHelper.displayNumber(previous.t2)}' : ''}'
                  '${_tariffCount >= 3 && previous.t3 != null ? ' · Т3 ${ResidentMeterUiHelper.displayNumber(previous.t3)}' : ''}'
                  ' $unit',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),

            TextField(
              key: const Key('resident_submit_t1_field'),
              controller: _t1Ctrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              autofocus: true,
              decoration: InputDecoration(
                labelText: _tariffCount > 1
                    ? 'Текущее показание Т1 (день), $unit'
                    : 'Текущее показание ($unit)',
                suffixText: unit,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),

            if (_tariffCount >= 2) ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('resident_submit_t2_field'),
                controller: _t2Ctrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Текущее показание Т2 (ночь), $unit',
                  suffixText: unit,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],

            if (_tariffCount >= 3) ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('resident_submit_t3_field'),
                controller: _t3Ctrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Текущее показание Т3 (полупик), $unit',
                  suffixText: unit,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],

            if (totalDelta != null && errors.isEmpty) ...[
              const SizedBox(height: 10),
              Container(
                key: const Key('resident_submit_delta_box'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: green.withAlpha(22),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: green.withAlpha(90)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.trending_up_rounded, color: green, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Расход за период: ${totalDelta.toDisplayString()} $unit',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: green,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (errors.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                key: const Key('resident_submit_error_banner'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: red.withAlpha(22),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: red.withAlpha(100)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final err in errors)
                      Text(
                        err,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: red,
                        ),
                      ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: InputDecoration(
                labelText: 'Комментарий (необязательно)',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),

            if (_submitError != null) ...[
              const SizedBox(height: 10),
              Text(
                _submitError!,
                style: TextStyle(
                  color: red,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],

            const SizedBox(height: 16),

            FilledButton.icon(
              key: const Key('resident_submit_send_btn'),
              onPressed:
                  canSend ? () => _submit(e1.parsed!, e2.parsed, e3.parsed) : null,
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: Text(
                _submitting ? 'Отправка…' : 'Передать показания',
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuccessView(BuildContext context, ResidentMeterValue saved) {
    final green = AppTheme.green(context);
    final unit = _resource.shortUnit;
    return Padding(
      key: const Key('resident_submit_success_view'),
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.4, end: 1.0),
            duration: const Duration(milliseconds: 350),
            curve: Curves.elasticOut,
            builder: (_, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: green.withAlpha(28),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_circle_rounded, color: green, size: 46),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Показания приняты!',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            '${saved.formatValues(tariffCount: _tariffCount)} $unit'
            '${saved.totalDelta != null ? '  (расход +${saved.totalDelta!.toDisplayString()} $unit)' : ''}',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: green,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('resident_submit_done_btn'),
            onPressed: () => Navigator.of(context).pop(saved),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text('Готово'),
          ),
        ],
      ),
    );
  }
}
