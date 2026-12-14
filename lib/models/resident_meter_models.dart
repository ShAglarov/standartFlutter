/// Модели счётчиков и показаний для кабинета жильца (`/jkh`).
library;

import 'package:flutter/material.dart';

import '../utils/meter_number.dart';

int? _asInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString());
}

String? _asStr(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

bool _asBool(dynamic v, {bool fallback = false}) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  return fallback;
}

class ResidentMeterUiHelper {
  ResidentMeterUiHelper._();

  static String resourceLabel(String code) => switch (code) {
        'cold_water' => 'Холодная вода',
        'hot_water' => 'Горячая вода',
        'electricity' => 'Электроэнергия',
        'gas' => 'Газ',
        'heat' || 'heating' => 'Тепловая энергия',
        'wastewater' => 'Сточные воды',
        _ => code,
      };

  static String defaultUnit(String code) => switch (code) {
        'cold_water' || 'hot_water' || 'gas' || 'wastewater' => 'м³',
        'electricity' => 'кВт·ч',
        'heat' || 'heating' => 'Гкал',
        _ => '',
      };

  static IconData resourceIcon(String code) => switch (code) {
        'cold_water' => Icons.water_drop_rounded,
        'hot_water' => Icons.hot_tub_rounded,
        'electricity' => Icons.bolt_rounded,
        'gas' => Icons.local_fire_department_rounded,
        'heat' || 'heating' => Icons.thermostat_rounded,
        'wastewater' => Icons.waves_rounded,
        _ => Icons.speed_rounded,
      };

  static Color resourceColor(String code) => switch (code) {
        'cold_water' => const Color(0xFF0A84FF),
        'hot_water' => const Color(0xFFFF453A),
        'electricity' => const Color(0xFFFF9F0A),
        'gas' => const Color(0xFF00C7BE),
        'heat' || 'heating' => const Color(0xFFFF375F),
        'wastewater' => const Color(0xFF5E5CE6),
        _ => const Color(0xFF8E8E93),
      };

  static String formatDateRu(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '$dd.$mm.${d.year}';
  }

  static String formatPeriodRu(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const months = [
      'Январь',
      'Февраль',
      'Март',
      'Апрель',
      'Май',
      'Июнь',
      'Июль',
      'Август',
      'Сентябрь',
      'Октябрь',
      'Ноябрь',
      'Декабрь',
    ];
    return '${months[d.month - 1]} ${d.year}';
  }

  static String displayNumber(String? raw) {
    if (raw == null || raw.isEmpty) return '—';
    final n = MeterNumber.tryParse(raw);
    return n != null ? n.toDisplayString() : raw.replaceAll('.', ',');
  }
}

class ResidentMeterValue {
  final int id;
  final int meterId;
  final int meterResourceId;
  final String? resource;
  final String? period;
  final String? readingDate;
  final String readingType;
  final String valueT1;
  final String? valueT2;
  final String? valueT3;
  final String? deltaT1;
  final String? deltaT2;
  final String? deltaT3;
  final String source;
  final List<String> anomalyFlags;

  const ResidentMeterValue({
    required this.id,
    required this.meterId,
    required this.meterResourceId,
    this.resource,
    this.period,
    this.readingDate,
    this.readingType = 'current',
    required this.valueT1,
    this.valueT2,
    this.valueT3,
    this.deltaT1,
    this.deltaT2,
    this.deltaT3,
    this.source = 'resident',
    this.anomalyFlags = const [],
  });

