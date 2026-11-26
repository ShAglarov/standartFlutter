import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/receipt_models.dart';
import '../services/file_export_helper.dart';
import '../services/receipt_pdf_generator.dart';
import '../utils/app_theme.dart';
import '../utils/money_format.dart';
import '../utils/platform_info.dart';
import '../utils/web_print.dart';
import 'ios_ui.dart';

/// Единый просмотр, сохранение PDF и печать чека/квитанции для жильцов.
///
/// Формат чека (шапка, таблица услуг, оплаченные периоды, единый блок
/// переплаты без дублей, расшифровка долга, CP1251 QR-код, банковские
/// реквизиты и PDF А4) полностью совпадает с кассой в `teploservice_flutter`.
class ReceiptView {
  const ReceiptView._();

  /// Показывает чек по данным `/residents/me/receipt/{doc_id}`.
  static Future<void> show(
    BuildContext context, {
    required Map<String, dynamic>? receiptData,
    Map<String, dynamic> fallback = const {},
  }) async {
    final merged = <String, dynamic>{
      ...fallback,
      if (receiptData != null) ...receiptData,
    };
    final model = ReceiptDataModel.fromJson(merged);

    if (!model.hasRenderableData) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Нет данных для формирования чека')),
        );
      }
      return;
    }

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _ResidentReceiptDialog(data: model),
    );
  }

  /// QR-виджет из байтов CP1251 (маркер ST00011).
  static Widget buildQrWidget(
    String? qrBytesB64,
    String? qrString,
    double size,
  ) {
    final bytes = ReceiptPdfGenerator.qrPayloadBytes(qrBytesB64, qrString);
    if (bytes == null) return const SizedBox.shrink();
    final qr = QrCode.fromUint8List(
      data: bytes,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    return QrImageView.withQr(
      qr: qr,
      size: size,
      padding: const EdgeInsets.all(6),
      backgroundColor: Colors.white,
    );
  }

  /// Собирает PDF-байты чека в едином формате кассы (`teploservice_flutter`).
  static Future<Uint8List> buildPdfBytes(ReceiptDataModel data) {
    return ReceiptPdfGenerator.generate(data: data);
  }
}

class _ResidentReceiptDialog extends StatefulWidget {
  final ReceiptDataModel data;

  const _ResidentReceiptDialog({required this.data});

  @override
  State<_ResidentReceiptDialog> createState() => _ResidentReceiptDialogState();
}

class _ResidentReceiptDialogState extends State<_ResidentReceiptDialog> {
  bool _busy = false;
  String? _busyAction; // 'save' | 'print'

  String get _safeFileName {
    final safeNum = widget.data.receiptNumber
        .replaceAll(RegExp(r'[^\w\-а-яА-ЯёЁ]'), '_');
    return 'receipt_$safeNum.pdf';
  }

