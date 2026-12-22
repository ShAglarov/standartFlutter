import '../utils/money_format.dart';

double _toDouble(dynamic v, [double fallback = 0.0]) {
  if (v == null) return fallback;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().replaceAll(',', '.')) ?? fallback;
}

int _toInt(dynamic v, [int fallback = 0]) {
  if (v == null) return fallback;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? fallback;
}

double _round2(double v) => (v * 100.0).round() / 100.0;

// ═══ Модели чека об оплате (GET /residents/me/receipt/{doc_id}) ═══
// Полный паритет с ReceiptDataModel / PaymentPeriodDisplay в teploservice_flutter.

/// Строка оплаченного месяца в детализации чека.
class PaidMonthBreakdown {
  final String? periodDate;
  final String periodLabel;
  final String shortLabel;
  final double amount;
  final String status; // closed | partial | prior | advance | registry
  final double remaining;
  final String note;

  const PaidMonthBreakdown({
    this.periodDate,
    required this.periodLabel,
    required this.shortLabel,
    required this.amount,
    required this.status,
    this.remaining = 0.0,
    this.note = '',
  });

  factory PaidMonthBreakdown.fromJson(Map<String, dynamic> j) =>
      PaidMonthBreakdown(
        periodDate: j['period_date']?.toString(),
        periodLabel: (j['period_label'] ?? '—').toString(),
        shortLabel: (j['short_label'] ?? j['period_label'] ?? '—').toString(),
        amount: _toDouble(j['amount']),
        status: (j['status'] ?? 'closed').toString(),
        remaining: _toDouble(j['remaining']),
        note: (j['note'] ?? '').toString(),
      );
}

/// Один будущий месяц, покрытый переплатой (авансом).
class AdvanceCoveredMonth {
  final String? periodDate;
  final String periodLabel;
  final double amount;
  final bool isFull;

  const AdvanceCoveredMonth({
    this.periodDate,
    required this.periodLabel,
    required this.amount,
    this.isFull = true,
  });

  factory AdvanceCoveredMonth.fromJson(Map<String, dynamic> j) =>
      AdvanceCoveredMonth(
        periodDate: j['period_date']?.toString(),
        periodLabel: (j['period_label'] ?? '—').toString(),
        amount: _toDouble(j['amount']),
        isFull: j['is_full'] != false,
      );
}

/// Детализация переплаты (аванса) с точными месяцами.
class AdvanceBreakdown {
  final double amount;
  final double monthlyCharge;
  final int fullMonthsCount;
  final double remainder;
  final String? remainderPeriodDate;
  final String? remainderPeriodLabel;
  final String? remainderText;
  final String? targetPeriodDate;
  final String? targetPeriodLabel;
  final String? monthsLabel;
  final List<AdvanceCoveredMonth> coveredMonths;
  final String text;

  const AdvanceBreakdown({
    required this.amount,
    this.monthlyCharge = 0.0,
    this.fullMonthsCount = 0,
    this.remainder = 0.0,
    this.remainderPeriodDate,
    this.remainderPeriodLabel,
    this.remainderText,
    this.targetPeriodDate,
    this.targetPeriodLabel,
    this.monthsLabel,
    this.coveredMonths = const [],
    required this.text,
  });

