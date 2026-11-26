import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/receipt_models.dart';
import '../utils/cp1251.dart';
import '../utils/money_format.dart';
import '../utils/pdf_qr.dart';

/// Единый генератор PDF чеков/квитанций — идентичный `ReceiptPdfGenerator`
/// из программы для работников (`teploservice_flutter`).
///
/// Жилец получает ровно тот же документ (А4, таблица услуг, детализация
/// оплаченных периодов, единый блок переплаты/аванса без дублей, векторный
/// CP1251 QR-код, полные банковские реквизиты), который печатает касса.
class ReceiptPdfGenerator {
  ReceiptPdfGenerator._();

  static Future<pw.Font>? _cachedFontFuture;

  static Future<pw.Font> _loadFont() async {
    _cachedFontFuture ??= _loadFontInternal();
    return _cachedFontFuture!;
  }

  static Future<pw.Font> _loadFontInternal() async {
    try {
      final data = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      return pw.Font.ttf(data);
    } catch (_) {
      return pw.Font.helvetica();
    }
  }

  static Uint8List? qrPayloadBytes(String? qrBytesB64, String? qrString) {
    if (qrBytesB64 != null && qrBytesB64.isNotEmpty) {
      try {
        return base64Decode(qrBytesB64);
      } catch (_) {}
    }
    if (qrString != null && qrString.isNotEmpty) {
      return cp1251Encode(qrString);
    }
    return null;
  }

  static String bankFooterLine(Map<String, String> org) {
    final parts = <String>[];
    final bank = (org['bank_name'] ?? '').trim();
    final bik = (org['bik'] ?? '').trim();
    final acc = (org['account_number'] ?? '').trim();
    final corr = (org['corr_account'] ?? '').trim();
    if (bank.isNotEmpty) parts.add('Банк: $bank');
    if (bik.isNotEmpty) parts.add('БИК $bik');
    if (acc.isNotEmpty) parts.add('Р/с $acc');
    if (corr.isNotEmpty) parts.add('К/с $corr');
    return parts.join(' · ');
  }