  Future<void> _handleSavePdf() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyAction = 'save';
    });
    try {
      final bytes = await ReceiptPdfGenerator.generate(data: widget.data);
      final saved = await FileExportHelper.exportBytes(
        bytes: bytes,
        fileName: _safeFileName,
        mimeType: 'application/pdf',
        subject:
            '${widget.data.hasPayment ? 'Чек' : 'Квитанция'} ${widget.data.receiptNumber}',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved != null ? 'PDF сохранён: $saved' : 'PDF-чек сформирован',
          ),
          backgroundColor: AppTheme.green(context),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Не удалось сохранить PDF: $e'),
          backgroundColor: AppTheme.red(context),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyAction = null;
        });
      }
    }
  }

  Future<void> _handleWebPrint() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyAction = 'print';
    });
    try {
      final bytes = await ReceiptPdfGenerator.generate(data: widget.data);
      final outcome = await printPdfOnWeb(
        bytes: bytes,
        fileName: _safeFileName,
      );
      if (!mounted) return;
      final (msg, color) = switch (outcome) {
        WebPrintOutcome.printed => ('Открыт диалог печати', AppTheme.green(context)),
        WebPrintOutcome.openedInTab => (
            'PDF открыт в новой вкладке для печати',
            AppTheme.accent(context),
          ),
        WebPrintOutcome.downloaded => (
            'PDF-чек сохранён в загрузки',
            AppTheme.green(context),
          ),
        WebPrintOutcome.unsupported ||
        WebPrintOutcome.failed =>
          ('Не удалось распечатать. Нажмите «Сохранить PDF».', AppTheme.orange(context)),
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: color),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ошибка печати: $e'),
          backgroundColor: AppTheme.red(context),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyAction = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isMobile = size.width < 680;
    final d = widget.data;
    final titleText =
        '${d.hasPayment ? 'Чек' : 'Квитанция'} ${d.receiptNumber}';
    final subtitleText =
        '${d.periodLabel} · ${formatDateRu(d.paymentDate ?? d.periodDate)}';

    final body = Column(
      mainAxisSize: isMobile ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // iOS 27.2.1 шапка
        IosSheetHeader(
          title: titleText,
          subtitle: subtitleText,
          icon: Icons.receipt_long_rounded,
          iconColor: d.totalDebt >= 0.005
              ? AppTheme.red(context)
              : AppTheme.green(context),
          showHandle: false,
          onClose: () => Navigator.of(context).pop(),
        ),

        // Бланк чека (идентичен кассе teploservice_flutter)
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isMobile ? 12 : 16,
              12,
              isMobile ? 12 : 16,
              16,
            ),
            child: _UnifiedReceiptCard(
              data: d,
              useTableLayout: size.width >= 560,
            ),
          ),
        ),

        // Нижняя панель кнопок
        Divider(
          height: 0.75,
          thickness: 0.75,
          color: Theme.of(context).colorScheme.onSurface.withAlpha(18),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Row(
              children: [
                if (AppPlatform.isWeb) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('resident_receipt_save_pdf_btn'),
                      onPressed: _busy ? null : _handleSavePdf,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      icon: _busy && _busyAction == 'save'
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_rounded, size: 18),
                      label: const Text(
                        'Сохранить PDF',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('resident_receipt_print_btn'),
                      onPressed: _busy ? null : _handleWebPrint,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.green(context),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      icon: _busy && _busyAction == 'print'
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.print_rounded, size: 18),
                      label: const Text(
                        'Печать',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ] else
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('resident_receipt_save_pdf_btn'),
                      onPressed: _busy ? null : _handleSavePdf,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.accent(context),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      icon: _busy && _busyAction == 'save'
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text(
                        'Сохранить PDF',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    if (isMobile) {
      return Dialog(
        key: const Key('resident_receipt_dialog'),
        insetPadding: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        child: SafeArea(child: body),
      );
    }

    return IosDialogShell(
      maxWidth: 640,
      child: KeyedSubtree(
        key: const Key('resident_receipt_dialog'),
        child: body,
      ),
    );
  }
}

/// Белый бланк чека/квитанции — точная копия единого формата `teploservice_flutter`.
class _UnifiedReceiptCard extends StatelessWidget {
  final ReceiptDataModel data;
  final bool useTableLayout;

  const _UnifiedReceiptCard({
    required this.data,
    required this.useTableLayout,
  });

  @override
  Widget build(BuildContext context) {
    final d = data;
    final hasPayment = d.hasPayment;
    final titlePrefix = hasPayment ? 'ЧЕК' : 'КВИТАНЦИЯ';
    final cashier = (d.cashierName ?? '').trim();
    final svcs = d.visibleServices;
    final hasRecalc = svcs.any((s) => s.recalc.abs() >= 0.005) ||
        d.totalRecalc.abs() >= 0.005;
    final bankLine = ReceiptPdfGenerator.bankFooterLine(d.org);
    final qrSum = d.qrAmount >= 0.005 ? d.qrAmount : d.totalDebt;

    const ink = Color(0xFF14171F);
    const muted = Color(0xFF5A6270);
    const dividerColor = Color(0xFFD9DEE7);

    return Container(
      key: const Key('unified_receipt_sheet'),
      padding: EdgeInsets.all(useTableLayout ? 18 : 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade300),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: ink, fontSize: 13, height: 1.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Шапка организации + номер документа
            if (useTableLayout)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.org['name']?.isNotEmpty == true
                              ? d.org['name']!
                              : 'Управляющая организация',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: ink,
                          ),
                        ),
                        if ((d.org['inn'] ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              'ИНН ${d.org['inn']}'
                              '${(d.org['kpp'] ?? '').isNotEmpty ? ' / КПП ${d.org['kpp']}' : ''}'
                              '${(d.org['phone'] ?? '').isNotEmpty ? ' · Тел: ${d.org['phone']}' : ''}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$titlePrefix ${d.receiptNumber}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                      Text(
                        formatDateRu(d.paymentDate ?? d.periodDate),
                        style: const TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ),
                ],
              )
            else ...[
              Text(
                d.org['name']?.isNotEmpty == true
                    ? d.org['name']!
                    : 'Управляющая организация',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
              if ((d.org['inn'] ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'ИНН ${d.org['inn']}'
                    '${(d.org['kpp'] ?? '').isNotEmpty ? ' / КПП ${d.org['kpp']}' : ''}'
                    '${(d.org['phone'] ?? '').isNotEmpty ? ' · ${d.org['phone']}' : ''}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5, color: muted),
                  ),
                ),
              const Divider(height: 16, color: dividerColor),
              Text(
                '$titlePrefix ${d.receiptNumber}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
              Text(
                'Дата: ${formatDateRu(d.paymentDate ?? d.periodDate)}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: muted),
              ),
            ],

            const Divider(height: 18, color: dividerColor),

            // Данные абонента
            Text(
              'Л/С: ${d.accountNumber ?? '—'} · ${d.periodLabel}'
              '${d.area != null && d.area! > 0 ? ' · ${d.area!.toStringAsFixed(1)} м²' : ''}',
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text('Плательщик: ${d.fio ?? '—'}'),
            if ((d.address ?? '').isNotEmpty)
              Text(
                'Адрес: ${d.address!}',
                style: const TextStyle(fontSize: 12.5, color: muted),
              ),
            if (cashier.isNotEmpty)
              Text(
                'Кассир: $cashier',
                style: const TextStyle(fontSize: 12.5, color: muted),
              ),

            const Divider(height: 18, color: dividerColor),

            // Услуги: на широком экране — точная таблица как в PDF кассы, на смартфоне — крупные строки
            if (svcs.isNotEmpty) ...[
              if (useTableLayout)
                _buildServicesTable(svcs, hasRecalc)
              else
                for (final s in svcs) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          s.label,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatRub(s.paid >= 0.005 ? s.paid : s.debtEnd),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Нач: ${formatMoneyNumber(s.debtStart)} · Начисл: ${formatMoneyNumber(s.charged)}'
                    '${s.recalc.abs() >= 0.005 ? ' · Перер: ${formatMoneyNumber(s.recalc, showSign: true)}' : ''}'
                    ' · Оплач: ${formatMoneyNumber(s.paid)}'
                    ' · Итого: ${formatMoneyNumber(s.debtEnd)}',
                    style: const TextStyle(fontSize: 11.5, color: muted),
                  ),
                  if (d.servicePeriods[s.key] != null)
                    Text(
                      d.servicePeriods[s.key]!,
                      style: const TextStyle(fontSize: 11, color: muted),
                    ),
                  const SizedBox(height: 6),
                ],
              const Divider(
                height: 18,
                thickness: 1.2,
                color: Color(0xFFBFC6D4),
              ),
            ],

            // Главный итог
            Row(
              children: [
                Expanded(
                  child: Text(
                    hasPayment
                        ? 'ИТОГО ОПЛАЧЕНО:'
                        : (d.totalDebt >= 0.005
                            ? 'ИТОГО К ОПЛАТЕ:'
                            : 'ЗАДОЛЖЕННОСТИ НЕТ:'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatRub(
                    hasPayment
                        ? d.totalPaid
                        : (d.totalDebt >= 0.005 ? d.totalDebt : 0.0),
                  ),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: hasPayment
                        ? Colors.green.shade800
                        : (d.totalDebt >= 0.005
                            ? Colors.red.shade800
                            : Colors.green.shade800),
                  ),
                ),
              ],
            ),

            // Оплаченные периоды
            if (d.paidMonthsBreakdown.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Оплачено за периоды:',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              for (final m in d.paidMonthsBreakdown)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '• ${m.periodLabel} — ${formatRub(m.amount)}'
                    '${m.status == 'partial' ? ' (ост. ${formatRub(m.remaining)})' : ''}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
            ] else if (d.paymentPeriodLines.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final l in d.paymentPeriodLines)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${l['label']} ${l['value']}'.trim(),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
            ],

            // Перерасчёты
            if (d.recalcLines.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final rl in d.recalcLines)
                Text(
                  '${rl['label']} ${rl['value']}'.trim(),
                  style: const TextStyle(fontSize: 12.5),
                ),
            ],

            // Переплата — ровно один раз, с точными месяцами
            if (d.advanceBreakdown != null &&
                d.advanceBreakdown!.text.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                key: const Key('receipt_advance_box'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF7F1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF8BD0B2)),
                ),
                child: Text(
                  d.advanceBreakdown!.text,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Colors.teal.shade900,
                  ),
                ),
              ),
            ] else if (d.overpayment >= 0.005) ...[
              const SizedBox(height: 8),
              Container(
                key: const Key('receipt_advance_box'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF7F1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF8BD0B2)),
                ),
                child: Text(
                  'Переплата (аванс): ${formatRub(d.overpayment)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Colors.teal.shade900,
                  ),
                ),
              ),
            ],

            // Задолженность по периодам
            if (d.totalDebt >= 0.005 &&
                (d.debtBreakdown.isNotEmpty ||
                    d.debtPeriodLabel.isNotEmpty)) ...[
              const SizedBox(height: 8),
              const Text(
                'Задолженность за периоды:',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              if (d.debtBreakdown.isNotEmpty)
                for (final b in d.debtBreakdown)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '• ${b.displayLabel} — ${formatRub(b.amount)}'
                      '${b.kind == 'period' && !b.isFullPeriod ? ' (остаток)' : ''}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  )
              else
                Text(
                  d.debtPeriodLabel,
                  style: const TextStyle(fontSize: 12.5),
                ),
            ],

            // Итоговое сальдо после оплаты (без дубля переплаты)
            if (d.balanceAfterPayment != null &&
                hasPayment &&
                d.advanceBreakdown == null &&
                d.overpayment < 0.005) ...[
              const SizedBox(height: 8),
              Text(
                d.balanceAfterPayment!.label,
                key: const Key('receipt_balance_after_text'),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],

            if (d.penaltiesTotal >= 0.005) ...[
              const SizedBox(height: 4),
              Text(
                'Неустойки/пени (справочно): ${formatRub(d.penaltiesTotal)}',
                style: const TextStyle(fontSize: 12, color: muted),
              ),
            ],

            // QR-код при наличии долга (CP1251 ГОСТ Р 56042-2014)
            if (d.totalDebt >= 0.005) ...[
              const SizedBox(height: 12),
              if ((d.qrBytesBase64 != null && d.qrBytesBase64!.isNotEmpty) ||
                  (d.qrString != null && d.qrString!.isNotEmpty))
                Center(
                  child: Column(
                    children: [
                      const Text(
                        'Отсканируйте в приложении банка для оплаты',
                        style: TextStyle(fontSize: 11.5, color: muted),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      ReceiptView.buildQrWidget(
                        d.qrBytesBase64,
                        d.qrString,
                        168,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${hasPayment ? 'Остаток' : 'К оплате'}: ${formatRub(qrSum)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Text(
                    d.qrError ?? 'QR-код недоступен',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.orange.shade900,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
            ] else ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F6F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFD5DCE6)),
                ),
                child: Text(
                  hasPayment ? 'ОПЛАЧЕНО · Долга нет' : 'ЗАДОЛЖЕННОСТИ НЕТ',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
              ),
            ],

            // Полные банковские реквизиты
            if (bankLine.isNotEmpty) ...[
              const Divider(height: 18, color: Color(0xFFE3E7EE)),
              Text(
                bankLine,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: muted),
              ),
            ],
            const SizedBox(height: 6),
            const Text(
              'Спасибо за своевременную оплату!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                color: muted,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildServicesTable(
    List<ReceiptServiceLine> svcs,
    bool hasRecalc,
  ) {
    final sumStart = svcs.fold<double>(0.0, (a, s) => a + s.debtStart);
    final sumCharged = svcs.fold<double>(0.0, (a, s) => a + s.charged);
    final sumRecalc = svcs.fold<double>(0.0, (a, s) => a + s.recalc);
    final sumPaid = svcs.fold<double>(0.0, (a, s) => a + s.paid);
    final sumEnd =
        data.overpayment >= 0.005 ? -data.overpayment : data.totalDebt;

    Widget cell(
      String text, {
      bool bold = false,
      TextAlign align = TextAlign.left,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Text(
          text,
          textAlign: align,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
            color: const Color(0xFF14171F),
          ),
        ),
      );
    }

    return Table(
      border: TableBorder.all(color: Colors.grey.shade300, width: 0.8),
      columnWidths: hasRecalc
          ? const <int, TableColumnWidth>{
              0: FlexColumnWidth(2.6),
              1: FlexColumnWidth(1.35),
              2: FlexColumnWidth(1.35),
              3: FlexColumnWidth(1.25),
              4: FlexColumnWidth(1.35),
              5: FlexColumnWidth(1.5),
            }
          : const <int, TableColumnWidth>{
              0: FlexColumnWidth(2.9),
              1: FlexColumnWidth(1.45),
              2: FlexColumnWidth(1.45),
              3: FlexColumnWidth(1.45),
              4: FlexColumnWidth(1.65),
            },
      children: [
        TableRow(
          decoration: BoxDecoration(color: Colors.grey.shade100),
          children: [
            cell('Услуга', bold: true),
            cell('Долг нач.', bold: true, align: TextAlign.right),
            cell('Начисл.', bold: true, align: TextAlign.right),
            if (hasRecalc) cell('Перер.', bold: true, align: TextAlign.right),
            cell('Оплач.', bold: true, align: TextAlign.right),
            cell('Итого', bold: true, align: TextAlign.right),
          ],
        ),
        for (final s in svcs)
          TableRow(
            children: [
              cell(s.label),
              cell(formatMoneyNumber(s.debtStart), align: TextAlign.right),
              cell(formatMoneyNumber(s.charged), align: TextAlign.right),
              if (hasRecalc)
                cell(
                  s.recalc.abs() >= 0.005
                      ? formatMoneyNumber(s.recalc, showSign: true)
                      : '0,00',
                  align: TextAlign.right,
                ),
              cell(formatMoneyNumber(s.paid), align: TextAlign.right),
              cell(formatMoneyNumber(s.debtEnd), align: TextAlign.right),
            ],
          ),
        TableRow(
          decoration: const BoxDecoration(color: Color(0xFFF6F8FA)),
          children: [
            cell('ИТОГО', bold: true),
            cell(formatMoneyNumber(sumStart),
                bold: true, align: TextAlign.right),
            cell(formatMoneyNumber(sumCharged),
                bold: true, align: TextAlign.right),
            if (hasRecalc)
              cell(
                sumRecalc.abs() >= 0.005
                    ? formatMoneyNumber(sumRecalc, showSign: true)
                    : '0,00',
                bold: true,
                align: TextAlign.right,
              ),
            cell(formatMoneyNumber(sumPaid),
                bold: true, align: TextAlign.right),
            cell(formatMoneyNumber(sumEnd),
                bold: true, align: TextAlign.right),
          ],
        ),
      ],
    );
  }
}