  factory ResidentMeterValue.fromJson(Map<String, dynamic> json) {
    return ResidentMeterValue(
      id: _asInt(json['id']) ?? 0,
      meterId: _asInt(json['meter_id']) ?? 0,
      meterResourceId: _asInt(json['meter_resource_id']) ?? 0,
      resource: _asStr(json['resource']),
      period: _asStr(json['period']),
      readingDate: _asStr(json['reading_date']),
      readingType: _asStr(json['reading_type']) ?? 'current',
      valueT1: _asStr(json['value_t1']) ?? '0',
      valueT2: _asStr(json['value_t2']),
      valueT3: _asStr(json['value_t3']),
      deltaT1: _asStr(json['delta_t1']),
      deltaT2: _asStr(json['delta_t2']),
      deltaT3: _asStr(json['delta_t3']),
      source: _asStr(json['source']) ?? 'api',
      anomalyFlags: (json['anomaly_flags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  String formatValues({int tariffCount = 1}) {
    final t1 = ResidentMeterUiHelper.displayNumber(valueT1);
    if (tariffCount <= 1 || (valueT2 == null && valueT3 == null)) {
      return t1;
    }
    final parts = <String>['Т1 $t1'];
    if (valueT2 != null) {
      parts.add('Т2 ${ResidentMeterUiHelper.displayNumber(valueT2)}');
    }
    if (tariffCount >= 3 && valueT3 != null) {
      parts.add('Т3 ${ResidentMeterUiHelper.displayNumber(valueT3)}');
    }
    return parts.join(' · ');
  }

  MeterNumber? get totalDelta {
    MeterNumber? sum;
    for (final raw in [deltaT1, deltaT2, deltaT3]) {
      final p = MeterNumber.tryParse(raw);
      if (p != null) sum = sum == null ? p : sum + p;
    }
    return sum;
  }
}

class ResidentMeterResource {
  final int id;
  final String resource;
  final String resourceLabel;
  final String effectiveUnitLabel;
  final bool isPrimary;
  final String? baseValueT1;
  final String? baseValueT2;
  final String? baseValueT3;
  final String? baseReadingDate;
  final ResidentMeterValue? latestValue;
  final ResidentMeterValue? previousValue;
  final String? previousForPeriod;

  const ResidentMeterResource({
    required this.id,
    required this.resource,
    required this.resourceLabel,
    this.effectiveUnitLabel = '',
    this.isPrimary = false,
    this.baseValueT1,
    this.baseValueT2,
    this.baseValueT3,
    this.baseReadingDate,
    this.latestValue,
    this.previousValue,
    this.previousForPeriod,
  });

  factory ResidentMeterResource.fromJson(Map<String, dynamic> json) {
    final res = _asStr(json['resource']) ?? 'cold_water';
    final latestRaw = json['latest_value'];
    final previousRaw = json['previous_value'];
    final unitCode = _asStr(json['effective_unit_code']) ?? _asStr(json['unit_code']);
    return ResidentMeterResource(
      id: _asInt(json['id']) ?? 0,
      resource: res,
      resourceLabel: _asStr(json['resource_label']) ??
          ResidentMeterUiHelper.resourceLabel(res),
      effectiveUnitLabel: _asStr(json['effective_unit_label']) ??
          (unitCode == '112' ? 'л' : ResidentMeterUiHelper.defaultUnit(res)),
      isPrimary: _asBool(json['is_primary']),
      baseValueT1: _asStr(json['base_value_t1']),
      baseValueT2: _asStr(json['base_value_t2']),
      baseValueT3: _asStr(json['base_value_t3']),
      baseReadingDate: _asStr(json['base_reading_date']),
      latestValue: latestRaw is Map<String, dynamic>
          ? ResidentMeterValue.fromJson(latestRaw)
          : null,
      previousValue: previousRaw is Map<String, dynamic>
          ? ResidentMeterValue.fromJson(previousRaw)
          : null,
      previousForPeriod: _asStr(json['previous_for_period']),
    );
  }

  /// При исправлении текущего месяца расход считается от предыдущего
  /// периода. Пустой ответ сервера тоже значим — это первое показание.
  ({String? date, String? t1, String? t2, String? t3}) previousReading(
    DateTime date, {
    Iterable<ResidentMeterValue> history = const [],
  }) {
    final period = DateTime(date.year, date.month);
    final serverPeriod = DateTime.tryParse(previousForPeriod ?? '');
    final useServer = serverPeriod == period;
    ResidentMeterValue? value;
    if (useServer) {
      value = previousValue;
    } else {
      // История приходит по убыванию периода, даты и ID. Внутри
      // одного месяца контрольное приоритетнее текущего.
      const priority = ['base', 'verification', 'current', 'control'];
      DateTime? bestMonth;
      ResidentMeterValue? sameMonthBase;
      for (final v in [?latestValue, ...history]) {
        if (v.meterResourceId != id) continue;
        final d = DateTime.tryParse(v.period ?? v.readingDate ?? '');
        if (d == null) continue;
        final month = DateTime(d.year, d.month);
        if (month == period && v.readingType == 'base') sameMonthBase ??= v;
        if (!month.isBefore(period)) continue;
        if (bestMonth == null ||
            month.isAfter(bestMonth) ||
            (month == bestMonth &&
                priority.indexOf(v.readingType) >
                    priority.indexOf(value!.readingType))) {
          value = v;
          bestMonth = month;
        }
      }
      value ??= sameMonthBase;
    }
    final base = DateTime.tryParse(baseReadingDate ?? '');
    final useBase = !useServer && value == null &&
        (base == null || !DateTime(base.year, base.month).isAfter(period));
    return (
      date: useBase ? baseReadingDate : value?.readingDate,
      t1: useBase ? baseValueT1 : value?.valueT1,
      t2: useBase ? baseValueT2 : value?.valueT2,
      t3: useBase ? baseValueT3 : value?.valueT3,
    );
  }

  String? get lastKnownT1 => latestValue?.valueT1 ?? baseValueT1;
  String? get lastKnownT2 => latestValue?.valueT2 ?? baseValueT2;
  String? get lastKnownT3 => latestValue?.valueT3 ?? baseValueT3;
  String? get lastKnownDate => latestValue?.readingDate ?? baseReadingDate;

  String get shortUnit {
    final l = effectiveUnitLabel.toLowerCase();
    if (l.contains('куб') && l.contains('метр')) return 'м³';
    if (l.contains('киловатт')) return 'кВт·ч';
    if (l.contains('гигакалор')) return 'Гкал';
    if (l.contains('гигаджоул')) return 'ГДж';
    if (l.contains('литр')) return 'л';
    return effectiveUnitLabel.isNotEmpty
        ? effectiveUnitLabel
        : ResidentMeterUiHelper.defaultUnit(resource);
  }
}

class ResidentMeterItem {
  final int id;
  final String serialNumber;
  final String brand;
  final String model;
  final int tariffCount;
  final String? transformationCoeff;
  final bool autoCalcVolume;
  final String? nextVerificationDate;
  final String verificationStatus; // ok | expiring | expired | unknown
  final int? daysUntilVerification;
  final int? accountId;
  final String? accountNumber;
  final String? locationName;
  final bool canSubmit;
  final String? cannotSubmitReason;
  final String? verificationWarning;
  final List<ResidentMeterResource> resources;
  final List<ResidentMeterValue> recentValues;

  const ResidentMeterItem({
    required this.id,
    required this.serialNumber,
    required this.brand,
    required this.model,
    this.tariffCount = 1,
    this.transformationCoeff,
    this.autoCalcVolume = false,
    this.nextVerificationDate,
    this.verificationStatus = 'unknown',
    this.daysUntilVerification,
    this.accountId,
    this.accountNumber,
    this.locationName,
    this.canSubmit = false,
    this.cannotSubmitReason,
    this.verificationWarning,
    this.resources = const [],
    this.recentValues = const [],
  });

  factory ResidentMeterItem.fromJson(Map<String, dynamic> json) {
    return ResidentMeterItem(
      id: _asInt(json['id']) ?? 0,
      serialNumber: _asStr(json['serial_number']) ?? '',
      brand: _asStr(json['brand']) ?? '',
      model: _asStr(json['model']) ?? '',
      tariffCount: _asInt(json['tariff_count']) ?? 1,
      transformationCoeff: _asStr(json['transformation_coeff']),
      autoCalcVolume: _asBool(json['auto_calc_volume']),
      nextVerificationDate: _asStr(json['next_verification_date']),
      verificationStatus: _asStr(json['verification_status']) ?? 'unknown',
      daysUntilVerification: _asInt(json['days_until_verification']),
      accountId: _asInt(json['account_id']),
      accountNumber: _asStr(json['account_number']),
      locationName: _asStr(json['location_name']),
      canSubmit: _asBool(json['can_submit']),
      cannotSubmitReason: _asStr(json['cannot_submit_reason']),
      verificationWarning: _asStr(json['verification_warning']),
      resources: (json['resources'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ResidentMeterResource.fromJson)
          .toList(),
      recentValues: (json['recent_values'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ResidentMeterValue.fromJson)
          .toList(),
    );
  }

  ResidentMeterResource? get primaryResource {
    if (resources.isEmpty) return null;
    for (final r in resources) {
      if (r.isPrimary) return r;
    }
    return resources.first;
  }

  int effectiveTariffCountFor(ResidentMeterResource r) =>
      r.resource == 'electricity' ? tariffCount.clamp(1, 3) : 1;
}

class ResidentMetersOverview {
  final String matchMode;
  final bool exactAccountMatch;
  final bool residentSubmissionEnabled;
  final int windowStartDay;
  final int windowEndDay;
  final bool isInWindow;
  final String windowMessage;
  final bool blockOnExpiredVerification;
  final int total;
  final List<ResidentMeterItem> items;

  const ResidentMetersOverview({
    this.matchMode = 'none',
    this.exactAccountMatch = false,
    this.residentSubmissionEnabled = true,
    this.windowStartDay = 15,
    this.windowEndDay = 25,
    this.isInWindow = false,
    this.windowMessage = '',
    this.blockOnExpiredVerification = false,
    this.total = 0,
    this.items = const [],
  });

  factory ResidentMetersOverview.fromJson(Map<String, dynamic> json) {
    final list = (json['items'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ResidentMeterItem.fromJson)
        .toList();
    return ResidentMetersOverview(
      matchMode: _asStr(json['match_mode']) ?? 'none',
      exactAccountMatch: _asBool(json['exact_account_match']),
      residentSubmissionEnabled:
          _asBool(json['resident_submission_enabled'], fallback: true),
      windowStartDay: _asInt(json['window_start_day']) ?? 15,
      windowEndDay: _asInt(json['window_end_day']) ?? 25,
      isInWindow: _asBool(json['is_in_window']),
      windowMessage: _asStr(json['window_message']) ?? '',
      blockOnExpiredVerification:
          _asBool(json['block_on_expired_verification']),
      total: _asInt(json['total']) ?? list.length,
      items: list,
    );
  }
}