  /// Генерирует PDF-байты чека/квитанции в формате А4 (единый стандарт с кассой).
  static Future<Uint8List> generate({
    required ReceiptDataModel data,
    pw.Font? overrideFont,
  }) async {
    final font = overrideFont ?? await _loadFont();
    final baseTheme = pw.ThemeData.withFont(base: font, bold: font);
    final doc = pw.Document(
      theme: baseTheme,
      title: '${data.hasPayment ? 'Чек' : 'Квитанция'} ${data.receiptNumber}',
      author: data.org['name'] ?? 'ТеплоСервис',
    );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(14 * PdfPageFormat.mm),
        build: (ctx) => _receiptBlock(data, qrSize: 112),
      ),
    );

    return doc.save();
  }

  static pw.Widget _receiptBlock(
    ReceiptDataModel data, {
    required double qrSize,
  }) {
    const fs = 9.2;
    const titleFs = 11.8;
    const tableFs = 8.4;
    const cellPadH = 3.0;
    const cellPadV = 2.4;

    final svcs = data.visibleServices;
    final hasRecalc = svcs.any((s) => s.recalc.abs() >= 0.005) ||
        data.totalRecalc.abs() >= 0.005;
    final hasPayment = data.hasPayment;
    final docTitlePrefix = hasPayment ? 'ЧЕК' : 'КВИТАНЦИЯ';
    final cashier = (data.cashierName ?? '').trim();

    final sumStart = svcs.isNotEmpty
        ? svcs.fold<double>(0.0, (a, s) => a + s.debtStart)
        : data.totalDebtStart;
    final sumCharged = svcs.isNotEmpty
        ? svcs.fold<double>(0.0, (a, s) => a + s.charged)
        : data.totalCharged;
    final sumRecalc = svcs.isNotEmpty
        ? svcs.fold<double>(0.0, (a, s) => a + s.recalc)
        : data.totalRecalc;
    final sumPaid = svcs.isNotEmpty
        ? svcs.fold<double>(0.0, (a, s) => a + s.paid)
        : data.totalPaid;
    final sumEnd =
        data.overpayment >= 0.005 ? -data.overpayment : data.totalDebt;

    final bankLine = bankFooterLine(data.org);
    final colWidths = hasRecalc
        ? const <int, pw.TableColumnWidth>{
            0: pw.FlexColumnWidth(2.7),
            1: pw.FlexColumnWidth(1.4),
            2: pw.FlexColumnWidth(1.4),
            3: pw.FlexColumnWidth(1.3),
            4: pw.FlexColumnWidth(1.4),
            5: pw.FlexColumnWidth(1.6),
          }
        : const <int, pw.TableColumnWidth>{
            0: pw.FlexColumnWidth(3.0),
            1: pw.FlexColumnWidth(1.5),
            2: pw.FlexColumnWidth(1.5),
            3: pw.FlexColumnWidth(1.5),
            4: pw.FlexColumnWidth(1.75),
          };

    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey500, width: 0.6),
        borderRadius: pw.BorderRadius.circular(3),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // Шапка организации + номер документа
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      data.org['name']?.isNotEmpty == true
                          ? data.org['name']!
                          : 'Управляющая организация',
                      style: pw.TextStyle(
                        fontSize: titleFs,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if ((data.org['inn'] ?? '').isNotEmpty)
                      pw.Text(
                        'ИНН ${data.org['inn']}'
                        '${(data.org['kpp'] ?? '').isNotEmpty ? ' / КПП ${data.org['kpp']}' : ''}'
                        '${(data.org['phone'] ?? '').isNotEmpty ? ' · Тел: ${data.org['phone']}' : ''}',
                        style: pw.TextStyle(
                          fontSize: fs - 0.8,
                          color: PdfColors.grey700,
                        ),
                      ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    '$docTitlePrefix ${data.receiptNumber}',
                    style: pw.TextStyle(
                      fontSize: titleFs - 0.4,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    formatDateRu(data.paymentDate ?? data.periodDate),
                    style: pw.TextStyle(fontSize: fs - 0.5),
                  ),
                ],
              ),
            ],
          ),
          pw.Divider(height: 10, thickness: 0.5),

          // Данные абонента
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'Л/С: ${data.accountNumber ?? '—'} · ${data.periodLabel}'
                '${data.area != null && data.area! > 0 ? ' · ${data.area!.toStringAsFixed(1)} м²' : ''}',
                style: pw.TextStyle(
                  fontSize: fs + 0.3,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                'Плательщик: ${data.fio ?? '—'}',
                style: const pw.TextStyle(fontSize: fs),
              ),
              if ((data.address ?? '').isNotEmpty)
                pw.Text(
                  'Адрес: ${data.address}',
                  style: const pw.TextStyle(fontSize: fs - 0.3),
                ),
              if (cashier.isNotEmpty)
                pw.Text(
                  'Кассир: $cashier',
                  style: pw.TextStyle(
                    fontSize: fs - 0.5,
                    color: PdfColors.grey700,
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 8),

          // Полная таблица услуг
          if (svcs.isNotEmpty) ...[
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
              columnWidths: colWidths,
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    _cell('Услуга', tableFs,
                        bold: true, padH: cellPadH, padV: cellPadV),
                    _cell('Долг нач.', tableFs,
                        bold: true,
                        align: pw.TextAlign.right,
                        padH: cellPadH,
                        padV: cellPadV),
                    _cell('Начисл.', tableFs,
                        bold: true,
                        align: pw.TextAlign.right,
                        padH: cellPadH,
                        padV: cellPadV),
                    if (hasRecalc)
                      _cell('Перер.', tableFs,
                          bold: true,
                          align: pw.TextAlign.right,
                          padH: cellPadH,
                          padV: cellPadV),
                    _cell('Оплач.', tableFs,
                        bold: true,
                        align: pw.TextAlign.right,
                        padH: cellPadH,
                        padV: cellPadV),
                    _cell('Итого', tableFs,
                        bold: true,
                        align: pw.TextAlign.right,
                        padH: cellPadH,
                        padV: cellPadV),
                  ],
                ),
                for (final s in svcs.take(12))
                  pw.TableRow(
                    children: [
                      _cell(s.label, tableFs, padH: cellPadH, padV: cellPadV),
                      _cell(formatMoneyNumber(s.debtStart), tableFs,
                          align: pw.TextAlign.right,
                          padH: cellPadH,
                          padV: cellPadV),
                      _cell(formatMoneyNumber(s.charged), tableFs,
                          align: pw.TextAlign.right,
                          padH: cellPadH,
                          padV: cellPadV),
                      if (hasRecalc)
                        _cell(
                          s.recalc.abs() >= 0.005
                              ? formatMoneyNumber(s.recalc, showSign: true)
                              : '0,00',
                          tableFs,
                          align: pw.TextAlign.right,
                          padH: cellPadH,
                          padV: cellPadV,
                        ),
                      _cell(formatMoneyNumber(s.paid), tableFs,
                          align: pw.TextAlign.right,
                          padH: cellPadH,
                          padV: cellPadV),
                      _cell(formatMoneyNumber(s.debtEnd), tableFs,
                          align: pw.TextAlign.right,
                          padH: cellPadH,
                          padV: cellPadV),
                    ],
                  ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                  children: [
                    _cell('ИТОГО', tableFs,
                        bold: true, padH: cellPadH, padV: cellPadV),
                    _cell(formatMoneyNumber(sumStart), tableFs,
                        bold: true,
                        align: pw.TextAlign.right,
                        padH: cellPadH,
                        padV: cellPadV),
                    _cell(formatMoneyNumber(sumCharged), tableFs,
                        bold: true,
                        align: pw.TextAlign.right,
                        padH: cellPadH,
                        padV: cellPadV),
                    if (hasRecalc)
                      _cell(
                        sumRecalc.abs() >= 0.005
                            ? formatMoneyNumber(sumRecalc, showSign: true)
                            : '0,00',
                        tableFs,
                        bold: true,
                        align: pw.TextAlign.right,
                        padH: cellPadH,
                        padV: cellPadV,
                      ),
                    _cell(formatMoneyNumber(sumPaid), tableFs,
                        bold: true,
                        align: pw.TextAlign.right,
                        padH: cellPadH,
                        padV: cellPadV),
                    _cell(formatMoneyNumber(sumEnd), tableFs,
                        bold: true,
                        align: pw.TextAlign.right,
                        padH: cellPadH,
                        padV: cellPadV),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 8),
          ],

          // Нижний блок: слева расшифровка, справа векторный CP1251 QR
          pw.Expanded(
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        hasPayment
                            ? 'ИТОГО ОПЛАЧЕНО: ${formatRub(data.totalPaid)}'
                            : (data.totalDebt >= 0.005
                                ? 'ИТОГО К ОПЛАТЕ: ${formatRub(data.totalDebt)}'
                                : (data.overpayment >= 0.005
                                    ? 'ПЕРЕПЛАТА (АВАНС): ${formatRub(data.overpayment)}'
                                    : 'ЗАДОЛЖЕННОСТИ НЕТ (0,00 ₽)')),
                        style: pw.TextStyle(
                          fontSize: titleFs - 0.5,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      if (data.paidMonthsBreakdown.isNotEmpty) ...[
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Оплачено за периоды:',
                          style: pw.TextStyle(
                            fontSize: fs - 0.2,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        for (final m in data.paidMonthsBreakdown.take(12))
                          pw.Text(
                            '• ${m.periodLabel} — ${formatRub(m.amount)}'
                            '${m.status == 'partial' ? ' (ост. ${formatRub(m.remaining)})' : ''}',
                            style: const pw.TextStyle(fontSize: fs - 0.4),
                          ),
                      ] else if (data.paymentPeriodLines.isNotEmpty) ...[
                        pw.SizedBox(height: 4),
                        for (final l in data.paymentPeriodLines.take(4))
                          pw.Text(
                            '${l['label']} ${l['value']}'.trim(),
                            style: const pw.TextStyle(fontSize: fs - 0.4),
                          ),
                      ],
                      if (data.recalcLines.isNotEmpty) ...[
                        pw.SizedBox(height: 3),
                        for (final rl in data.recalcLines.take(4))
                          pw.Text(
                            '${rl['label']} ${rl['value']}'.trim(),
                            style: const pw.TextStyle(fontSize: fs - 0.4),
                          ),
                      ],
                      if (data.advanceBreakdown != null &&
                          data.advanceBreakdown!.text.isNotEmpty) ...[
                        pw.SizedBox(height: 4),
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 3,
                          ),
                          decoration: pw.BoxDecoration(
                            color: PdfColors.grey100,
                            border: pw.Border.all(
                              color: PdfColors.grey600,
                              width: 0.5,
                            ),
                          ),
                          child: pw.Text(
                            data.advanceBreakdown!.text,
                            style: pw.TextStyle(
                              fontSize: fs - 0.3,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                      ] else if (data.overpayment >= 0.005) ...[
                        pw.SizedBox(height: 4),
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 3,
                          ),
                          decoration: pw.BoxDecoration(
                            color: PdfColors.grey100,
                            border: pw.Border.all(
                              color: PdfColors.grey600,
                              width: 0.5,
                            ),
                          ),
                          child: pw.Text(
                            'Переплата (аванс): ${formatRub(data.overpayment)}',
                            style: pw.TextStyle(
                              fontSize: fs - 0.3,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                      if (data.totalDebt >= 0.005 &&
                          (data.debtBreakdown.isNotEmpty ||
                              data.debtPeriodLabel.isNotEmpty)) ...[
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Задолженность за периоды:',
                          style: pw.TextStyle(
                            fontSize: fs - 0.2,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        if (data.debtBreakdown.isNotEmpty) ...[
                          for (final b in data.debtBreakdown.take(12))
                            pw.Text(
                              '• ${b.displayLabel} — ${formatRub(b.amount)}'
                              '${b.kind == 'period' && !b.isFullPeriod ? ' (остаток)' : ''}',
                              style: const pw.TextStyle(fontSize: fs - 0.4),
                            ),
                          if (data.debtBreakdown.length > 12)
                            pw.Text(
                              '…и ещё ${data.debtBreakdown.length - 12} пер.',
                              style: pw.TextStyle(
                                fontSize: fs - 0.5,
                                color: PdfColors.grey700,
                              ),
                            ),
                        ] else
                          pw.Text(
                            data.debtPeriodLabel,
                            style: const pw.TextStyle(fontSize: fs - 0.4),
                          ),
                      ],
                      if (data.balanceAfterPayment != null &&
                          hasPayment &&
                          data.advanceBreakdown == null &&
                          data.overpayment < 0.005) ...[
                        pw.SizedBox(height: 4),
                        pw.Text(
                          data.balanceAfterPayment!.label,
                          style: pw.TextStyle(
                            fontSize: fs - 0.1,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ],
                      if (data.penaltiesTotal >= 0.005)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(top: 3),
                          child: pw.Text(
                            'Неустойки/пени (справочно): ${formatRub(data.penaltiesTotal)}',
                            style: pw.TextStyle(
                              fontSize: fs - 0.6,
                              color: PdfColors.grey700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 8),
                _qrSection(data, qrSize, fs - 0.8),
              ],
            ),
          ),

          // Банковские реквизиты
          if (bankLine.isNotEmpty) ...[
            pw.SizedBox(height: 4),
            pw.Container(
              padding: const pw.EdgeInsets.only(top: 4),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  top: pw.BorderSide(color: PdfColors.grey300, width: 0.4),
                ),
              ),
              child: pw.Text(
                bankLine,
                style: pw.TextStyle(
                  fontSize: fs - 1.0,
                  color: PdfColors.grey700,
                ),
              ),
            ),
          ],
          pw.SizedBox(height: 4),
          pw.Text(
            'Спасибо за своевременную оплату!',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: fs - 1.0, color: PdfColors.grey600),
          ),
        ],
      ),
    );
  }

  static pw.Widget _qrSection(ReceiptDataModel data, double size, double fs) {
    final qrSum = data.qrAmount >= 0.005 ? data.qrAmount : data.totalDebt;
    if (data.totalDebt >= 0.005) {
      final bytes = qrPayloadBytes(data.qrBytesBase64, data.qrString);
      if (bytes != null) {
        return pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pdfQrCode(bytes, size: size),
            pw.SizedBox(height: 3),
            pw.Text(
              '${data.hasPayment ? 'Остаток' : 'К оплате'}: ${formatRub(qrSum)}',
              style: pw.TextStyle(fontSize: fs, fontWeight: pw.FontWeight.bold),
            ),
          ],
        );
      }
    }
    final note = data.totalDebt < 0.005
        ? (data.hasPayment ? 'ОПЛАЧЕНО\nДолга нет' : 'ЗАДОЛЖЕННОСТИ\nНЕТ')
        : (data.qrError ?? 'QR недоступен');
    return pw.Container(
      width: size,
      padding: const pw.EdgeInsets.all(6),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400, width: 0.4),
      ),
      child: pw.Text(
        note,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(fontSize: fs, color: PdfColors.grey700),
      ),
    );
  }

  static pw.Widget _cell(
    String text,
    double fs, {
    bool bold = false,
    pw.TextAlign align = pw.TextAlign.left,
    double padH = 3,
    double padV = 2,
  }) {
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(horizontal: padH, vertical: padV),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: fs,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }
}
