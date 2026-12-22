import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/receipt_models.dart';
import '../services/file_export_helper.dart';
import '../services/print_service.dart';
import '../services/receipt_pdf_generator.dart';
import '../utils/app_theme.dart';
import '../utils/money_format.dart';
import 'ios_ui.dart';
import 'print_preview_pane.dart';
import 'printer_selector_bar.dart';

/// Единый просмотр, выбор стандарта/формата, WYSIWYG-превью, сохранение PDF
/// и кроссплатформенная печать чека/квитанции — полный паритет с кассой
/// `CashierReceiptDialog` в `teploservice_flutter`:
/// - 5 стандартов оформления (`Подробный`, `Компактный`, `ЕПД 43/пр`, `ПД-4`, `54-ФЗ`) + выбор по умолчанию;
/// - 8 шаблонов экономии бумаги (`1/8 А4`, `1/4 А4`, `1/2 А4`, `2 копии 1/2`, `2 копии А4`, `Полный А4`, `80 мм`, `58 мм`);
/// - интерактивный выбор сектора на листе А4 (`1–4` / `1–2`) + автосдвиг сектора + линии отреза;
/// - единый блок «Период оплаты» (помесячно, `авансом`, `ост.`, `по реестру`, `доплата, учтён аванс ...`);
/// - векторный CP1251 QR (ГОСТ Р 56042-2014);
/// - `PrinterSelectorBar` + `PrintPreviewPane` (зум 50–300%) + прямая печать / AirPrint / браузер / PDF.
class ReceiptView {
  const ReceiptView._();

  /// Показывает диалог чека и печати по данным `/residents/me/receipt/{doc_id}`.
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

    var hasProviderScope = true;
    try {
      ProviderScope.containerOf(context, listen: false);
    } catch (_) {
      hasProviderScope = false;
    }

    await showDialog<void>(
      context: context,
      builder: (_) {
        final dialog = _ResidentReceiptDialog(data: model);
        return hasProviderScope ? dialog : ProviderScope(child: dialog);
      },
    );
  }

  /// QR-виджет из байтов CP1251 (маркер ST00011, ГОСТ Р 56042-2014).
  static Widget buildQrWidget(
    String? qrBytesB64,
    String? qrString,
    double size, {
    double padding = 6,
  }) {
    final bytes = ReceiptPdfGenerator.qrPayloadBytes(qrBytesB64, qrString);
    if (bytes == null) return const SizedBox.shrink();
    final qr = QrCode.fromUint8List(
      data: bytes,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    return QrImageView.withQr(
      qr: qr,
      size: size,
      padding: EdgeInsets.all(padding),
      backgroundColor: Colors.white,
    );
  }

  /// Собирает PDF-байты чека в выбранном формате и стандарте (`teploservice_flutter`).
  static Future<Uint8List> buildPdfBytes(
    ReceiptDataModel data, {
    ReceiptPrintLayout layout = ReceiptPrintLayout.a4Full,
    ReceiptDisplayStyle style = ReceiptDisplayStyle.detailed,
    int sector = 1,
    bool cutLines = true,
  }) {
    return ReceiptPdfGenerator.generate(
      data: data,
      layout: layout,
      style: style,
      sector: sector,
      cutLines: cutLines,
    );
  }
}

class _ResidentReceiptDialog extends ConsumerStatefulWidget {
  final ReceiptDataModel data;

  const _ResidentReceiptDialog({required this.data});

  @override
  ConsumerState<_ResidentReceiptDialog> createState() =>
      _ResidentReceiptDialogState();
}

