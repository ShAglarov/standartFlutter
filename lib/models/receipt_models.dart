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

/// Строка оплаченного месяца в детализации чека.
class PaidMonthBreakdown {
  final String? periodDate;
  final String periodLabel;
  final String shortLabel;
  final double amount;
  final String status; // closed | partial | prior
  final double remaining;

  const PaidMonthBreakdown({
    this.periodDate,
    required this.periodLabel,
    required this.shortLabel,
    required this.amount,
    required this.status,
    this.remaining = 0.0,
  });

  factory PaidMonthBreakdown.fromJson(Map<String, dynamic> j) =>
      PaidMonthBreakdown(
        periodDate: j['period_date']?.toString(),
        periodLabel: (j['period_label'] ?? '—').toString(),
        shortLabel: (j['short_label'] ?? j['period_label'] ?? '—').toString(),
        amount: _toDouble(j['amount']),
        status: (j['status'] ?? 'closed').toString(),
        remaining: _toDouble(j['remaining']),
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
        targetPeriodDate: j['target_period_date']?.toString(),
        targetPeriodLabel: j['target_period_label']?.toString(),
        monthsLabel: j['months_label']?.toString(),
        coveredMonths: ((j['covered_months'] as List?) ?? const [])
            .whereType<Map>()
            .map(
                (e) => AdvanceCoveredMonth.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        text: (j['text'] ?? '').toString(),
      );
}

/// Строка задолженности по периоду.
class ReceiptDebtItem {
  final String kind; // period | prior | adjustment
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
  final double debtStart;
  final double charged;
  final double recalc;
  final double paid;
  final double debtEnd;

  const ReceiptServiceLine({
    required this.key,
    required this.label,
    this.debtStart = 0.0,
    required this.charged,
    this.recalc = 0.0,
    required this.paid,
    required this.debtEnd,
  });

  factory ReceiptServiceLine.fromJson(Map<String, dynamic> j) =>
      ReceiptServiceLine(
        key: (j['key'] ?? '').toString(),
        label: (j['label'] ?? j['key'] ?? '').toString(),
        debtStart: _toDouble(j['debt_start']),
        charged: _toDouble(j['charged']),
        recalc: _toDouble(j['recalc']),
        paid: _toDouble(j['paid']),
        debtEnd: _toDouble(j['debt_end']),
      );
}

/// Единая модель чека/квитанции (`GET /residents/me/receipt/{doc_id}`),
/// полностью совпадающая с `ReceiptDataModel` в программе для работников
/// (`teploservice_flutter`).
class ReceiptDataModel {
  final int docId;
  final String receiptScope; // operation | document
  final String receiptNumber;
  final String? txGroupId;
  final String? paymentDate;
  final String? cashierName;
  final String? accountNumber;
  final String? fio;
  final String? address;
  final double? area;
  final String? periodDate;
  final String periodLabel;
  final List<ReceiptServiceLine> services;
  final double totalDebtStart;
  final double totalPaid;
  final double totalCharged;
  final double totalRecalc;
  final double totalDebt;
  final double overpayment;
  final double penaltiesTotal;
  final List<PaidMonthBreakdown> paidMonthsBreakdown;
  final AdvanceBreakdown? advanceBreakdown;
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
  final Map<String, String> org;

  const ReceiptDataModel({
    required this.docId,
    required this.receiptScope,
    required this.receiptNumber,
    this.txGroupId,
    this.paymentDate,
    this.cashierName,
    this.accountNumber,
    this.fio,
    this.address,
    this.area,
    this.periodDate,
    required this.periodLabel,
    required this.services,
    this.totalDebtStart = 0.0,
    required this.totalPaid,
    required this.totalCharged,
    this.totalRecalc = 0.0,
    required this.totalDebt,
    required this.overpayment,
    this.penaltiesTotal = 0.0,
    required this.paidMonthsBreakdown,
    this.advanceBreakdown,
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
    required this.org,
  });

  factory ReceiptDataModel.fromJson(Map<String, dynamic> j) {
    final orgRaw = j['org'] is Map
        ? Map<String, dynamic>.from(j['org'] as Map)
        : const <String, dynamic>{};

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
      fio: j['fio']?.toString(),
      address: j['address']?.toString(),
      area: j['area'] != null ? _toDouble(j['area']) : null,
      periodDate: periodDate,
      periodLabel: periodLabel,
      services: services,
      totalDebtStart: totalDebtStart,
      totalPaid: totalPaid,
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
      org: orgRaw.map((k, v) => MapEntry(k, (v ?? '').toString())),
    );
  }

  bool get hasPayment => totalPaid >= 0.005;

  bool get hasRenderableData =>
      totalPaid >= 0.005 || totalDebt >= 0.005 || overpayment >= 0.005;

  List<ReceiptServiceLine> get visibleServices {
    if (receiptScope == 'operation' && hasPayment) {
      final paidOnes = services.where((s) => s.paid >= 0.005).toList();
      if (paidOnes.isNotEmpty) return paidOnes;
    }
    final nonZero = services
        .where((s) =>
            s.debtStart.abs() >= 0.005 ||
            s.charged.abs() >= 0.005 ||
            s.recalc.abs() >= 0.005 ||
            s.paid.abs() >= 0.005 ||
            s.debtEnd.abs() >= 0.005)
        .toList();
    return nonZero.isNotEmpty ? nonZero : services;
  }
}