  factory AdvanceBreakdown.fromJson(Map<String, dynamic> j) => AdvanceBreakdown(
        amount: _toDouble(j['amount']),
        monthlyCharge: _toDouble(j['monthly_charge']),
        fullMonthsCount: _toInt(j['full_months_count']),
        remainder: _toDouble(j['remainder']),
        remainderPeriodDate: j['remainder_period_date']?.toString(),
        remainderPeriodLabel: j['remainder_period_label']?.toString(),
        remainderText: j['remainder_text']?.toString(),
        targetPeriodDate: j['target_period_date']?.toString(),
        targetPeriodLabel: j['target_period_label']?.toString(),
        monthsLabel: j['months_label']?.toString(),
        coveredMonths: ((j['covered_months'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => AdvanceCoveredMonth.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        text: (j['text'] ?? '').toString(),
      );
}

/// Один месяц в едином блоке «Период оплаты».
class PaymentPeriodDisplayItem {
  final String? periodDate;
  final String periodLabel;
  final String displayLabel;
  final String shortLabel;
  final double amount;
  final String status; // prior | closed | partial | advance | registry
  final bool isAdvance;
  final double remaining;
  final String note;

  const PaymentPeriodDisplayItem({
    this.periodDate,
    required this.periodLabel,
    required this.displayLabel,
    required this.shortLabel,
    required this.amount,
    required this.status,
    this.isAdvance = false,
    this.remaining = 0.0,
    this.note = '',
  });

  factory PaymentPeriodDisplayItem.fromJson(Map<String, dynamic> j) {
    final pLbl = (j['period_label'] ?? '—').toString();
    final st = (j['status'] ?? 'closed').toString();
    return PaymentPeriodDisplayItem(
      periodDate: j['period_date']?.toString(),
      periodLabel: pLbl,
      displayLabel: (j['display_label'] ?? pLbl).toString(),
      shortLabel: (j['short_label'] ?? pLbl).toString(),
      amount: _toDouble(j['amount']),
      status: st,
      isAdvance: j['is_advance'] == true || st == 'advance',
      remaining: _toDouble(j['remaining']),
      note: (j['note'] ?? '').toString(),
    );
  }
}

/// Единый блок «Период оплаты» + помесячная расшифровка + остаток аванса.
class PaymentPeriodDisplay {
  final String header;
  final String? fromShort;
  final String? toShort;
  final bool allSameYear;
  final List<PaymentPeriodDisplayItem> items;
  final String? overpaymentPeriodDate;
  final String? overpaymentPeriodLabel;
  final double overpaymentAmount;
  final String? overpaymentText;

  const PaymentPeriodDisplay({
    required this.header,
    this.fromShort,
    this.toShort,
    this.allSameYear = false,
    required this.items,
    this.overpaymentPeriodDate,
    this.overpaymentPeriodLabel,
    this.overpaymentAmount = 0.0,
    this.overpaymentText,
  });

  bool get hasOverpayment =>
      overpaymentAmount >= 0.01 &&
      overpaymentText != null &&
      overpaymentText!.isNotEmpty;

  factory PaymentPeriodDisplay.fromJson(Map<String, dynamic> j) =>
      PaymentPeriodDisplay(
        header: (j['header'] ?? '').toString(),
        fromShort: j['from_short']?.toString(),
        toShort: j['to_short']?.toString(),
        allSameYear: j['all_same_year'] == true,
        items: ((j['items'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => PaymentPeriodDisplayItem.fromJson(
                  Map<String, dynamic>.from(e),
                ))
            .toList(),
        overpaymentPeriodDate: j['overpayment_period_date']?.toString(),
        overpaymentPeriodLabel: j['overpayment_period_label']?.toString(),
        overpaymentAmount: _toDouble(j['overpayment_amount']),
        overpaymentText: j['overpayment_text']?.toString(),
      );

  /// Fallback-построитель (для тестов и старых ответов сервера без payment_period_display).
  static PaymentPeriodDisplay? fromFallback({
    required List<PaidMonthBreakdown> paidMonths,
    required AdvanceBreakdown? advance,
    required double totalPaid,
  }) {
    String mmYy(DateTime d) =>
        '${d.month.toString().padLeft(2, '0')}.${d.year.toString().padLeft(4, '0')}';

    DateTime? parseIso(String? raw) {
      if (raw == null || raw.isEmpty) return null;
      final dt = DateTime.tryParse(raw.length >= 10 ? raw.substring(0, 10) : raw);
      return dt != null ? DateTime(dt.year, dt.month, 1) : null;
    }

    DateTime nextMonth(DateTime d) => DateTime(d.year, d.month + 1, 1);

    final rawItems = <({
      String? periodDate,
      String periodLabel,
      String monthName,
      String shortLabel,
      int? year,
      double amount,
      String status,
      bool isAdvance,
      double remaining,
      String note,
    })>[];
    final seenDates = <String>{};

    for (final m in paidMonths) {
      if (m.amount < 0.005) continue;
      final dt = parseIso(m.periodDate);
      if (m.periodDate != null) seenDates.add(m.periodDate!);
      final isAdv = m.status == 'advance';
      rawItems.add((
        periodDate: m.periodDate,
        periodLabel: m.periodLabel,
        monthName: dt != null ? monthsRu[dt.month] : m.periodLabel,
        shortLabel: m.shortLabel,
        year: dt?.year,
        amount: m.amount,
        status: m.status,
        isAdvance: isAdv,
        remaining: m.remaining,
        note: m.note.isNotEmpty
            ? m.note
            : (m.status == 'partial' && m.remaining >= 0.005
                ? 'частично, ост. ${formatRub(m.remaining)}'
                : (isAdv ? 'авансом' : '')),
      ));
    }

    if (advance != null) {
      for (final cm in advance.coveredMonths) {
        if (!cm.isFull || cm.amount < 0.005) continue;
        if (cm.periodDate != null && seenDates.contains(cm.periodDate!)) {
          continue;
        }
        final dt = parseIso(cm.periodDate);
        if (cm.periodDate != null) seenDates.add(cm.periodDate!);
        rawItems.add((
          periodDate: cm.periodDate,
          periodLabel: cm.periodLabel,
          monthName: dt != null ? monthsRu[dt.month] : cm.periodLabel,
          shortLabel: formatShortPeriodRu(cm.periodDate),
          year: dt?.year,
          amount: cm.amount,
          status: 'advance',
          isAdvance: true,
          remaining: 0.0,
          note: 'авансом',
        ));
      }
    }

    rawItems.sort((a, b) {
      final pa = a.status == 'prior' ? 0 : 1;
      final pb = b.status == 'prior' ? 0 : 1;
      if (pa != pb) return pa.compareTo(pb);
      return (a.periodDate ?? '').compareTo(b.periodDate ?? '');
    });

    final years = {for (final x in rawItems) if (x.year != null) x.year!};
    final datedCount = rawItems.where((x) => x.year != null).length;
    final useShortMonth = years.length == 1 && datedCount >= 2;

    final items = [
      for (final x in rawItems)
        PaymentPeriodDisplayItem(
          periodDate: x.periodDate,
          periodLabel: x.periodLabel,
          displayLabel: x.status == 'prior'
              ? 'Входящая задолженность'
              : (useShortMonth && x.year != null ? x.monthName : x.periodLabel),
          shortLabel: x.shortLabel,
          amount: x.amount,
          status: x.status,
          isAdvance: x.isAdvance,
          remaining: x.remaining,
          note: x.note,
        ),
    ];

    final fullDates = <DateTime>[];
    for (final x in rawItems) {
      if (x.status != 'closed' && x.status != 'advance') continue;
      final d = parseIso(x.periodDate);
      if (d != null && !fullDates.contains(d)) fullDates.add(d);
    }
    fullDates.sort();

    final runs = <(DateTime, DateTime)>[];
    for (final d in fullDates) {
      if (runs.isEmpty) {
        runs.add((d, d));
      } else {
        final prev = runs.last;
        if (nextMonth(prev.$2) == d) {
          runs[runs.length - 1] = (prev.$1, d);
        } else {
          runs.add((d, d));
        }
      }
    }

    final partialDates = <DateTime>[
      for (final x in rawItems)
        if (x.status == 'partial' && parseIso(x.periodDate) != null)
          parseIso(x.periodDate)!,
    ];
    final hasPrior = rawItems.any((x) => x.status == 'prior');
    final allAdvance = rawItems.isNotEmpty && rawItems.every((x) => x.isAdvance);
    final isAdvOnlyStmt = totalPaid < 0.005 && allAdvance;

    var header = '';
    if (runs.length == 1) {
      final (s, e) = runs.first;
      if (s == e) {
        final prefix = isAdvOnlyStmt ? 'Оплачено авансом за' : 'Оплачено за';
        final sfx = (allAdvance && !isAdvOnlyStmt) ? ', авансом' : '';
        header = '$prefix ${monthsRu[s.month]} ${s.year} (${mmYy(s)}$sfx)';
      } else {
        final prefix = isAdvOnlyStmt ? 'Оплачено авансом' : 'Оплачено';
        final sfx = (allAdvance && !isAdvOnlyStmt) ? ' (авансом)' : '';
        header = '$prefix от ${mmYy(s)} по ${mmYy(e)} включительно$sfx';
      }
    } else if (runs.length > 1) {
      final parts = [
        for (final (s, e) in runs)
          s == e ? mmYy(s) : 'от ${mmYy(s)} по ${mmYy(e)} включительно',
      ];
      final prefix = isAdvOnlyStmt ? 'Оплачено авансом:' : 'Оплачено:';
      header = '$prefix ${parts.join(', ')}';
    } else if (partialDates.isNotEmpty) {
      final p0 = partialDates.first;
      header = partialDates.length == 1
          ? 'Частичная оплата за ${monthsRu[p0.month]} ${p0.year} (${mmYy(p0)})'
          : 'Частичная оплата: ${partialDates.map(mmYy).join(', ')}';
    } else if (hasPrior) {
      header = 'Погашение входящей задолженности';
    }

    if (header.isNotEmpty && fullDates.isNotEmpty && partialDates.isNotEmpty) {
      header = '$header, частично ${partialDates.map(mmYy).join(', ')}';
    }
    if (header.isNotEmpty && fullDates.isNotEmpty && hasPrior) {
      header = '$header (+ входящий долг)';
    }

    var overpayAmt = 0.0;
    String? overpayDate;
    String? overpayLabel;
    String? overpayText;
    if (advance != null) {
      final remVal = _round2(advance.remainder);
      final hasCharge = advance.monthlyCharge >= 0.005;
      if (remVal >= 0.01) {
        overpayAmt = remVal;
        overpayDate = advance.remainderPeriodDate ?? advance.targetPeriodDate;
        overpayLabel = advance.remainderPeriodLabel;
        if (overpayLabel == null || overpayLabel.isEmpty) {
          final partialCm = advance.coveredMonths.where((c) => !c.isFull).toList();
          if (partialCm.isNotEmpty) {
            overpayLabel = partialCm.first.periodLabel;
            overpayDate ??= partialCm.first.periodDate;
          } else {
            overpayLabel = advance.targetPeriodLabel;
          }
        }
        final overpayDt = parseIso(overpayDate);
        final conflictsWithFull =
            overpayDt != null && fullDates.isNotEmpty && !overpayDt.isAfter(fullDates.last);
        final genLabel = formatPeriodGenitiveRu(overpayDt, fallbackLabel: overpayLabel);
        if (conflictsWithFull || genLabel == null || genLabel.isEmpty) {
          overpayText = 'Аванс на счёте: ${formatRub(remVal)} (в счёт будущих начислений)';
        } else {
          final partSfx = hasCharge ? ' (частично)' : '';
          overpayText = (advance.remainderText != null && advance.remainderText!.isNotEmpty)
              ? advance.remainderText
              : 'Аванс в счёт $genLabel$partSfx: ${formatRub(remVal)}';
        }
      } else if (advance.fullMonthsCount == 0 && advance.amount >= 0.01) {
        overpayAmt = advance.amount;
        overpayDate = advance.targetPeriodDate;
        overpayLabel = advance.targetPeriodLabel;
        final overpayDt = parseIso(overpayDate);
        final conflictsWithFull =
            overpayDt != null && fullDates.isNotEmpty && !overpayDt.isAfter(fullDates.last);
        final genLabel = formatPeriodGenitiveRu(overpayDt, fallbackLabel: overpayLabel);
        if (conflictsWithFull || genLabel == null || genLabel.isEmpty) {
          overpayText = 'Аванс на счёте: ${formatRub(overpayAmt)} (в счёт будущих начислений)';
        } else {
          final partSfx = hasCharge ? ' (частично)' : '';
          overpayText = (advance.remainderText != null && advance.remainderText!.isNotEmpty)
              ? advance.remainderText
              : 'Аванс в счёт $genLabel$partSfx: ${formatRub(overpayAmt)}';
        }
      } else if (advance.coveredMonths.isEmpty &&
          advance.amount >= 0.01 &&
          advance.text.isNotEmpty) {
        // Legacy JSON без covered_months и remainder (например, старый ответ или фикстура)
        overpayAmt = advance.amount;
        overpayDate = advance.targetPeriodDate;
        overpayLabel = advance.monthsLabel ?? advance.targetPeriodLabel;
        overpayText = advance.text;
      }
    }

    if (items.isEmpty && (overpayText == null || overpayText.isEmpty)) {
      return null;
    }

    return PaymentPeriodDisplay(
      header: header,
      fromShort: fullDates.isNotEmpty ? mmYy(fullDates.first) : null,
      toShort: fullDates.isNotEmpty ? mmYy(fullDates.last) : null,
      allSameYear: useShortMonth,
      items: items,
      overpaymentPeriodDate: overpayDate,
      overpaymentPeriodLabel: overpayLabel,
      overpaymentAmount: overpayAmt,
      overpaymentText: overpayText,
    );
  }
}

/// Строка задолженности по периоду / услуге.
class ReceiptDebtItem {
  final String kind; // period | prior | adjustment | service
  final String? periodDate;
  final String periodLabel;
  final double amount;
  final double obligation;
  final bool isFullPeriod;

  const ReceiptDebtItem({
    required this.kind,
    this.periodDate,
    required this.periodLabel,
    required this.amount,
    this.obligation = 0.0,
    this.isFullPeriod = true,
  });

  String get displayLabel {
    if (kind == 'prior') return 'Входящая задолженность (до начала учёта)';
    if (kind == 'adjustment') return 'Корректировка ($periodLabel)';
    return periodLabel;
  }

  factory ReceiptDebtItem.fromJson(Map<String, dynamic> j) => ReceiptDebtItem(
        kind: (j['kind'] ?? 'period').toString(),
        periodDate: j['period_date']?.toString(),
        periodLabel: (j['period_label'] ?? '—').toString(),
        amount: _toDouble(j['amount']),
        obligation: _toDouble(j['obligation']),
        isFullPeriod: j['is_full_period'] != false,
      );
}

/// Итоговое сальдо после оплаты.
class BalanceAfterPayment {
  final double debtBefore;
  final double paidAmount;
  final double balanceAfter;
  final String status; // debt | paid | overpaid
  final String label;

  const BalanceAfterPayment({
    required this.debtBefore,
    required this.paidAmount,
    required this.balanceAfter,
    required this.status,
    required this.label,
  });

  factory BalanceAfterPayment.fromJson(Map<String, dynamic> j) =>
      BalanceAfterPayment(
        debtBefore: _toDouble(j['debt_before']),
        paidAmount: _toDouble(j['paid_amount']),
        balanceAfter: _toDouble(j['balance_after']),
        status: (j['status'] ?? 'paid').toString(),
        label: (j['label'] ?? '').toString(),
      );
}

/// Строка услуги в чеке.
class ReceiptServiceLine {
  final String key;
  final String label;
  final Map<String, dynamic>? breakdown;

  String get summary => breakdown?['summary']?.toString() ?? '';
  String get formula => breakdown?['formula']?.toString() ?? '';
  String get readings => breakdown?['reading_summary']?.toString() ?? '';
  final double debtStart;
  final double charged;
  final double recalc;
  final double paid;
  final double debtEnd;

  const ReceiptServiceLine({
    required this.key,
    required this.label,
    this.breakdown,
    this.debtStart = 0.0,
    required this.charged,
    this.recalc = 0.0,
    required this.paid,
    required this.debtEnd,
  });

  factory ReceiptServiceLine.fromJson(Map<String, dynamic> j) =>
      ReceiptServiceLine(
        breakdown: j['breakdown'] is Map
            ? Map<String, dynamic>.from(j['breakdown'] as Map)
            : null,
        key: (j['key'] ?? '').toString(),
        label: (j['label'] ?? j['key'] ?? '').toString(),
        debtStart: _toDouble(j['debt_start']),
        charged: _toDouble(j['charged']),
        recalc: _toDouble(j['recalc']),
        paid: _toDouble(j['paid']),
        debtEnd: _toDouble(j['debt_end']),
      );
}

class ReceiptInfoQr {
  final String key;
  final String title;
  final String url;

  const ReceiptInfoQr({
    required this.key,
    required this.title,
    required this.url,
  });

  factory ReceiptInfoQr.fromJson(Map<String, dynamic> j) => ReceiptInfoQr(
        key: (j['key'] ?? '').toString(),
        title: (j['title'] ?? j['label'] ?? '').toString(),
        url: (j['url'] ?? '').toString(),
      );
}

List<ReceiptInfoQr> _buildFallbackInfoQrs(
  Map<String, String> org, {
  String? accountQrInviteToken,
}) {
  final items = <ReceiptInfoQr>[];
  final rawJkhUrl = (org['jkh_portal_url'] ?? '').trim();
  final resolvedToken =
      (accountQrInviteToken ?? org['account_qr_invite_token'] ?? '').trim();
  final String jkhUrl;
  if (rawJkhUrl.contains('?r=')) {
    jkhUrl = rawJkhUrl;
  } else if (resolvedToken.isNotEmpty) {
    jkhUrl = ReceiptDataModel.buildJkhPortalUrl(resolvedToken);
  } else if (rawJkhUrl.isNotEmpty) {
    jkhUrl = rawJkhUrl;
  } else {
    jkhUrl = ReceiptDataModel.defaultJkhPortalUrl;
  }
  items.add(
    ReceiptInfoQr(
      key: 'jkh_portal',
      title: 'Кабинет жильца',
      url: jkhUrl,
    ),
  );

  final channelUrl = (org['channel_url'] ?? '').trim();
  final lowerChannel = channelUrl.toLowerCase();
  if (channelUrl.isNotEmpty &&
      (lowerChannel.startsWith('https://') ||
          lowerChannel.startsWith('http://'))) {
    final channelName = (org['channel_name'] ?? '').trim();
    items.add(
      ReceiptInfoQr(
        key: 'org_channel',
        title: channelName.isNotEmpty ? channelName : 'Канал УК',
        url: channelUrl,
      ),
    );
  }

  var reqUrl = (org['public_requisites_url'] ?? '').trim();
  if (reqUrl.isEmpty) {
    final slug = (org['public_slug'] ?? '').trim();
    if (slug.isNotEmpty) {
      reqUrl = 'https://standart.teploservis05.ru/$slug';
    }
  }
  if (reqUrl.isNotEmpty) {
    items.add(
      ReceiptInfoQr(
        key: 'org_requisites',
        title: 'Реквизиты УК',
        url: reqUrl,
      ),
    );
  }
  return items;
}

/// Единая модель чека/квитанции (`GET /residents/me/receipt/{doc_id}`),
/// полностью совпадающая с `ReceiptDataModel` в программе для работников
/// (`teploservice_flutter`).
class ReceiptDataModel {
  static const String defaultJkhPortalUrl =
      'https://standart.teploservis05.ru/jkh';

  /// Строит персональную ссылку QR 1 («Кабинет жильца») для конкретного Л/С.
  static String buildJkhPortalUrl([String? qrInviteToken]) {
    final tok = (qrInviteToken ?? '').trim();
    if (tok.isNotEmpty) {
      return '$defaultJkhPortalUrl/?r=$tok';
    }
    return defaultJkhPortalUrl;
  }

  final int docId;
  final String receiptScope; // operation | document
  final String receiptNumber;
  final String? txGroupId;
  final String? paymentDate;
  final String? cashierName;
  final String? accountNumber;
  final String? accountQrInviteToken;
  final String? fio;
  final String? address;
  final double? area;
  final String? periodDate;
  final String periodLabel;
  final List<ReceiptServiceLine> services;
  final double totalDebtStart;
  final double totalPaid;
  final double? documentTotalPaid;
  final double totalCharged;
  final double totalRecalc;
  final double totalDebt;
  final double overpayment;
  final double penaltiesTotal;
  final List<PaidMonthBreakdown> paidMonthsBreakdown;
  final AdvanceBreakdown? advanceBreakdown;
  final PaymentPeriodDisplay? paymentPeriodDisplay;
  final BalanceAfterPayment? balanceAfterPayment;
  final List<Map<String, String>> paymentPeriodLines;
  final List<Map<String, String>> recalcLines;
  final Map<String, String> servicePeriods;
  final String debtPeriodLabel;
  final List<ReceiptDebtItem> debtBreakdown;
  final String? qrString;
  final String? qrBytesBase64;
  final double qrAmount;
  final String? qrError;
  final List<ReceiptInfoQr> infoQrs;
  final Map<String, String> org;
  final bool isOfflinePending;
  final bool targetedPayment;

  const ReceiptDataModel({
    required this.docId,
    required this.receiptScope,
    required this.receiptNumber,
    this.txGroupId,
    this.paymentDate,
    this.cashierName,
    this.accountNumber,
    this.accountQrInviteToken,
    this.fio,
    this.address,
    this.area,
    this.periodDate,
    required this.periodLabel,
    required this.services,
    this.totalDebtStart = 0.0,
    required this.totalPaid,
    this.documentTotalPaid,
    required this.totalCharged,
    this.totalRecalc = 0.0,
    required this.totalDebt,
    required this.overpayment,
    this.penaltiesTotal = 0.0,
    required this.paidMonthsBreakdown,
    this.advanceBreakdown,
    this.paymentPeriodDisplay,
    this.balanceAfterPayment,
    required this.paymentPeriodLines,
    required this.recalcLines,
    this.servicePeriods = const {},
    required this.debtPeriodLabel,
    this.debtBreakdown = const [],
    this.qrString,
    this.qrBytesBase64,
    required this.qrAmount,
    this.qrError,
    this.infoQrs = const [],
    required this.org,
    this.isOfflinePending = false,
    this.targetedPayment = false,
  });

  static bool _isSafeHttpUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return false;
    final s = uri.scheme.toLowerCase();
    return s == 'https' || s == 'http';
  }

  /// Всегда возвращает список информационных QR (с сервера или собранный из реквизитов).
  /// Если у Л/С известен персональный `accountQrInviteToken`, гарантирует `?r={token}` в QR 1.
  List<ReceiptInfoQr> get effectiveInfoQrs {
    final baseList = infoQrs.isEmpty
        ? _buildFallbackInfoQrs(
            org,
            accountQrInviteToken: accountQrInviteToken,
          )
        : infoQrs;
    final safeList = baseList.where((e) => _isSafeHttpUrl(e.url)).toList();
    final tok = (accountQrInviteToken ?? org['account_qr_invite_token'] ?? '').trim();
    if (tok.isEmpty) return safeList;
    final personalUrl = buildJkhPortalUrl(tok);
    return safeList.map((item) {
      if (item.key == 'jkh_portal' &&
          !item.url.contains('?r=') &&
          !item.url.contains('&r=')) {
        return ReceiptInfoQr(
          key: item.key,
          title: item.title,
          url: personalUrl,
        );
      }
      return item;
    }).toList();
  }

  factory ReceiptDataModel.fromJson(
    Map<String, dynamic> j, {
    bool isOfflinePending = false,
  }) {
    final orgRaw = j['org'] is Map
        ? Map<String, dynamic>.from(j['org'] as Map)
        : const <String, dynamic>{};
    final orgStrings = orgRaw.map((k, v) => MapEntry(k, (v ?? '').toString()));
    final rawToken = (j['account_qr_invite_token'] ??
            orgStrings['account_qr_invite_token'] ??
            '')
        .toString()
        .trim();
    final topJkhUrl = (j['jkh_portal_url'] ?? '').toString().trim();
    if (topJkhUrl.isNotEmpty &&
        (!(orgStrings['jkh_portal_url'] ?? '').contains('?r=') ||
            (orgStrings['jkh_portal_url'] ?? '').trim().isEmpty)) {
      orgStrings['jkh_portal_url'] = topJkhUrl;
    }
    if (rawToken.isNotEmpty &&
        (orgStrings['account_qr_invite_token'] ?? '').trim().isEmpty) {
      orgStrings['account_qr_invite_token'] = rawToken;
    }

    final services = ((j['services'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => ReceiptServiceLine.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final servicePeriods = <String, String>{};
    for (final l in ((j['service_payment_lines'] as List?) ?? const [])) {
      if (l is Map) {
        final key = (l['key'] ?? '').toString();
        final periods = (l['periods'] ?? '').toString().trim();
        if (key.isNotEmpty && periods.isNotEmpty) {
          servicePeriods[key] = periods;
        }
      }
    }

    final rawPeriodLines = ((j['payment_period_lines'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => {
              'label': (e['label'] ?? '').toString(),
              'value': (e['value'] ?? '').toString(),
            })
        .where((l) {
          final lbl = (l['label'] ?? '').toLowerCase();
          return !lbl.startsWith('переплата') && !lbl.startsWith('аванс');
        })
        .toList();

    final totalDebt = _toDouble(j['total_debt']);
    final totalPaid = j.containsKey('total_paid')
        ? _toDouble(j['total_paid'])
        : services.fold<double>(0, (s, x) => s + x.paid);
    final totalCharged = j.containsKey('total_charged')
        ? _toDouble(j['total_charged'])
        : services.fold<double>(0, (s, x) => s + x.charged);
    final totalDebtStart = j.containsKey('total_debt_start')
        ? _toDouble(j['total_debt_start'])
        : services.fold<double>(0, (s, x) => s + x.debtStart);
    final totalRecalc = j.containsKey('total_recalc')
        ? _toDouble(j['total_recalc'])
        : services.fold<double>(0, (s, x) => s + x.recalc);

    final periodDate = j['period_date']?.toString();
    final periodLabelRaw = j['period_label']?.toString() ?? '';
    final periodLabel = periodLabelRaw.isNotEmpty
        ? periodLabelRaw
        : formatPeriodRu(periodDate);

    return ReceiptDataModel(
      docId: _toInt(j['doc_id'] ?? j['id']),
      receiptScope: (j['receipt_scope'] ?? 'document').toString(),
      receiptNumber:
          (j['receipt_number'] ?? 'Ч-${j['doc_id'] ?? j['id'] ?? 0}')
              .toString(),
      txGroupId: j['tx_group_id']?.toString(),
      paymentDate: j['payment_date']?.toString(),
      cashierName: j['cashier_name']?.toString().trim(),
      accountNumber: j['account_number']?.toString(),
      accountQrInviteToken: rawToken.isNotEmpty ? rawToken : null,
      fio: j['fio']?.toString(),
      address: j['address']?.toString(),
      area: j['area'] != null ? _toDouble(j['area']) : null,
      periodDate: periodDate,
      periodLabel: periodLabel,
      services: services,
      totalDebtStart: totalDebtStart,
      totalPaid: totalPaid,
      documentTotalPaid: j['document_total_paid'] != null
          ? _toDouble(j['document_total_paid'])
          : null,
      totalCharged: totalCharged,
      totalRecalc: totalRecalc,
      totalDebt: totalDebt,
      overpayment: _toDouble(j['overpayment']),
      penaltiesTotal: _toDouble(j['penalties_total']),
      paidMonthsBreakdown:
          ((j['paid_months_breakdown'] as List?) ?? const [])
              .whereType<Map>()
              .map((e) =>
                  PaidMonthBreakdown.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
      advanceBreakdown: j['advance_breakdown'] is Map
          ? AdvanceBreakdown.fromJson(
              Map<String, dynamic>.from(j['advance_breakdown'] as Map),
            )
          : null,
      paymentPeriodDisplay: j['payment_period_display'] is Map
          ? PaymentPeriodDisplay.fromJson(
              Map<String, dynamic>.from(j['payment_period_display'] as Map),
            )
          : null,
      balanceAfterPayment: j['balance_after_payment'] is Map
          ? BalanceAfterPayment.fromJson(
              Map<String, dynamic>.from(j['balance_after_payment'] as Map),
            )
          : null,
      paymentPeriodLines: rawPeriodLines,
      recalcLines: ((j['recalc_lines'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => {
                'label': (e['label'] ?? '').toString(),
                'value': (e['value'] ?? '').toString(),
              })
          .toList(),
      servicePeriods: servicePeriods,
      debtPeriodLabel: (j['debt_period_label'] ?? '').toString(),
      debtBreakdown: ((j['debt_breakdown'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => ReceiptDebtItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      qrString: j['qr_string']?.toString(),
      qrBytesBase64: j['qr_bytes']?.toString(),
      qrAmount: _toDouble(j['qr_amount'] ?? totalDebt),
      qrError: j['qr_error']?.toString(),
      infoQrs: (((j['info_qrs'] ?? j['info_qr_codes']) as List?) ?? const [])
          .whereType<Map>()
          .map((e) => ReceiptInfoQr.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.url.trim().isNotEmpty)
          .toList(),
      org: orgStrings,
      isOfflinePending: isOfflinePending || j['is_offline_pending'] == true,
      targetedPayment: j['targeted_payment'] == true,
    );
  }

  /// Единый блок «Период оплаты» + «Аванс в счёт ...» (с сервера или fallback).
  PaymentPeriodDisplay? get effectivePaymentPeriodDisplay =>
      paymentPeriodDisplay ??
      PaymentPeriodDisplay.fromFallback(
        paidMonths: paidMonthsBreakdown,
        advance: advanceBreakdown,
        totalPaid: totalPaid,
      );

  bool get hasPayment => totalPaid >= 0.005;

  bool get hasRenderableData =>
      totalPaid >= 0.005 || totalDebt >= 0.005 || overpayment >= 0.005 ||
      services.any((s) => s.breakdown != null);

  List<ReceiptServiceLine> get visibleServices {
    if (receiptScope == 'operation' && hasPayment) {
      final paidOnes = services.where((s) => s.paid >= 0.005).toList();
      if (paidOnes.isNotEmpty) return paidOnes;
    }
    final nonZero = services
        .where((s) =>
            s.breakdown != null ||
            s.debtStart.abs() >= 0.005 ||
            s.charged.abs() >= 0.005 ||
            s.recalc.abs() >= 0.005 ||
            s.paid.abs() >= 0.005 ||
            s.debtEnd.abs() >= 0.005)
        .toList();
    return nonZero.isNotEmpty ? nonZero : services;
  }

  /// Возвращает копию с переопределённым ФИО кассира (null / пустая строка скрывают строку).
  ReceiptDataModel copyWithCashierName(String? nextCashierName) {
    final cleaned = nextCashierName?.trim();
    return ReceiptDataModel(
      docId: docId,
      receiptScope: receiptScope,
      receiptNumber: receiptNumber,
      txGroupId: txGroupId,
      paymentDate: paymentDate,
      cashierName: (cleaned != null && cleaned.isNotEmpty) ? cleaned : null,
      accountNumber: accountNumber,
      accountQrInviteToken: accountQrInviteToken,
      fio: fio,
      address: address,
      area: area,
      periodDate: periodDate,
      periodLabel: periodLabel,
      services: services,
      totalDebtStart: totalDebtStart,
      totalPaid: totalPaid,
      documentTotalPaid: documentTotalPaid,
      totalCharged: totalCharged,
      totalRecalc: totalRecalc,
      totalDebt: totalDebt,
      overpayment: overpayment,
      penaltiesTotal: penaltiesTotal,
      paidMonthsBreakdown: paidMonthsBreakdown,
      advanceBreakdown: advanceBreakdown,
      paymentPeriodDisplay: paymentPeriodDisplay,
      balanceAfterPayment: balanceAfterPayment,
      paymentPeriodLines: paymentPeriodLines,
      recalcLines: recalcLines,
      servicePeriods: servicePeriods,
      debtPeriodLabel: debtPeriodLabel,
      debtBreakdown: debtBreakdown,
      qrString: qrString,
      qrBytesBase64: qrBytesBase64,
      qrAmount: qrAmount,
      qrError: qrError,
      infoQrs: infoQrs,
      org: org,
      isOfflinePending: isOfflinePending,
      targetedPayment: targetedPayment,
    );
  }
}