class _ResidentReceiptDialogState
    extends ConsumerState<_ResidentReceiptDialog> {
  bool _busy = false;
  String? _busyAction; // 'print' | 'save'
  int _mobileTab = 0; // 0 = Чек (читаемый бланк), 1 = Настройки печати

  PrintPreferences _prefs = const PrintPreferences();
  ReceiptDisplayStyle _activeStyle = ReceiptDisplayStyle.detailed;
  Printer? _selectedPrinter;

  ReceiptDataModel get _data => widget.data;

  @override
  void initState() {
    super.initState();
    _loadPrintPrefs();
  }

  Future<void> _loadPrintPrefs() async {
    final prefs = await ref.read(printServiceProvider).loadPreferences();
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _activeStyle = prefs.receiptStyle;
    });
  }

  Future<void> _updatePrefs(PrintPreferences next) async {
    setState(() => _prefs = next);
    await ref.read(printServiceProvider).savePreferences(next);
  }

  Future<void> _setActiveStyleAsDefault() async {
    final target = _activeStyle;
    await _updatePrefs(_prefs.copyWith(receiptStyle: target));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Стандарт «${target.label}» установлен по умолчанию'),
        backgroundColor: AppTheme.green(context),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _safeFileName() {
    final safeNum =
        _data.receiptNumber.replaceAll(RegExp(r'[^\w\-а-яА-ЯёЁ]'), '_');
    return 'receipt_${safeNum}_${_activeStyle.code}_${_prefs.receiptLayout.code}.pdf';
  }

  Future<void> _handlePrint() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyAction = 'print';
    });
    try {
      final bytes = await ReceiptPdfGenerator.generate(
        data: _data,
        layout: _prefs.receiptLayout,
        style: _activeStyle,
        sector: _prefs.receiptSector,
        cutLines: _prefs.cutLines,
      );
      final printSvc = ref.read(printServiceProvider);
      final result = await printSvc.printPdf(
        bytes: bytes,
        jobName:
            '${_data.hasPayment ? 'Чек' : 'Квитанция'}_${_data.receiptNumber}',
        fallbackFileName: _safeFileName(),
        printer: _selectedPrinter,
        format: ReceiptPdfGenerator.pageFormatFor(_prefs.receiptLayout),
      );
      if (!mounted) return;
      if (result.isPrinted &&
          _prefs.autoAdvanceSector &&
          _prefs.receiptLayout.maxSectors > 1) {
        final nextSector =
            (_prefs.receiptSector % _prefs.receiptLayout.maxSectors) + 1;
        await _updatePrefs(_prefs.copyWith(receiptSector: nextSector));
      }
      if (!mounted) return;
      final bgColor = switch (result.outcome) {
        PrintOutcome.printed => AppTheme.green(context),
        PrintOutcome.openedInTab ||
        PrintOutcome.savedFallback ||
        PrintOutcome.cancelled =>
          AppTheme.orange(context),
        PrintOutcome.failed => AppTheme.red(context),
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message), backgroundColor: bgColor),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Не удалось выполнить печать ($e). Сохраните чек кнопкой «Сохранить PDF».',
          ),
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

  Future<void> _handleSavePdf() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyAction = 'save';
    });
    try {
      final bytes = await ReceiptPdfGenerator.generate(
        data: _data,
        layout: _prefs.receiptLayout,
        style: _activeStyle,
        sector: _prefs.receiptSector,
        cutLines: _prefs.cutLines,
      );
      final saved = await FileExportHelper.exportBytes(
        bytes: bytes,
        fileName: _safeFileName(),
        mimeType: 'application/pdf',
        subject:
            '${_data.hasPayment ? 'Чек' : 'Квитанция'} ${_data.receiptNumber}',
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

  String _itemAnnotation(PaymentPeriodDisplayItem m) {
    if (m.isAdvance) return ' (авансом)';
    if (m.status == 'partial' && m.remaining >= 0.005) {
      return ' (ост. ${formatRub(m.remaining)})';
    }
    if (m.status == 'registry') return '';
    if (m.note.isNotEmpty) return ' (${m.note})';
    return '';
  }

  bool _hasQrPayload(ReceiptDataModel d) =>
      d.totalDebt >= 0.005 &&
      ((d.qrBytesBase64 != null && d.qrBytesBase64!.isNotEmpty) ||
          (d.qrString != null && d.qrString!.isNotEmpty));

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isMobile = size.width < 680;
    if (isMobile) {
      return _buildMobileDialog(context);
    }

    final isWide = size.width >= 860;
    final dialogW = (size.width - 28).clamp(320.0, 1080.0);
    final dialogH = (size.height - 48).clamp(460.0, 800.0);
    final docTitle =
        '${_data.hasPayment ? 'Чек' : 'Квитанция'} ${_data.receiptNumber}';

    return Dialog(
      key: const Key('resident_receipt_dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: SizedBox(
        width: dialogW,
        height: dialogH,
        child: Column(
          children: [
            // Шапка диалога
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
              child: Row(
                children: [
                  IosSquircleIcon(
                    icon: Icons.receipt_long_rounded,
                    color: _data.totalDebt >= 0.005
                        ? AppTheme.red(context)
                        : AppTheme.green(context),
                    size: 32,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          docTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${_activeStyle.label} · ${_prefs.receiptLayout.subtitle}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withAlpha(150),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Содержимое
            Expanded(
              child: isWide
                  ? Row(
                      children: [
                        SizedBox(
                          width: 400,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(14),
                            child: _buildControlsColumn(context),
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: _buildPreviewArea(context),
                          ),
                        ),
                      ],
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildControlsColumn(context),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 360,
                            child: _buildPreviewArea(context),
                          ),
                        ],
                      ),
                    ),
            ),

            // Нижняя панель кнопок
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    key: const Key('receipt_save_pdf_btn'),
                    onPressed: _busy ? null : _handleSavePdf,
                    icon: _busy && _busyAction == 'save'
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Сохранить PDF'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    key: const Key('receipt_print_btn'),
                    onPressed: _busy ? null : _handlePrint,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.green(context),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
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
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileDialog(BuildContext context) {
    final accent = AppTheme.accent(context);
    final surface = Theme.of(context).colorScheme.surface;
    final d = _data;

    return Dialog(
      key: const Key('resident_receipt_dialog'),
      insetPadding: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(),
      backgroundColor: surface,
      child: SafeArea(
        child: KeyedSubtree(
          key: const Key('mobile_receipt_dialog'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Шапка (строка 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
                child: Row(
                  children: [
                    IosSquircleIcon(
                      icon: Icons.receipt_long_rounded,
                      color: d.totalDebt >= 0.005
                          ? AppTheme.red(context)
                          : AppTheme.green(context),
                      size: 30,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${d.hasPayment ? 'Чек' : 'Квитанция'} ${d.receiptNumber}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${_activeStyle.shortLabel} · ${_prefs.receiptLayout.label}'
                            '${_prefs.receiptLayout.maxSectors > 1 ? ' · сектор ${_prefs.receiptSector}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withAlpha(155),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              // Переключатель «Чек» / «Настройки печати»
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<int>(
                    key: const Key('mobile_receipt_tab_toggle'),
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    segments: const [
                      ButtonSegment(
                        value: 0,
                        icon: Icon(Icons.receipt_outlined, size: 16),
                        label: Text('Чек', style: TextStyle(fontSize: 12.5)),
                      ),
                      ButtonSegment(
                        value: 1,
                        icon: Icon(Icons.tune_rounded, size: 16),
                        label: Text(
                          'Настройки печати',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                    selected: {_mobileTab},
                    onSelectionChanged: (s) =>
                        setState(() => _mobileTab = s.first),
                  ),
                ),
              ),

              const Divider(height: 1),

              // Основное содержимое
              Expanded(
                child: _mobileTab == 0
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final st in ReceiptDisplayStyle.values)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: ChoiceChip(
                                        key: Key(
                                          'mobile_receipt_style_${st.code}',
                                        ),
                                        selected: _activeStyle == st,
                                        avatar: _prefs.receiptStyle == st
                                            ? Icon(
                                                Icons.star_rounded,
                                                size: 14,
                                                color: AppTheme.orange(context),
                                              )
                                            : null,
                                        label: Text(
                                          st.shortLabel,
                                          style: const TextStyle(fontSize: 11.5),
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        onSelected: _busy
                                            ? null
                                            : (_) => setState(
                                                  () => _activeStyle = st,
                                                ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (_activeStyle != _prefs.receiptStyle) ...[
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  key: const Key(
                                    'mobile_receipt_style_set_default_btn',
                                  ),
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    backgroundColor: accent.withAlpha(24),
                                  ),
                                  onPressed:
                                      _busy ? null : _setActiveStyleAsDefault,
                                  icon: const Icon(
                                    Icons.star_outline_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    'Сделать «${_activeStyle.shortLabel}» по умолчанию',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            _buildPartialOperationHint(context, d),
                            _buildMobileReadableReceiptSheet(context, d),
                            _chargeDetails(d),
                            const SizedBox(height: 10),
                            InkWell(
                              onTap: () => setState(() => _mobileTab = 1),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.subtleFill(context),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppTheme.glassBorder(context),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.tune_rounded,
                                      size: 18,
                                      color: accent,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Стандарт: ${_activeStyle.shortLabel} · ${_prefs.receiptLayout.label}'
                                        '${_prefs.receiptLayout.maxSectors > 1 ? ' · сектор ${_prefs.receiptSector}' : ''}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      'Изменить',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: accent,
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: accent,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildControlsColumn(context),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 380,
                              child: _buildPreviewArea(context),
                            ),
                          ],
                        ),
                      ),
              ),

              // Нижняя панель кнопок
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('receipt_save_pdf_btn'),
                        onPressed: _busy ? null : _handleSavePdf,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: _busy && _busyAction == 'save'
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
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
                        key: const Key('receipt_print_btn'),
                        onPressed: _busy ? null : _handlePrint,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.green(context),
                          padding: const EdgeInsets.symmetric(vertical: 12),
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
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Крупный читаемый бланк чека для смартфонов (повторяет выбранный стандарт PDF).
  Widget _buildMobileReadableReceiptSheet(
    BuildContext context,
    ReceiptDataModel d,
  ) {
    final style = _activeStyle;
    final isCompactStyle = style == ReceiptDisplayStyle.compact;
    final isEpdStyle = style == ReceiptDisplayStyle.epd43;
    final isPd4Style = style == ReceiptDisplayStyle.pd4;
    final isKktStyle = style == ReceiptDisplayStyle.kkt54;
    final hasPayment = d.hasPayment;
    final titlePrefix = switch (style) {
      ReceiptDisplayStyle.epd43 => 'ПЛАТЁЖНЫЙ ДОКУМЕНТ (№ 43/ПР)',
      ReceiptDisplayStyle.pd4 =>
        hasPayment ? 'КВИТАНЦИЯ (ФОРМА ПД-4)' : 'ИЗВЕЩЕНИЕ (ФОРМА ПД-4)',
      ReceiptDisplayStyle.kkt54 =>
        hasPayment ? 'КАССОВЫЙ ЧЕК / ПРИХОД' : 'СЧЁТ-КВИТАНЦИЯ',
      ReceiptDisplayStyle.compact => hasPayment ? 'ЧЕК (КОМПАКТНЫЙ)' : 'КВИТАНЦИЯ',
      ReceiptDisplayStyle.detailed => hasPayment ? 'ЧЕК' : 'КВИТАНЦИЯ',
    };
    final cashier = (d.cashierName ?? '').trim();
    final svcs = d.visibleServices;
    final bankLine = ReceiptPdfGenerator.bankFooterLine(d.org);
    final qrSum = d.qrAmount >= 0.005 ? d.qrAmount : d.totalDebt;

    const ink = Color(0xFF14171F);
    const muted = Color(0xFF5A6270);

    Widget sectionBar(String label) => Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFEEF4FB),
            border: Border.all(color: const Color(0xFF93C5FD)),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1D4ED8),
            ),
          ),
        );

    return Container(
      key: const Key('mobile_receipt_sheet'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(isPd4Style || isEpdStyle ? 6 : 14),
        border: Border.all(
          color: (isPd4Style || isEpdStyle || isKktStyle)
              ? Colors.black54
              : Colors.grey.shade300,
          width: (isPd4Style || isEpdStyle) ? 1.2 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(18),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: KeyedSubtree(
        key: const Key('unified_receipt_sheet'),
        child: DefaultTextStyle(
          style: const TextStyle(color: ink, fontSize: 13, height: 1.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Организация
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
              if (isKktStyle)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: DashedCutLine(axis: Axis.horizontal),
                )
              else
                const Divider(height: 16, color: Color(0xFFD9DEE7)),

              // Номер и дата
              Text(
                '$titlePrefix ${d.receiptNumber}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
              Text(
                'Дата: ${formatDateRu(d.paymentDate ?? d.periodDate)}'
                '${isPd4Style ? ' · ГОСТ Р 56042-2014' : ''}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: muted),
              ),
              if (d.isOfflinePending) ...[
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.orange.shade400),
                  ),
                  child: Text(
                    'ПРИНЯТО ОФЛАЙН (ОЖИДАЕТ СИНХРОНИЗАЦИИ)',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.orange.shade900,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),

              if (isEpdStyle)
                sectionBar('Раздел 1. Сведения о плательщике и исполнителе'),

              // Банковский блок получателя (ПД-4)
              if (isPd4Style && bankLine.isNotEmpty) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F7FA),
                    border: Border.all(color: Colors.black38),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ПОЛУЧАТЕЛЬ ПЛАТЕЖА (ФОРМА ПД-4)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(bankLine, style: const TextStyle(fontSize: 11.5)),
                      Text(
                        'Назначение: Оплата ЖКУ л/с ${d.accountNumber ?? '—'}',
                        style: const TextStyle(fontSize: 11.5, color: muted),
                      ),
                    ],
                  ),
                ),
              ],

              // Абонент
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

              if (isKktStyle)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: DashedCutLine(axis: Axis.horizontal),
                )
              else
                const Divider(height: 18, color: Color(0xFFD9DEE7)),

              if (isEpdStyle && svcs.any((s) => s.readings.isNotEmpty)) ...[
                sectionBar('Раздел 2. Показания приборов учёта'),
                for (final s in svcs)
                  if (s.readings.isNotEmpty) Text(s.readings),
              ],
              if (isEpdStyle)
                sectionBar('Раздел 3. Расчёт размера платы по услугам'),

              // Услуги (адаптивно по выбранному стандарту)
              if (isCompactStyle) ...[
                Text(
                  'Долг на начало: ${formatRub(d.totalDebtStart)} · Начислено: ${formatRub(d.totalCharged)}'
                  '${d.totalRecalc.abs() >= 0.005 ? ' · Перерасчёт: ${formatRub(d.totalRecalc, showSign: true)}' : ''}',
                  style: const TextStyle(fontSize: 12, color: muted),
                ),
                if (svcs.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${d.targetedPayment ? 'По услуге' : 'Услуги'}: ${svcs.map((s) => s.label).join(', ')}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ] else if (isKktStyle) ...[
                for (var idx = 0; idx < svcs.length; idx++) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${idx + 1}. ${svcs[idx].label}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        '= ${formatRub(svcs[idx].paid >= 0.005 ? svcs[idx].paid : svcs[idx].debtEnd)}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '   1.000 x ${formatMoneyNumber(svcs[idx].paid >= 0.005 ? svcs[idx].paid : svcs[idx].debtEnd)} · БЕЗ НДС',
                    style: const TextStyle(fontSize: 11, color: muted),
                  ),
                  const SizedBox(height: 4),
                ],
              ] else ...[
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
                    'Долг на начало: ${formatMoneyNumber(s.debtStart)} · Начислено: ${formatMoneyNumber(s.charged)}'
                    '${s.recalc.abs() >= 0.005 ? ' · Перерасчёт: ${formatMoneyNumber(s.recalc, showSign: true)}' : ''}'
                    ' · Оплачено: ${formatMoneyNumber(s.paid)}'
                    ' · Итого: ${formatMoneyNumber(s.debtEnd)}',
                    style: const TextStyle(fontSize: 11.5, color: muted),
                  ),
                  const SizedBox(height: 6),
                ],
              ],

              if (isKktStyle)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: DashedCutLine(axis: Axis.horizontal),
                )
              else
                const Divider(
                  height: 16,
                  thickness: 1.2,
                  color: Color(0xFFBFC6D4),
                ),

              // Главный итог
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isKktStyle
                          ? (hasPayment ? 'ИТОГ (ПРИХОД):' : 'ИТОГ К ОПЛАТЕ:')
                          : (hasPayment
                              ? 'ИТОГО ОПЛАЧЕНО:'
                              : (d.totalDebt >= 0.005
                                  ? 'ИТОГО К ОПЛАТЕ:'
                                  : d.overpayment >= 0.005
                                      ? 'ПЕРЕПЛАТА:'
                                      : 'ЗАДОЛЖЕННОСТИ НЕТ:')),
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
                          : (d.totalDebt >= 0.005 ? d.totalDebt : d.overpayment),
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
              if (d.totalDebt < 0.005)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDF8F3),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: const Color(0xFF1E6F4E),
                          width: 0.9,
                        ),
                      ),
                      child: Text(
                        hasPayment ? 'ОПЛАЧЕНО · ДОЛГА НЕТ' : 'ДОЛГА НЕТ',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E6F4E),
                        ),
                      ),
                    ),
                  ),
                ),
              if (isKktStyle)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'СУММА БЕЗ НДС:',
                        style: TextStyle(fontSize: 11.5, color: muted),
                      ),
                      Text(
                        formatRub(
                          hasPayment
                              ? d.totalPaid
                              : (d.totalDebt >= 0.005 ? d.totalDebt : 0.0),
                        ),
                        style: const TextStyle(fontSize: 11.5, color: muted),
                      ),
                    ],
                  ),
                ),

              // Период оплаты: заголовок + помесячная расшифровка (+ авансом / note) + аванс
              if (d.effectivePaymentPeriodDisplay != null) ...[
                const SizedBox(height: 10),
                if (isEpdStyle)
                  sectionBar(
                    'Раздел 4. Период оплаты, аванс и справочные сведения',
                  ),
                () {
                  final ppd = d.effectivePaymentPeriodDisplay!;
                  final showRows = !isCompactStyle && !isPd4Style;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (ppd.header.isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: const BoxDecoration(
                              color: Color(0xFFEEF4FB),
                              border: Border(
                                left: BorderSide(
                                  color: Color(0xFF1D4ED8),
                                  width: 3,
                                ),
                              ),
                            ),
                            child: RichText(
                              text: TextSpan(
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  height: 1.35,
                                  color: ink,
                                ),
                                children: [
                                  const TextSpan(
                                    text: 'Период оплаты: ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                  ),
                                  TextSpan(
                                    text: ppd.header,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (showRows && ppd.items.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        for (final m in ppd.items)
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 3.5),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: Color(0xFFE8ECF2),
                                  width: 0.7,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: RichText(
                                    text: TextSpan(
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: ink,
                                      ),
                                      children: [
                                        TextSpan(
                                          text: m.displayLabel,
                                          style: TextStyle(
                                            fontWeight: m.isAdvance
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                        if (m.isAdvance)
                                          TextSpan(
                                            text: ' (авансом)',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.teal.shade800,
                                            ),
                                          )
                                        else if (m.status == 'partial' &&
                                            m.remaining >= 0.005)
                                          TextSpan(
                                            text:
                                                ' (ост. ${formatRub(m.remaining)})',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: muted,
                                            ),
                                          )
                                        else if (m.status == 'registry')
                                          const TextSpan(text: '')
                                        else if (m.note.isNotEmpty)
                                          TextSpan(
                                            text: ' (${m.note})',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: muted,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  formatRub(m.amount),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ] else if (!showRows && ppd.items.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Закрыто периодов: ${ppd.items.length} мес.',
                          style: const TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                      if (ppd.hasOverpayment) ...[
                        const SizedBox(height: 8),
                        Container(
                          key: const Key('receipt_advance_box'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF7F1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF8BD0B2)),
                          ),
                          child: Text(
                            ppd.overpaymentText!,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Colors.teal.shade900,
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
                }(),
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
                    d.advanceBreakdown?.text.isNotEmpty == true
                        ? d.advanceBreakdown!.text
                        : 'Переплата (аванс): ${formatRub(d.overpayment)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Colors.teal.shade900,
                    ),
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

              // Долг по периодам / услугам
              if (d.totalDebt >= 0.005 &&
                  (d.debtBreakdown.isNotEmpty ||
                      d.debtPeriodLabel.isNotEmpty)) ...[
                const SizedBox(height: 8),
                Text(
                  d.debtBreakdown.isNotEmpty &&
                          d.debtBreakdown.every((b) => b.kind == 'service')
                      ? 'Задолженность по услугам:'
                      : 'Задолженность за периоды:',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (d.debtBreakdown.isNotEmpty)
                  for (final b in d.debtBreakdown)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '• ${b.displayLabel} — ${formatRub(b.amount)}',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    )
                else
                  Text(d.debtPeriodLabel, style: const TextStyle(fontSize: 12.5)),
              ],

              // Итоговое сальдо после оплаты (без дублирования аванса)
              if (hasPayment &&
                  (d.totalDebt >= 0.005 ||
                      ((d.effectivePaymentPeriodDisplay == null ||
                              !d.effectivePaymentPeriodDisplay!
                                  .hasOverpayment) &&
                          d.overpayment < 0.005))) ...[
                const SizedBox(height: 8),
                Text(
                  d.totalDebt >= 0.005
                      ? (d.balanceAfterPayment?.label ??
                          'Остаток долга после оплаты: ${formatRub(d.totalDebt)}')
                      : (d.effectivePaymentPeriodDisplay?.toShort != null &&
                              d.effectivePaymentPeriodDisplay!.items
                                  .any((it) => it.isAdvance)
                          ? 'Задолженности нет · оплачено по ${d.effectivePaymentPeriodDisplay!.toShort} включительно'
                          : 'Задолженность погашена полностью (0,00 ₽)'),
                  key: const Key('receipt_balance_after_text'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: d.totalDebt >= 0.005
                        ? Colors.red.shade800
                        : Colors.green.shade800,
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

              // CP1251 QR-код при наличии долга (ГОСТ Р 56042-2014)
              if (d.totalDebt >= 0.005) ...[
                const SizedBox(height: 12),
                if (_hasQrPayload(d))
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
                          164,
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
              ],

              // 3 информационных QR-кода (всегда, независимо от наличия задолженности)
              if (d.effectiveInfoQrs.isNotEmpty) ...[
                const SizedBox(height: 12),
                _buildInfoQrsStrip(
                  d,
                  qrSize: 82,
                  fs: 10.5,
                  showHeading: true,
                  widgetKey: const Key('receipt_info_qrs_strip'),
                ),
              ],

              // Банковские реквизиты / Подпись ПД-4 / Футер ККТ
              if (isPd4Style) ...[
                const SizedBox(height: 10),
                const Text(
                  'Подпись плательщика ___________________',
                  style: TextStyle(fontSize: 12, color: ink),
                ),
              ] else if (bankLine.isNotEmpty) ...[
                const Divider(height: 18, color: Color(0xFFE3E7EE)),
                Text(
                  bankLine,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: muted),
                ),
              ],
              if (isKktStyle) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: DashedCutLine(axis: Axis.horizontal),
                ),
                const Text(
                  'СПАСИБО ЗА СВОЕВРЕМЕННУЮ ОПЛАТУ!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Подсказка в режиме отдельной операции, если за этот же месяц оплачены
  /// и другие услуги (полный паритет с `CashierReceiptDialog`).
  Widget _buildPartialOperationHint(BuildContext context, ReceiptDataModel d) {
    if (d.receiptScope != 'operation') return const SizedBox.shrink();
    final docPaid = d.documentTotalPaid ?? 0.0;
    if (docPaid - d.totalPaid < 0.01) return const SizedBox.shrink();
    final orange = AppTheme.orange(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        key: const Key('receipt_partial_operation_banner'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: orange.withAlpha(24),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: orange.withAlpha(110)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 16, color: orange),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Показана 1 оплата (${formatRub(d.totalPaid)}). '
                'Всего за месяц оплачено ${formatRub(docPaid)} (есть другие оплаченные услуги).',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chargeDetails(ReceiptDataModel d) {
    final lines = d.visibleServices.where((s) => s.breakdown != null);
    if (lines.isEmpty) return const SizedBox.shrink();
    return IosGlassCard(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ExpansionTile(
        key: const Key('receipt_charge_details'),
        tilePadding: EdgeInsets.zero,
        leading: const Icon(Icons.calculate_outlined),
        title: const Text('Как рассчитана плата'),
        childrenPadding: const EdgeInsets.only(bottom: 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final service in lines) ...[
            const Divider(),
            Text(service.label, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (service.readings.isNotEmpty) Text(service.readings),
            if (service.summary.isNotEmpty) Text(service.summary),
            if (service.formula.isNotEmpty) SelectableText(service.formula),
            if (service.recalc.abs() >= 0.005)
              Text('Перерасчёт ${formatRub(service.recalc, showSign: true)}'),
          ],
        ],
      ),
    );
  }

  Widget _buildControlsColumn(BuildContext context) {
    final d = _data;
    final accent = AppTheme.accent(context);
    final green = AppTheme.green(context);
    final orange = AppTheme.orange(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPartialOperationHint(context, d),
        _chargeDetails(d),
        // ── Блок оплаченных месяцев, переплаты и итогового сальдо ──
        Container(
          key: const Key('receipt_breakdown_card'),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppTheme.subtleFill(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.glassBorder(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      d.hasPayment
                          ? 'Оплачено: ${formatRub(d.totalPaid)}'
                          : (d.totalDebt >= 0.005
                              ? 'К оплате: ${formatRub(d.totalDebt)}'
                              : d.overpayment >= 0.005
                                  ? 'Переплата: ${formatRub(d.overpayment)}'
                                  : 'Долга нет'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: d.hasPayment
                            ? green
                            : (d.totalDebt >= 0.005
                                ? AppTheme.red(context)
                                : green),
                      ),
                    ),
                  ),
                  if (d.isOfflinePending)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: orange.withAlpha(30),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Офлайн',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: orange,
                        ),
                      ),
                    ),
                ],
              ),
              if (d.totalDebtStart.abs() >= 0.005 ||
                  d.totalCharged.abs() >= 0.005 ||
                  d.totalRecalc.abs() >= 0.005) ...[
                const SizedBox(height: 4),
                Text(
                  'Долг на начало: ${formatRub(d.totalDebtStart)} · Начислено: ${formatRub(d.totalCharged)}'
                  '${d.totalRecalc.abs() >= 0.005 ? ' · Перерасчёт: ${formatRub(d.totalRecalc, showSign: true)}' : ''}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurface.withAlpha(170),
                  ),
                ),
              ],
              if (d.visibleServices.isNotEmpty) ...[
                const SizedBox(height: 4),
                for (final s in d.visibleServices)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        formatRub(d.hasPayment ? s.paid : s.debtEnd),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
              ],
              if (d.effectivePaymentPeriodDisplay != null) ...[
                const SizedBox(height: 8),
                () {
                  final ppd = d.effectivePaymentPeriodDisplay!;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (ppd.header.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withAlpha(20),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: accent.withAlpha(80)),
                          ),
                          child: Text(
                            'Период оплаты: ${ppd.header}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      for (final m in ppd.items)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '• ${m.displayLabel}${_itemAnnotation(m)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: m.isAdvance
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                formatRub(m.amount),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (ppd.hasOverpayment) ...[
                        const SizedBox(height: 6),
                        Container(
                          key: const Key('receipt_advance_box'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.systemMint.withAlpha(28),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppTheme.systemMint.withAlpha(110),
                            ),
                          ),
                          child: Text(
                            ppd.overpaymentText!,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
                }(),
              ],
              if (d.recalcLines.isNotEmpty) ...[
                const SizedBox(height: 6),
                for (final rl in d.recalcLines)
                  Text(
                    '${rl['label']} ${rl['value']}'.trim(),
                    style: const TextStyle(fontSize: 11.5),
                  ),
              ],
              if (d.totalDebt >= 0.005 &&
                  (d.debtBreakdown.isNotEmpty ||
                      d.debtPeriodLabel.isNotEmpty)) ...[
                const SizedBox(height: 6),
                Text(
                  d.debtBreakdown.isNotEmpty &&
                          d.debtBreakdown.every((b) => b.kind == 'service')
                      ? 'Задолженность по услугам:'
                      : 'Задолженность за периоды:',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (d.debtBreakdown.isNotEmpty)
                  for (final b in d.debtBreakdown)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '• ${b.displayLabel}: ${formatRub(b.amount)}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    )
                else
                  Text(d.debtPeriodLabel, style: const TextStyle(fontSize: 12)),
              ],
              if (d.balanceAfterPayment != null &&
                  (d.totalDebt >= 0.005 ||
                      d.effectivePaymentPeriodDisplay == null ||
                      !d.effectivePaymentPeriodDisplay!.hasOverpayment)) ...[
                const SizedBox(height: 6),
                Text(
                  d.totalDebt < 0.005
                      ? (d.effectivePaymentPeriodDisplay?.toShort != null &&
                              d.effectivePaymentPeriodDisplay!.items
                                  .any((it) => it.isAdvance)
                          ? 'Задолженность: 0,00 ₽ · оплачено по ${d.effectivePaymentPeriodDisplay!.toShort}'
                          : 'Задолженность: 0,00 ₽')
                      : d.balanceAfterPayment!.label,
                  key: const Key('receipt_balance_after_text'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Выбор стандарта / стиля чека (5 вариантов + по умолчанию) ──
        Row(
          children: [
            const Expanded(
              child: Text(
                'Стандарт отображения чека',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              _activeStyle.standardRef,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final style in ReceiptDisplayStyle.values)
              ChoiceChip(
                key: Key('receipt_style_${style.code}'),
                selected: _activeStyle == style,
                avatar: _prefs.receiptStyle == style
                    ? Icon(Icons.star_rounded, size: 14, color: orange)
                    : null,
                label: Text(style.label, style: const TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                onSelected: _busy
                    ? null
                    : (_) => setState(() => _activeStyle = style),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  _activeStyle.subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withAlpha(155),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (_activeStyle == _prefs.receiptStyle)
                Container(
                  key: const Key('receipt_style_is_default_badge'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: green.withAlpha(26),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: green.withAlpha(90)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.star_rounded, size: 13, color: green),
                      const SizedBox(width: 3),
                      Text(
                        'По умолчанию',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: green,
                        ),
                      ),
                    ],
                  ),
                )
              else
                FilledButton.tonalIcon(
                  key: const Key('receipt_style_set_default_btn'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: _busy ? null : _setActiveStyleAsDefault,
                  icon: const Icon(Icons.star_outline_rounded, size: 14),
                  label: const Text('По умолчанию'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Выбор формата / шаблона (8 вариантов) ──
        const Text(
          'Формат печати (экономия бумаги)',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final layout in ReceiptPrintLayout.values)
              ChoiceChip(
                key: Key('receipt_layout_${layout.code}'),
                selected: _prefs.receiptLayout == layout,
                label: Text(layout.label, style: const TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                onSelected: _busy
                    ? null
                    : (_) {
                        final clamped =
                            _prefs.receiptSector.clamp(1, layout.maxSectors);
                        _updatePrefs(_prefs.copyWith(
                          receiptLayout: layout,
                          receiptSector: clamped,
                        ));
                      },
              ),
          ],
        ),

        // ── Интерактивный селектор сектора на листе А4 ──
        if (_prefs.receiptLayout.maxSectors > 1) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Сектор на листе А4',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                'Сектор ${_prefs.receiptSector} из ${_prefs.receiptLayout.maxSectors}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _buildSectorSelectorGrid(context, accent),
          SwitchListTile.adaptive(
            key: const Key('receipt_auto_advance_switch'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Автосдвиг сектора после печати',
              style: TextStyle(fontSize: 12.5),
            ),
            subtitle: Text(
              'После последнего сектора печать продолжится с первого',
              style: const TextStyle(fontSize: 11),
            ),
            value: _prefs.autoAdvanceSector,
            onChanged: (v) =>
                _updatePrefs(_prefs.copyWith(autoAdvanceSector: v)),
          ),
        ],

        if (_prefs.receiptLayout.supportsCutLines)
          SwitchListTile.adaptive(
            key: const Key('receipt_cut_lines_switch'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Пунктирные линии отреза',
              style: TextStyle(fontSize: 12.5),
            ),
            value: _prefs.cutLines,
            onChanged: (v) => _updatePrefs(_prefs.copyWith(cutLines: v)),
          ),

        const SizedBox(height: 10),
        PrinterSelectorBar(
          selectedPrinterUrl: _prefs.defaultPrinterUrl,
          onPrinterSelected: (p) {
            _selectedPrinter = p;
            _updatePrefs(
              p == null
                  ? _prefs.copyWith(clearPrinter: true)
                  : _prefs.copyWith(
                      defaultPrinterUrl: p.url,
                      defaultPrinterName: p.name,
                    ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSectorSelectorGrid(BuildContext context, Color accent) {
    final maxS = _prefs.receiptLayout.maxSectors;
    if (maxS >= 4) {
      return SizedBox(
        width: 150,
        child: GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 1.3,
          children: [
            for (var s = 1; s <= maxS; s++) _sectorTile(s, 'Сектор $s', accent),
          ],
        ),
      );
    }
    return Row(
      children: [
        Expanded(child: _sectorTile(1, 'Верхняя 1/2 (сектор 1)', accent)),
        const SizedBox(width: 8),
        Expanded(child: _sectorTile(2, 'Нижняя 1/2 (сектор 2)', accent)),
      ],
    );
  }

  Widget _sectorTile(int sector, String label, Color accent) {
    final active = _prefs.receiptSector == sector;
    return InkWell(
      key: Key('receipt_sector_tile_$sector'),
      onTap: () => _updatePrefs(_prefs.copyWith(receiptSector: sector)),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? accent.withAlpha(36) : AppTheme.subtleFill(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? accent : AppTheme.glassBorder(context),
            width: active ? 1.5 : 0.8,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w500,
            color: active ? accent : null,
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewArea(BuildContext context) {
    final layout = _prefs.receiptLayout;
    final aspect = switch (layout) {
      ReceiptPrintLayout.thermal80 => 0.48,
      ReceiptPrintLayout.thermal58 => 0.40,
      _ => 210 / 297,
    };

    return PrintPreviewPane(
      aspectRatio: aspect,
      subtitle:
          'Стандарт: ${_activeStyle.label} · Макет: ${layout.label}${layout.maxSectors > 1 ? ' · сектор ${_prefs.receiptSector}' : ''}',
      sheetChild: KeyedSubtree(
        key: const Key('unified_receipt_sheet'),
        child: _buildWysiwygSheet(_data, layout),
      ),
    );
  }

  Widget _buildWysiwygSheet(ReceiptDataModel d, ReceiptPrintLayout layout) {
    final sector = _prefs.receiptSector.clamp(1, layout.maxSectors);
    final cut = _prefs.cutLines;

    if (layout == ReceiptPrintLayout.a4Quarter || layout == ReceiptPrintLayout.a4Eighth) {
      final rows = layout.maxSectors ~/ 2;
      Widget cell(int index) {
        if (sector != index) return _emptySectorPlaceholder(index);
        final card = _miniReceiptCard(d, compact: true);
        return rows == 2 ? card : FittedBox(child: SizedBox(width: 340, height: 480, child: card));
      }
      return Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            for (var row = 0; row < rows; row++) ...[
              if (row > 0 && cut) const DashedCutLine(axis: Axis.horizontal),
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: cell(row * 2 + 1)),
                    if (cut) const DashedCutLine(axis: Axis.vertical),
                    Expanded(child: cell(row * 2 + 2)),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (layout == ReceiptPrintLayout.a4Half) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Expanded(
              child: sector == 1
                  ? _miniReceiptCard(d, compact: false)
                  : _emptySectorPlaceholder(1),
            ),
            if (cut) const DashedCutLine(axis: Axis.horizontal),
            Expanded(
              child: sector == 2
                  ? _miniReceiptCard(d, compact: false)
                  : _emptySectorPlaceholder(2),
            ),
          ],
        ),
      );
    }

    if (layout == ReceiptPrintLayout.a4TwoCopiesHalf) {
      final pair = Row(
        children: [
          Expanded(
            child: _miniReceiptCard(d, compact: true, badge: 'Абоненту'),
          ),
          if (cut) const DashedCutLine(axis: Axis.vertical),
          Expanded(
            child: _miniReceiptCard(d, compact: true, badge: 'Кассиру'),
          ),
        ],
      );
      return Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            Expanded(child: sector == 1 ? pair : _emptySectorPlaceholder(1)),
            if (cut) const DashedCutLine(axis: Axis.horizontal),
            Expanded(child: sector == 2 ? pair : _emptySectorPlaceholder(2)),
          ],
        ),
      );
    }

    if (layout == ReceiptPrintLayout.a4TwoCopiesFull) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Expanded(
              child: _miniReceiptCard(d, compact: false, badge: 'Абоненту'),
            ),
            if (cut) const DashedCutLine(axis: Axis.horizontal),
            Expanded(
              child: _miniReceiptCard(d, compact: false, badge: 'Кассиру'),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(10),
      child: _miniReceiptCard(d, compact: layout.isThermal),
    );
  }

  Widget _emptySectorPlaceholder(int s) {
    return Container(
      margin: const EdgeInsets.all(4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        'Чистая зона (сектор $s)',
        style: TextStyle(fontSize: 8, color: Colors.grey.shade400),
      ),
    );
  }

  Widget _miniReceiptCard(
    ReceiptDataModel d, {
    required bool compact,
    String? badge,
  }) {
    return switch (_activeStyle) {
      ReceiptDisplayStyle.compact =>
        _miniCompactCard(d, compact: compact, badge: badge),
      ReceiptDisplayStyle.epd43 =>
        _miniEpd43Card(d, compact: compact, badge: badge),
      ReceiptDisplayStyle.pd4 =>
        _miniPd4Card(d, compact: compact, badge: badge),
      ReceiptDisplayStyle.kkt54 =>
        _miniKkt54Card(d, compact: compact, badge: badge),
      ReceiptDisplayStyle.detailed =>
        _miniDetailedCard(d, compact: compact, badge: badge),
    };
  }

  /// Таблица услуг в WYSIWYG-превью (1-в-1 как в печатном PDF).
  Widget _miniServicesTable(
    ReceiptDataModel d, {
    required bool compact,
    bool numbered = false,
  }) {
    final svcs = d.visibleServices;
    if (svcs.isEmpty) return const SizedBox.shrink();

    final hasRecalc = svcs.any((s) => s.recalc.abs() >= 0.005) ||
        d.totalRecalc.abs() >= 0.005;
    final tableFs =
        compact ? (hasRecalc ? 4.8 : 5.2) : (hasRecalc ? 6.6 : 7.2);
    final padH = compact ? 2.0 : 3.5;
    final padV = compact ? 1.3 : 2.2;

    final sumStart = svcs.fold<double>(0.0, (a, s) => a + s.debtStart);
    final sumCharged = svcs.fold<double>(0.0, (a, s) => a + s.charged);
    final sumRecalc = svcs.fold<double>(0.0, (a, s) => a + s.recalc);
    final sumPaid = svcs.fold<double>(0.0, (a, s) => a + s.paid);
    final sumEnd = d.overpayment >= 0.005 ? -d.overpayment : d.totalDebt;

    Widget cell(
      String text, {
      bool bold = false,
      TextAlign align = TextAlign.left,
      bool fitSingleLine = false,
    }) {
      final textWidget = Text(
        text,
        textAlign: align,
        softWrap: !fitSingleLine,
        maxLines: fitSingleLine ? 1 : 2,
        overflow:
            fitSingleLine ? TextOverflow.visible : TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: tableFs,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          color: const Color(0xFF14171F),
          height: 1.15,
        ),
      );
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
        child: fitSingleLine
            ? FittedBox(
                fit: BoxFit.scaleDown,
                alignment: align == TextAlign.right
                    ? Alignment.centerRight
                    : (align == TextAlign.center
                        ? Alignment.center
                        : Alignment.centerLeft),
                child: textWidget,
              )
            : textWidget,
      );
    }

    final colWidths = <int, TableColumnWidth>{
      if (numbered) 0: const FlexColumnWidth(0.5),
      (numbered ? 1 : 0): FlexColumnWidth(hasRecalc ? 2.15 : 2.35),
      (numbered ? 2 : 1): const FlexColumnWidth(1.75),
      (numbered ? 3 : 2): const FlexColumnWidth(1.75),
      if (hasRecalc) (numbered ? 4 : 3): const FlexColumnWidth(1.7),
      (numbered ? (hasRecalc ? 5 : 4) : (hasRecalc ? 4 : 3)):
          const FlexColumnWidth(1.7),
      (numbered ? (hasRecalc ? 6 : 5) : (hasRecalc ? 5 : 4)):
          const FlexColumnWidth(1.6),
    };

    return Padding(
      padding:
          EdgeInsets.only(top: compact ? 2 : 3.5, bottom: compact ? 2 : 3.5),
      child: Table(
        key: const Key('preview_services_table'),
        border: TableBorder.all(color: const Color(0xFF64748B), width: 0.9),
        columnWidths: colWidths,
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: const BoxDecoration(color: Color(0xFFEDF1F7)),
            children: [
              if (numbered)
                cell('№',
                    bold: true,
                    align: TextAlign.center,
                    fitSingleLine: true),
              cell(numbered ? 'Вид услуги' : 'Услуга',
                  bold: true, fitSingleLine: true),
              cell('Долг на начало',
                  bold: true, align: TextAlign.right, fitSingleLine: true),
              cell('Начислено',
                  bold: true, align: TextAlign.right, fitSingleLine: true),
              if (hasRecalc)
                cell('Перерасчёт',
                    bold: true, align: TextAlign.right, fitSingleLine: true),
              cell('Оплачено',
                  bold: true, align: TextAlign.right, fitSingleLine: true),
              cell('Итого',
                  bold: true, align: TextAlign.right, fitSingleLine: true),
            ],
          ),
          for (var i = 0; i < svcs.length; i++)
            TableRow(
              decoration: i.isOdd
                  ? const BoxDecoration(color: Color(0xFFF5F7FA))
                  : null,
              children: [
                if (numbered)
                  cell('${i + 1}',
                      align: TextAlign.center, fitSingleLine: true),
                cell(svcs[i].label),
                cell(formatMoneyNumber(svcs[i].debtStart),
                    align: TextAlign.right, fitSingleLine: true),
                cell(formatMoneyNumber(svcs[i].charged),
                    align: TextAlign.right, fitSingleLine: true),
                if (hasRecalc)
                  cell(
                    svcs[i].recalc.abs() >= 0.005
                        ? formatMoneyNumber(svcs[i].recalc, showSign: true)
                        : '0,00',
                    align: TextAlign.right,
                    fitSingleLine: true,
                  ),
                cell(formatMoneyNumber(svcs[i].paid),
                    align: TextAlign.right, fitSingleLine: true),
                cell(formatMoneyNumber(svcs[i].debtEnd),
                    align: TextAlign.right, fitSingleLine: true),
              ],
            ),
          TableRow(
            decoration: const BoxDecoration(color: Color(0xFFEDF1F7)),
            children: [
              if (numbered) cell('', bold: true),
              cell('ИТОГО', bold: true, fitSingleLine: true),
              cell(formatMoneyNumber(sumStart),
                  bold: true, align: TextAlign.right, fitSingleLine: true),
              cell(formatMoneyNumber(sumCharged),
                  bold: true, align: TextAlign.right, fitSingleLine: true),
              if (hasRecalc)
                cell(
                  sumRecalc.abs() >= 0.005
                      ? formatMoneyNumber(sumRecalc, showSign: true)
                      : '0,00',
                  bold: true,
                  align: TextAlign.right,
                  fitSingleLine: true,
                ),
              cell(formatMoneyNumber(sumPaid),
                  bold: true, align: TextAlign.right, fitSingleLine: true),
              cell(formatMoneyNumber(sumEnd),
                  bold: true, align: TextAlign.right, fitSingleLine: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniDetailedCard(
    ReceiptDataModel d, {
    required bool compact,
    String? badge,
  }) {
    final fs = compact ? 7.0 : 9.0;
    return Container(
      key: const Key('preview_style_detailed'),
      margin: const EdgeInsets.all(3),
      padding: EdgeInsets.all(compact ? 5 : 8),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade400, width: 0.7),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  d.org['name']?.isNotEmpty == true ? d.org['name']! : 'УК',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fs + 0.8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                d.receiptNumber,
                style: TextStyle(fontSize: fs, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (badge != null)
            Text(
              badge,
              style: TextStyle(fontSize: fs - 1, color: Colors.grey.shade700),
            ),
          if (d.isOfflinePending)
            Text(
              'ПРИНЯТО ОФЛАЙН',
              style: TextStyle(
                fontSize: fs - 0.5,
                fontWeight: FontWeight.w800,
                color: Colors.deepOrange,
              ),
            ),
          const Divider(height: 6),
          Expanded(
            child: ClipRect(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Л/С ${d.accountNumber ?? '—'} · ${d.fio ?? '—'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: fs),
                    ),
                    if ((d.address ?? '').isNotEmpty)
                      Text(
                        d.address!,
                        style: TextStyle(
                          fontSize: fs - 0.5,
                          color: Colors.black54,
                        ),
                      ),
                    if ((d.cashierName ?? '').trim().isNotEmpty)
                      Text(
                        'Кассир: ${d.cashierName!.trim()}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: fs - 0.6,
                          color: Colors.black54,
                        ),
                      ),
                    _miniServicesTable(d, compact: compact, numbered: false),
                    Container(
                      margin: const EdgeInsets.only(bottom: 2),
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 4 : 6,
                        vertical: compact ? 2 : 3,
                      ),
                      decoration: BoxDecoration(
                        color: d.totalDebt >= 0.005 && !d.hasPayment
                            ? const Color(0xFFFEF2F2)
                            : const Color(0xFFF5F7FA),
                        borderRadius: BorderRadius.circular(2.5),
                        border: Border.all(
                          color: d.totalDebt >= 0.005 && !d.hasPayment
                              ? Colors.red.shade700
                              : const Color(0xFF94A3B8),
                          width: 0.7,
                        ),
                      ),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 2,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            d.hasPayment
                                ? 'ИТОГО ОПЛАЧЕНО: ${formatRub(d.totalPaid)}'
                                : (d.totalDebt >= 0.005
                                    ? 'ИТОГО К ОПЛАТЕ: ${formatRub(d.totalDebt)}'
                                    : 'ЗАДОЛЖЕННОСТИ НЕТ'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: fs + 0.5,
                              fontWeight: FontWeight.w800,
                              color: d.hasPayment
                                  ? Colors.green.shade800
                                  : (d.totalDebt >= 0.005
                                      ? Colors.red.shade800
                                      : Colors.green.shade800),
                            ),
                          ),
                          if (d.totalDebt < 0.005)
                            _miniPaidNoDebtBadge(d.hasPayment, fs: fs),
                        ],
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (d.targetedPayment &&
                                  d.services.any((s) => s.paid >= 0.005))
                                () {
                                  final paidSvcs = d.services
                                      .where((s) => s.paid >= 0.005)
                                      .toList();
                                  final names =
                                      paidSvcs.map((s) => s.label).join(', ');
                                  final chg = paidSvcs.fold<double>(
                                    0,
                                    (acc, s) => acc + s.charged,
                                  );
                                  return Text(
                                    'По услуге: $names${chg >= 0.005 ? ' (${formatMoneyNumber(chg)} ₽/мес)' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: fs - 0.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.black87,
                                    ),
                                  );
                                }(),
                              _miniPeriodAndDebtSection(
                                d,
                                fs: fs,
                                compact: compact,
                                showMonthRows: true,
                              ),
                            ],
                          ),
                        ),
                        if (_hasQrPayload(d))
                          ReceiptView.buildQrWidget(
                            d.qrBytesBase64,
                            d.qrString,
                            compact ? 38 : 58,
                            padding: 2,
                          ),
                      ],
                    ),
                    if (d.effectiveInfoQrs.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      _buildInfoQrsStrip(
                        d,
                        qrSize: compact ? 22 : 34,
                        fs: (fs - 1.4).clamp(4.6, 8.0),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openInfoQrUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Widget _buildInfoQrsStrip(
    ReceiptDataModel d, {
    required double qrSize,
    required double fs,
    bool showHeading = false,
    Key? widgetKey,
  }) {
    final items = d.effectiveInfoQrs
        .where((e) => e.url.trim().isNotEmpty)
        .take(3)
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();

    return Container(
      key: widgetKey,
      padding: EdgeInsets.only(top: showHeading ? 8 : 3),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: Color(0xFFE3E7EE), width: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showHeading) ...[
            Text(
              'Полезные сервисы (отсканируйте камерой или нажмите)',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: fs,
                fontWeight: FontWeight.w700,
                color: Colors.black54,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in items)
                Expanded(
                  child: Tooltip(
                    message: item.url,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => _openInfoQrUrl(item.url),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 1,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                border: Border.all(
                                  color: const Color(0xFFE3E7EE),
                                  width: 0.6,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: QrImageView(
                                data: item.url,
                                size: qrSize,
                                padding: EdgeInsets.all(qrSize >= 60 ? 3 : 1),
                                backgroundColor: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: fs,
                                fontWeight: FontWeight.w700,
                                color: Colors.black87,
                                height: 1.15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniPaidNoDebtBadge(bool hasPayment, {required double fs}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
      decoration: BoxDecoration(
        color: const Color(0xFFEDF8F3),
        borderRadius: BorderRadius.circular(2.5),
        border: Border.all(color: const Color(0xFF1E6F4E), width: 0.7),
      ),
      child: Text(
        hasPayment ? 'ОПЛАЧЕНО · ДОЛГА НЕТ' : 'ДОЛГА НЕТ',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: (fs - 1.3).clamp(4.6, 8.0),
          fontWeight: FontWeight.w800,
          color: const Color(0xFF1E6F4E),
        ),
      ),
    );
  }

  Widget _miniCompactCard(
    ReceiptDataModel d, {
    required bool compact,
    String? badge,
  }) {
    final fs = compact ? 7.2 : 9.2;
    final hasPayment = d.hasPayment;
    final hasDebt = d.totalDebt >= 0.005;
    final svcs = d.services
        .where((s) => hasPayment ? s.paid >= 0.005 : s.debtEnd.abs() >= 0.005)
        .toList();
    return Container(
      key: const Key('preview_style_compact'),
      margin: const EdgeInsets.all(3),
      padding: EdgeInsets.all(compact ? 5 : 8),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade400, width: 0.7),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  d.org['name']?.isNotEmpty == true ? d.org['name']! : 'УК',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fs + 0.6,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${d.receiptNumber}${badge != null ? ' · $badge' : ''}',
                style: TextStyle(
                  fontSize: fs - 0.4,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Л/С ${d.accountNumber ?? '—'} · ${d.fio ?? '—'} (${d.periodLabel})',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fs - 0.2, fontWeight: FontWeight.w600),
          ),
          if ((d.address ?? '').isNotEmpty)
            Text(
              d.address!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: fs - 0.8, color: Colors.black54),
            ),
          const SizedBox(height: 3),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
            decoration: BoxDecoration(
              color: hasDebt && !hasPayment
                  ? const Color(0xFFFEF2F2)
                  : const Color(0xFFEDF8F3),
              borderRadius: BorderRadius.circular(3),
              border: Border.all(
                color: hasDebt && !hasPayment
                    ? Colors.red.shade700
                    : Colors.green.shade700,
                width: 0.6,
              ),
            ),
            child: Wrap(
              spacing: 4,
              runSpacing: 2,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  hasPayment
                      ? 'ОПЛАЧЕНО: ${formatRub(d.totalPaid)}'
                      : (hasDebt
                          ? 'К ОПЛАТЕ: ${formatRub(d.totalDebt)}'
                          : 'ДОЛГА НЕТ (0,00 ₽)'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fs + 0.6,
                    fontWeight: FontWeight.w900,
                    color: hasDebt && !hasPayment
                        ? Colors.red.shade800
                        : Colors.green.shade800,
                  ),
                ),
                if (!hasDebt) _miniPaidNoDebtBadge(hasPayment, fs: fs),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Долг на начало: ${formatRub(d.totalDebtStart)} · Начислено: ${formatRub(d.totalCharged)}'
            '${svcs.isNotEmpty ? ' · ${svcs.map((s) => s.label).join(', ')}' : ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fs - 0.7, color: Colors.black54),
          ),
          Expanded(
            child: ClipRect(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _miniPeriodAndDebtSection(
                            d,
                            fs: fs,
                            compact: compact,
                            showMonthRows: false,
                          ),
                        ),
                        if (_hasQrPayload(d))
                          ReceiptView.buildQrWidget(
                            d.qrBytesBase64,
                            d.qrString,
                            compact ? 38 : 56,
                            padding: 2,
                          ),
                      ],
                    ),
                    if (d.effectiveInfoQrs.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      _buildInfoQrsStrip(
                        d,
                        qrSize: compact ? 22 : 34,
                        fs: (fs - 1.4).clamp(4.6, 8.0),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniEpd43Card(
    ReceiptDataModel d, {
    required bool compact,
    String? badge,
  }) {
    final fs = compact ? 6.5 : 8.4;
    Widget secBar(String title) => Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 2, bottom: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
          decoration: BoxDecoration(
            color: const Color(0xFFEEF4FB),
            border: Border.all(color: const Color(0xFF1D4ED8), width: 0.4),
          ),
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fs - 0.7,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF1D4ED8),
            ),
          ),
        );

    return Container(
      key: const Key('preview_style_epd43'),
      margin: const EdgeInsets.all(3),
      padding: EdgeInsets.all(compact ? 4 : 7),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black87, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'ПЛАТЁЖНЫЙ ДОКУМЕНТ (№ 43/пр) · ${d.periodLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fs + 0.3,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${d.receiptNumber}${badge != null ? ' · $badge' : ''}',
                style: TextStyle(
                  fontSize: fs - 0.4,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          secBar('Раздел 1. Плательщик и исполнитель'),
          Expanded(
            child: ClipRect(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Исполнитель: ${d.org['name'] ?? 'УК'}${(d.org['inn'] ?? '').isNotEmpty ? ' (ИНН ${d.org['inn']})' : ''}',
                      style: TextStyle(fontSize: fs - 0.6),
                    ),
                    Text(
                      'Плательщик: Л/С ${d.accountNumber ?? '—'} · ${d.fio ?? '—'}',
                      style: TextStyle(
                        fontSize: fs - 0.6,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if ((d.address ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          'Адрес: ${d.address!}',
                          style: TextStyle(
                            fontSize: fs - 0.7,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                    secBar('Раздел 3. Расчёт платы по услугам'),
                    _miniServicesTable(d, compact: compact, numbered: true),
                    secBar('Раздел 4. Период оплаты и справочные сведения'),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 4,
                                runSpacing: 2,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    d.hasPayment
                                        ? 'ИТОГО ОПЛАЧЕНО: ${formatRub(d.totalPaid)}'
                                        : 'ИТОГО К ОПЛАТЕ: ${formatRub(d.totalDebt)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: fs + 0.4,
                                      fontWeight: FontWeight.w800,
                                      color: d.hasPayment
                                          ? Colors.green.shade800
                                          : Colors.red.shade800,
                                    ),
                                  ),
                                  if (d.totalDebt < 0.005)
                                    _miniPaidNoDebtBadge(d.hasPayment, fs: fs),
                                ],
                              ),
                              _miniPeriodAndDebtSection(
                                d,
                                fs: fs,
                                compact: compact,
                                showMonthRows: true,
                              ),
                            ],
                          ),
                        ),
                        if (_hasQrPayload(d))
                          ReceiptView.buildQrWidget(
                            d.qrBytesBase64,
                            d.qrString,
                            compact ? 36 : 54,
                            padding: 2,
                          ),
                      ],
                    ),
                    if (d.effectiveInfoQrs.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      _buildInfoQrsStrip(
                        d,
                        qrSize: compact ? 22 : 34,
                        fs: (fs - 1.3).clamp(4.6, 8.0),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniPd4Card(
    ReceiptDataModel d, {
    required bool compact,
    String? badge,
  }) {
    final fs = compact ? 6.5 : 8.4;
    final hasPayment = d.hasPayment;
    final hasDebt = d.totalDebt >= 0.005;
    final ppd = d.effectivePaymentPeriodDisplay;

    Widget underlineField(
      String lbl,
      String val, {
      bool bold = false,
      int? maxLines = 1,
    }) =>
        Container(
          padding: const EdgeInsets.only(bottom: 1),
          margin: const EdgeInsets.only(bottom: 1.5),
          decoration: const BoxDecoration(
            border:
                Border(bottom: BorderSide(color: Colors.black54, width: 0.4)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$lbl ',
                style: TextStyle(fontSize: fs - 0.8, color: Colors.black54),
              ),
              Expanded(
                child: Text(
                  val.isEmpty ? '—' : val,
                  maxLines: maxLines,
                  overflow: maxLines == null
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fs - 0.5,
                    fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        );

    return Container(
      key: const Key('preview_style_pd4'),
      margin: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black87, width: 0.9),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Левая колонка ПД-4 «ИЗВЕЩЕНИЕ / КВИТАНЦИЯ»
          Container(
            width: compact ? 34 : 52,
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            decoration: const BoxDecoration(
              color: Color(0xFFF5F7FA),
              border: Border(
                right: BorderSide(color: Colors.black87, width: 0.7),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  children: [
                    Text(
                      hasPayment ? 'КВИТАНЦИЯ' : 'ИЗВЕЩЕНИЕ',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: fs - 1.1,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'ПД-4',
                      style: TextStyle(
                        fontSize: fs - 1.2,
                        color: Colors.black54,
                      ),
                    ),
                    if (badge != null)
                      Text(
                        badge,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: fs - 1.5,
                          color: Colors.blue.shade800,
                        ),
                      ),
                  ],
                ),
                Column(
                  children: [
                    Text(
                      'Кассир',
                      style: TextStyle(
                        fontSize: fs - 1.0,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'М.П.',
                      style: TextStyle(
                        fontSize: fs - 1.4,
                        color: Colors.black45,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Правая банковская сетка ПД-4
          Expanded(
            child: Padding(
              padding: EdgeInsets.all(compact ? 4 : 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '№ ${d.receiptNumber}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: fs - 0.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        compact ? 'ПД-4' : 'Форма ПД-4 · ГОСТ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: fs - 1.0,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: ClipRect(
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            underlineField(
                              'Получатель:',
                              d.org['name'] ?? 'УК',
                              bold: true,
                            ),
                            underlineField(
                              'ИНН/Р/с:',
                              '${d.org['inn'] ?? '—'} · р/с ${d.org['account_number'] ?? '—'} · БИК ${d.org['bik'] ?? '—'}',
                            ),
                            underlineField(
                              'Плательщик:',
                              '${d.fio ?? '—'} · Л/С ${d.accountNumber ?? '—'}',
                              bold: true,
                            ),
                            if ((d.address ?? '').isNotEmpty)
                              underlineField(
                                'Адрес:',
                                d.address!,
                                maxLines: null,
                              ),
                            underlineField(
                              'Назначение:',
                              'ЖКУ · ${ppd != null && ppd.header.isNotEmpty ? ppd.header : d.periodLabel}',
                              bold: true,
                              maxLines: 2,
                            ),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        margin: const EdgeInsets.only(top: 1),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF5F7FA),
                                          border: Border.all(
                                            color: Colors.black54,
                                            width: 0.5,
                                          ),
                                        ),
                                        child: Wrap(
                                          spacing: 4,
                                          runSpacing: 2,
                                          alignment:
                                              WrapAlignment.spaceBetween,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              hasPayment
                                                  ? 'СУММА: ${formatRub(d.totalPaid)}'
                                                  : 'К ОПЛАТЕ: ${formatRub(d.totalDebt)}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: fs + 0.3,
                                                fontWeight: FontWeight.w800,
                                                color: hasDebt && !hasPayment
                                                    ? Colors.red.shade800
                                                    : Colors.green.shade800,
                                              ),
                                            ),
                                            if (!hasDebt)
                                              _miniPaidNoDebtBadge(
                                                hasPayment,
                                                fs: fs,
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (ppd != null && ppd.hasOverpayment)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(top: 2),
                                          child: Text(
                                            ppd.overpaymentText!,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: fs - 0.6,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.teal.shade800,
                                            ),
                                          ),
                                        ),
                                      if (hasDebt &&
                                          d.balanceAfterPayment != null)
                                        Text(
                                          d.balanceAfterPayment!.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: fs - 0.6,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.red.shade800,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (_hasQrPayload(d))
                                  ReceiptView.buildQrWidget(
                                    d.qrBytesBase64,
                                    d.qrString,
                                    compact ? 34 : 50,
                                    padding: 2,
                                  ),
                              ],
                            ),
                            if (d.effectiveInfoQrs.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              _buildInfoQrsStrip(
                                d,
                                qrSize: compact ? 20 : 30,
                                fs: (fs - 1.4).clamp(4.5, 7.6),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Подпись плательщика ____________   ${formatDateRu(d.paymentDate ?? d.periodDate)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: fs - 0.9, color: Colors.black87),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniKkt54Card(
    ReceiptDataModel d, {
    required bool compact,
    String? badge,
  }) {
    final fs = compact ? 6.7 : 8.6;
    final hasPayment = d.hasPayment;
    final hasDebt = d.totalDebt >= 0.005;
    final svcs = d.services
        .where((s) => hasPayment ? s.paid >= 0.005 : s.debtEnd.abs() >= 0.005)
        .toList();
    final mainSum = hasPayment ? d.totalPaid : (hasDebt ? d.totalDebt : 0.0);

    return Container(
      key: const Key('preview_style_kkt54'),
      margin: const EdgeInsets.all(3),
      padding: EdgeInsets.all(compact ? 5 : 8),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black87, width: 0.7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            (d.org['name']?.isNotEmpty == true ? d.org['name']! : 'УК')
                .toUpperCase(),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fs + 0.5, fontWeight: FontWeight.w800),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 2),
            child: DashedCutLine(axis: Axis.horizontal),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  hasPayment ? 'КАССОВЫЙ ЧЕК / ПРИХОД' : 'СЧЁТ-КВИТАНЦИЯ',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fs - 0.1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  '${d.receiptNumber}${badge != null ? ' · $badge' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: fs - 0.6),
                ),
              ),
            ],
          ),
          Text(
            'Л/С ${d.accountNumber ?? '—'} · ${d.fio ?? '—'}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fs - 0.4),
          ),
          if ((d.address ?? '').isNotEmpty)
            Text(
              d.address!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: fs - 0.7, color: Colors.black54),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 2),
            child: DashedCutLine(axis: Axis.horizontal),
          ),
          for (var i = 0; i < svcs.length; i++)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${i + 1}. ${svcs[i].label} (БЕЗ НДС)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: fs - 0.6),
                  ),
                ),
                const SizedBox(width: 2),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '= ${formatRub(hasPayment ? svcs[i].paid : svcs[i].debtEnd)}',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: fs - 0.6,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 2),
            child: DashedCutLine(axis: Axis.horizontal),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  hasPayment ? 'ИТОГ (ПРИХОД)' : 'ИТОГ К ОПЛАТЕ',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fs + 0.4,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    '= ${formatRub(mainSum)}',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: fs + 0.4,
                      fontWeight: FontWeight.w900,
                      color: hasDebt && !hasPayment
                          ? Colors.red.shade800
                          : Colors.green.shade800,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (!hasDebt)
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: Align(
                alignment: Alignment.centerRight,
                child: _miniPaidNoDebtBadge(hasPayment, fs: fs),
              ),
            ),
          Expanded(
            child: ClipRect(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _miniPeriodAndDebtSection(
                            d,
                            fs: fs,
                            compact: compact,
                            showMonthRows: true,
                          ),
                        ),
                        if (_hasQrPayload(d))
                          ReceiptView.buildQrWidget(
                            d.qrBytesBase64,
                            d.qrString,
                            compact ? 36 : 52,
                            padding: 2,
                          ),
                      ],
                    ),
                    if (d.effectiveInfoQrs.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      _buildInfoQrsStrip(
                        d,
                        qrSize: compact ? 20 : 32,
                        fs: (fs - 1.3).clamp(4.5, 7.8),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 1.5),
            child: DashedCutLine(axis: Axis.horizontal),
          ),
          Text(
            'СПАСИБО ЗА СВОЕВРЕМЕННУЮ ОПЛАТУ!',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: fs - 1.1,
              color: Colors.black54,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniPeriodAndDebtSection(
    ReceiptDataModel d, {
    required double fs,
    required bool compact,
    required bool showMonthRows,
  }) {
    final ppd = d.effectivePaymentPeriodDisplay;
    final items = ppd?.items ?? const <PaymentPeriodDisplayItem>[];
    final useTwoCols = items.length > (compact ? 8 : 11);
    final rowFs = useTwoCols ? (fs - 0.9) : (fs - 0.6);

    Widget buildMonthRow(PaymentPeriodDisplayItem m) => Row(
          children: [
            Expanded(
              child: Text(
                '${m.displayLabel}${_itemAnnotation(m)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: rowFs,
                  color: m.isAdvance ? Colors.teal.shade800 : Colors.black87,
                ),
              ),
            ),
            const SizedBox(width: 3),
            Flexible(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatRub(m.amount),
                  style: TextStyle(fontSize: rowFs, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (ppd != null) ...[
          if (ppd.header.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 2, bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1.5),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF4FB),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Text(
                'Период: ${ppd.header}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: fs - 0.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1D4ED8),
                ),
              ),
            ),
          if (showMonthRows && items.isNotEmpty) ...[
            if (useTwoCols)
              () {
                final half = (items.length + 1) ~/ 2;
                final left = items.sublist(0, half);
                final right = items.sublist(half);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [for (final m in left) buildMonthRow(m)],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [for (final m in right) buildMonthRow(m)],
                      ),
                    ),
                  ],
                );
              }()
            else
              for (final m in items) buildMonthRow(m),
          ] else if (items.isNotEmpty)
            Text(
              'Закрыто периодов: ${items.length} мес.',
              style: TextStyle(fontSize: fs - 0.6, color: Colors.black54),
            ),
          if (ppd.hasOverpayment)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                ppd.overpaymentText!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: fs - 0.4,
                  fontWeight: FontWeight.w700,
                  color: Colors.teal.shade800,
                ),
              ),
            ),
        ],
        if (d.totalDebt >= 0.005 && d.debtBreakdown.isNotEmpty) ...[
          for (final b in d.debtBreakdown)
            Text(
              'Долг (${b.displayLabel}): ${formatRub(b.amount)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: fs - 0.5, color: Colors.red.shade900),
            ),
        ] else if (d.totalDebt >= 0.005 && d.debtPeriodLabel.isNotEmpty)
          Text(
            'Задолженность: ${d.debtPeriodLabel}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fs - 0.5, color: Colors.red.shade900),
          ),
        if (d.balanceAfterPayment != null &&
            d.hasPayment &&
            (d.totalDebt >= 0.005 ||
                ppd == null ||
                !ppd.hasOverpayment))
          Text(
            d.totalDebt >= 0.005
                ? d.balanceAfterPayment!.label
                : (ppd?.toShort != null &&
                        ppd!.items.any((it) => it.isAdvance)
                    ? 'Задолженности нет · оплачено по ${ppd.toShort}'
                    : 'Задолженность погашена полностью'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fs - 0.4,
              fontWeight: FontWeight.w700,
              color: d.totalDebt >= 0.005
                  ? Colors.red.shade900
                  : Colors.green.shade900,
            ),
          ),
      ],
    );
  }
}
