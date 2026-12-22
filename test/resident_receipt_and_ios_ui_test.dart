import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teploservice_flutter/models/receipt_models.dart';
import 'package:teploservice_flutter/services/print_service.dart';
import 'package:teploservice_flutter/services/receipt_pdf_generator.dart';
import 'package:teploservice_flutter/utils/app_theme.dart';
import 'package:teploservice_flutter/utils/cp1251.dart';
import 'package:teploservice_flutter/utils/web_print.dart';
import 'package:teploservice_flutter/widgets/receipt_view.dart';

Map<String, dynamic> _sampleOverpaymentReceipt() => {
      'doc_id': 208748,
      'receipt_scope': 'document',
      'receipt_number': 'Ч-208748-54211',
      'payment_date': '2026-11-26',
      'period_date': '2026-10-01',
      'period_label': 'Октябрь 2026',
      'account_number': '00103500100',
      'fio': 'Зияутдинов Залимхан Гасанович',
      'address': 'ул. КРАСНОЯРСКАЯ, д. 35, кв. 10',
      'area': 88.5,
      'cashier_name': '',
      'services': [
        {
          'key': 'maintenance',
          'label': 'Техобслуживание',
          'debt_start': 1062.0,
          'charged': 1062.0,
          'recalc': 0.0,
          'paid': 4248.0,
          'debt_end': -2124.0,
        },
      ],
      'total_debt_start': 1062.0,
      'total_charged': 1062.0,
      'total_recalc': 0.0,
      'total_paid': 4248.0,
      'total_debt': 0.0,
      'overpayment': 2124.0,
      'paid_months_breakdown': [
        {
          'period_date': null,
          'period_label': 'Входящая задолженность',
          'short_label': 'Вх. долг',
          'amount': 1062.0,
          'status': 'prior',
          'remaining': 0.0,
        },
        {
          'period_date': '2026-10-01',
          'period_label': 'Октябрь 2026',
          'short_label': 'Окт 2026',
          'amount': 1062.0,
          'status': 'closed',
          'remaining': 0.0,
        },
      ],
      'advance_breakdown': {
        'amount': 2124.0,
        'monthly_charge': 1062.0,
        'full_months_count': 2,
        'remainder': 0.0,
        'months_label': 'Ноябрь, Декабрь 2026',
        'text': 'Переплата (аванс за Ноябрь, Декабрь 2026): 2 124,00 ₽',
      },
      'balance_after_payment': {
        'debt_before': 2124.0,
        'paid_amount': 4248.0,
        'balance_after': -2124.0,
        'status': 'overpaid',
        'label': 'Переплата (аванс) после оплаты: 2 124,00 ₽',
      },
      'org': {
        'name': 'ООО УК "Стандарт-Сервис"',
        'inn': '0571014230',
        'kpp': '0571014230',
        'bank_name': 'ДАГЕСТАНСКОЕ ОТДЕЛЕНИЕ №8590 ПАО СБЕРБАНК',
        'bik': '040702615',
        'account_number': '40702810500000001234',
        'corr_account': '30101810907020000615',
      },
    };

/// Реальный продакшен-кейс `Ч-391094` (доплата после аванса 578,40 ₽ + остаток 717,60 ₽ на Декабрь).
Map<String, dynamic> _sampleFifoTopUpReceipt() => {
      'doc_id': 391094,
      'receipt_scope': 'document',
      'receipt_number': 'Ч-391094',
      'payment_date': '2026-11-09',
      'period_date': '2026-11-01',
      'period_label': 'Ноябрь 2026',
      'account_number': '00103700010',
      'fio': 'Шахшабегова Зумруд Шамиловна',
      'address': 'ул. КРАСНОЯРСКАЯ, д. 37, кв. 1',
      'area': 88.4,
      'services': [
        {
          'key': 'maintenance',
          'label': 'Техобслуживание',
          'debt_start': -578.4,
          'charged': 1060.8,
          'recalc': 0.0,
          'paid': 1200.0,
          'debt_end': -717.6,
        },
      ],
      'total_debt_start': -578.4,
      'total_charged': 1060.8,
      'total_recalc': 0.0,
      'total_paid': 1200.0,
      'total_debt': 0.0,
      'overpayment': 717.6,
      'payment_period_display': {
        'header': 'Оплачено за Ноябрь 2026 (11.2026)',
        'from_short': '11.2026',
        'to_short': '11.2026',
        'all_same_year': false,
        'items': [
          {
            'period_date': '2026-11-01',
            'period_label': 'Ноябрь 2026',
            'display_label': 'Ноябрь 2026',
            'short_label': 'Ноя 2026',
            'amount': 482.4,
            'status': 'closed',
            'is_advance': false,
            'remaining': 0.0,
            'note': 'доплата, учтён аванс 578,40 ₽',
          },
        ],
        'overpayment_period_date': '2026-12-01',
        'overpayment_period_label': 'Декабрь 2026',
        'overpayment_amount': 717.6,
        'overpayment_text': 'Аванс в счёт Декабря 2026 (частично): 717,60 ₽',
      },
      'org': {
        'name': 'ООО УК "Стандарт-Сервис"',
        'inn': '0571014230',
        'kpp': '057101001',
        'bank_name': 'СТАВРОПОЛЬСКОЕ ОТДЕЛЕНИЕ №5230 ПАО СБЕРБАНК',
        'bik': '040702615',
        'account_number': '40702810760320017356',
        'corr_account': '30101810907020000615',
      },
    };

Map<String, dynamic> _sampleDebtReceipt() {
  const qrStr =
      'ST00011|Name=ООО УК Стандарт-Сервис|PersonalAcc=40702810500000001234'
      '|BankName=СБЕРБАНК|BIC=040702615|CorrespAcc=30101810907020000615'
      '|PersAcc=00103500100|Sum=212400';
  return {
    'doc_id': 208748,
    'receipt_scope': 'document',
    'receipt_number': 'Ч-208748',
    'period_date': '2026-10-01',
    'period_label': 'Октябрь 2026',
    'account_number': '00103500100',
    'fio': 'Зияутдинов Залимхан Гасанович',
    'address': 'ул. КРАСНОЯРСКАЯ, д. 35, кв. 10',
    'services': [
      {
        'key': 'maintenance',
        'label': 'Техобслуживание',
        'debt_start': 1062.0,
        'charged': 1062.0,
        'recalc': 0.0,
        'paid': 0.0,
        'debt_end': 2124.0,
      },
    ],
    'total_debt_start': 1062.0,
    'total_charged': 1062.0,
    'total_paid': 0.0,
    'total_debt': 2124.0,
    'overpayment': 0.0,
    'debt_breakdown': [
      {
        'kind': 'period',
        'period_date': '2026-09-01',
        'period_label': 'Сентябрь 2026',
        'amount': 1062.0,
        'is_full_period': true,
      },
      {
        'kind': 'period',
        'period_date': '2026-10-01',
        'period_label': 'Октябрь 2026',
        'amount': 1062.0,
        'is_full_period': true,
      },
    ],
    'debt_period_label': 'Сентябрь, Октябрь 2026',
    'qr_string': qrStr,
    'qr_bytes': base64Encode(cp1251Encode(qrStr)),
    'qr_amount': 2124.0,
    'org': {
      'name': 'ООО УК "Стандарт-Сервис"',
      'inn': '0571014230',
      'kpp': '0571014230',
      'bik': '040702615',
    },
  };
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final width in [390.0, 1200.0]) {
    testWidgets('Показания с нулевым расходом доступны при ширине $width', (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const payload = {
        'doc_id': 15,
        'period_date': '2026-07-01',
        'services': [
          {
            'key': 'hot_water',
            'label': 'ГВС',
            'charged': 0,
            'breakdown': {
              'amount': '0.00',
              'summary': 'ИПУ (2) · 0 м³ × 55 ₽',
              'reading_summary': 'ИПУ №012 · 123,0000001 → 123,0000001 м³',
              'formula': '0 × 55 = 0 ₽',
            },
          },
        ],
      };
      final model = ReceiptDataModel.fromJson(payload);
      expect(model.hasRenderableData, isTrue);
      expect(model.visibleServices.single.readings, contains('123,0000001'));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => ReceiptView.show(context, receiptData: payload),
              child: const Text('Показать'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Показать'));
      await tester.pumpAndSettle();
      final details = find.text('Как рассчитана плата');
      await tester.ensureVisible(details);
      await tester.pumpAndSettle();
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.text('0 × 55 = 0 ₽'), findsOneWidget);
      expect(find.textContaining('123,0000001'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('Unified resident receipt model & PDF (all 8 layouts × 5 styles)', () {
    test('ReceiptPdfGenerator собирает PDF для всех 8 шаблонов, секторов и 5 стандартов с Roboto-Regular/Bold', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final regBytes = File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync();
      final boldBytes = File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync();
      final regFont = pw.Font.ttf(regBytes.buffer.asByteData());
      final boldFont = pw.Font.ttf(boldBytes.buffer.asByteData());

      final fifoModel = ReceiptDataModel.fromJson(_sampleFifoTopUpReceipt());
      final ppd = fifoModel.effectivePaymentPeriodDisplay;
      expect(ppd, isNotNull);
      expect(ppd!.header, 'Оплачено за Ноябрь 2026 (11.2026)');
      expect(ppd.items.single.note, 'доплата, учтён аванс 578,40 ₽');
      expect(ppd.overpaymentText, 'Аванс в счёт Декабря 2026 (частично): 717,60 ₽');

      final sizeByStyle = <ReceiptDisplayStyle, int>{};
      for (final style in ReceiptDisplayStyle.values) {
        for (final layout in ReceiptPrintLayout.values) {
          for (var sector = 1; sector <= layout.maxSectors; sector++) {
            final bytes = await ReceiptPdfGenerator.generate(
              data: fifoModel,
              layout: layout,
              style: style,
              sector: sector,
              cutLines: true,
              overrideFont: regFont,
              overrideBoldFont: boldFont,
            );
            expect(bytes.length, greaterThan(400),
                reason: '${style.code}/${layout.code} s=$sector');
            expect(String.fromCharCodes(bytes.take(4)), '%PDF');
            if (layout == ReceiptPrintLayout.a4Half && sector == 1) {
              sizeByStyle[style] = bytes.length;
            }
          }
        }
      }
      expect(sizeByStyle.values.toSet().length, greaterThanOrEqualTo(4));

      // Квитанция с долгом и CP1251 QR
      final debtModel = ReceiptDataModel.fromJson(_sampleDebtReceipt());
      expect(debtModel.hasPayment, isFalse);
      expect(debtModel.totalDebt, 2124.0);
      expect(debtModel.debtBreakdown.length, 2);

      final debtPdf = await ReceiptPdfGenerator.generate(data: debtModel);
      expect(debtPdf.length, greaterThan(10000));
      expect(String.fromCharCodes(debtPdf.take(4)), '%PDF');
    });

    test('PrintService сохраняет настройки в изолированных jkh_print_* ключах и корректно обрабатывает Web и MissingPlugin', () async {
      final svc = PrintService(
        isWebOverride: true,
        isDesktopOverride: false,
        webPrinter: ({required bytes, required fileName}) async =>
            WebPrintOutcome.printed,
      );
      await svc.savePreferences(const PrintPreferences(
        receiptLayout: ReceiptPrintLayout.a4Half,
        receiptStyle: ReceiptDisplayStyle.epd43,
        receiptSector: 2,
        autoAdvanceSector: false,
        cutLines: false,
      ));
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString('jkh_print_receipt_layout_v1'), 'a4_half');
      expect(sp.getString('jkh_print_receipt_style_v1'), 'epd43');
      expect(sp.getString('print_receipt_layout_v1'), isNull);

      final loaded = await svc.loadPreferences();
      expect(loaded.receiptLayout, ReceiptPrintLayout.a4Half);
      expect(loaded.receiptStyle, ReceiptDisplayStyle.epd43);
      expect(loaded.receiptSector, 2);
      expect(loaded.autoAdvanceSector, isFalse);
      expect(loaded.cutLines, isFalse);

      final webRes = await svc.printPdf(
        bytes: Uint8List.fromList([1, 2, 3]),
        jobName: 'Чек_391094',
      );
      expect(webRes.isPrinted, isTrue);

      String? fallbackSaved;
      final fallbackSvc = PrintService(
        isWebOverride: false,
        isDesktopOverride: true,
        infoLoader: () async => throw MissingPluginException('no plugin'),
        fallbackExporter: ({
          required bytes,
          required fileName,
          String? mimeType,
          String? subject,
        }) async {
          fallbackSaved = fileName;
          return '/tmp/$fileName';
        },
      );
      final fbRes = await fallbackSvc.printPdf(
        bytes: Uint8List.fromList([1, 2, 3]),
        jobName: 'Чек_391094',
      );
      expect(fbRes.outcome, PrintOutcome.savedFallback);
      expect(fallbackSaved, endsWith('.pdf'));
    });
  });

  group('Unified resident receipt UI (mobile & desktop)', () {
    testWidgets('на смартфоне 390×844 чек с переплатой и доплатой FIFO без overflow, переключение вкладок и стандартов', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton(
                      onPressed: () => ReceiptView.show(
                        ctx,
                        receiptData: _sampleOverpaymentReceipt(),
                      ),
                      child: const Text('Открыть переплату'),
                    ),
                    FilledButton(
                      onPressed: () => ReceiptView.show(
                        ctx,
                        receiptData: _sampleFifoTopUpReceipt(),
                      ),
                      child: const Text('Открыть Ч-391094'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      // 1. Кейс с переплатой
      await tester.tap(find.text('Открыть переплату'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('resident_receipt_dialog')), findsOneWidget);
      expect(find.byKey(const Key('mobile_receipt_sheet')), findsOneWidget);
      expect(find.text('ЧЕК Ч-208748-54211'), findsOneWidget);
      expect(find.text('ИТОГО ОПЛАЧЕНО:'), findsOneWidget);
      expect(find.text('4 248,00 ₽'), findsWidgets);
      expect(find.byKey(const Key('receipt_advance_box')), findsOneWidget);
      expect(
        find.text('Переплата (аванс за Ноябрь, Декабрь 2026): 2 124,00 ₽'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('receipt_balance_after_text')), findsNothing);
      expect(find.textContaining('Кассир:'), findsNothing);

      // Переключение стандарта на 54-ФЗ на смартфоне (скроллим горизонтальную полосу чипов)
      await tester.ensureVisible(find.byKey(const Key('mobile_receipt_style_kkt54')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mobile_receipt_style_kkt54')));
      await tester.pumpAndSettle();
      expect(find.textContaining('КАССОВЫЙ ЧЕК / ПРИХОД'), findsOneWidget);

      // Переключение на вкладку «Настройки печати»
      await tester.tap(find.text('Настройки печати'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('receipt_layout_a4_quarter')), findsOneWidget);
      expect(find.byKey(const Key('receipt_sector_tile_1')), findsOneWidget);
      expect(find.byKey(const Key('print_preview_pane')), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // 2. Реальный кейс Ч-391094 с заметкой «доплата, учтён аванс 578,40 ₽»
      await tester.tap(find.text('Открыть Ч-391094'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ч-391094'), findsWidgets);
      expect(find.textContaining('доплата, учтён аванс 578,40 ₽', findRichText: true), findsOneWidget);
      expect(
        find.text('Аванс в счёт Декабря 2026 (частично): 717,60 ₽'),
        findsOneWidget,
      );
    });

    testWidgets('на десктопе 1280×800 квитанция с долгом показывает таблицу услуг, QR, 5 стандартов, 7 форматов, секторы и автосдвиг', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var printedCount = 0;
      final mockPrintSvc = PrintService(
        isWebOverride: false,
        isDesktopOverride: true,
        infoLoader: () async => const PrintingInfo(
          canPrint: true,
          canListPrinters: false,
          directPrint: false,
        ),
        layoutPrinter: ({required onLayout, required name, required format}) async {
          final bytes = await onLayout(format);
          expect(bytes.length, greaterThan(400));
          printedCount++;
          return true;
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            printServiceProvider.overrideWithValue(mockPrintSvc),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => ReceiptView.show(
                      ctx,
                      receiptData: _sampleDebtReceipt(),
                    ),
                    child: const Text('Открыть квитанцию'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Открыть квитанцию'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('resident_receipt_dialog')), findsOneWidget);
      expect(find.byKey(const Key('receipt_breakdown_card')), findsOneWidget);
      expect(find.byKey(const Key('print_preview_pane')), findsOneWidget);
      expect(find.byKey(const Key('preview_services_table')), findsOneWidget);
      expect(find.text('Квитанция Ч-208748'), findsOneWidget);
      expect(find.text('Долг на начало'), findsOneWidget);
      expect(find.text('Начислено'), findsOneWidget);
      expect(find.textContaining('ИТОГО К ОПЛАТЕ:'), findsOneWidget);
      expect(find.text('Задолженность за периоды:'), findsOneWidget);
      expect(find.textContaining('Сентябрь 2026'), findsWidgets);

      // Переключение стандартов в WYSIWYG-превью
      for (final (code, previewKey) in const [
        ('compact', 'preview_style_compact'),
        ('epd43', 'preview_style_epd43'),
        ('pd4', 'preview_style_pd4'),
        ('kkt54', 'preview_style_kkt54'),
        ('detailed', 'preview_style_detailed'),
      ]) {
        await tester.ensureVisible(find.byKey(Key('receipt_style_$code')));
        await tester.tap(find.byKey(Key('receipt_style_$code')));
        await tester.pumpAndSettle();
        expect(find.byKey(Key(previewKey)), findsOneWidget);
      }

      // Выбор сектора 2 + печать → автосдвиг на сектор 3
      await tester.ensureVisible(find.byKey(const Key('receipt_sector_tile_2')));
      await tester.tap(find.byKey(const Key('receipt_sector_tile_2')));
      await tester.pumpAndSettle();
      expect(find.text('Сектор 2 из 4'), findsOneWidget);

      await tester.tap(find.byKey(const Key('receipt_print_btn')));
      await tester.pumpAndSettle();
      expect(printedCount, 1);
      expect(find.text('Сектор 3 из 4'), findsOneWidget);
    });

    testWidgets(
      'мультиуслуговый чек Ч-423087 показывает все оплаченные услуги, генерирует PDF 58 мм и А4, а в режиме 1 операции выводит баннер-подсказку',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fullMonthJson = <String, dynamic>{
          'doc_id': 423087,
          'receipt_scope': 'document',
          'receipt_number': 'Ч-423087',
          'payment_date': '2026-12-07',
          'period_date': '2026-12-01',
          'period_label': 'Декабрь 2026',
          'account_number': '236128B1300',
          'fio': 'Раджабова Э.М.',
          'address': 'ул. Ирчи Казака, д. 128В, кв. 130',
          'services': [
            {
              'key': 'maintenance',
              'label': 'Техобслуживание',
              'debt_start': 4188.42,
              'charged': 4188.49,
              'recalc': 0.0,
              'paid': 8376.91,
              'debt_end': 0.0,
            },
            {
              'key': 'odn_electricity',
              'label': 'ОДН Электричество',
              'debt_start': 230.2,
              'charged': 230.2,
              'recalc': 0.0,
              'paid': 460.4,
              'debt_end': 0.0,
            },
          ],
          'total_debt_start': 4418.62,
          'total_charged': 4418.69,
          'total_paid': 8837.31,
          'document_total_paid': 8837.31,
          'total_debt': 0.0,
          'overpayment': 0.0,
          'org': {'name': 'ТСН Звезда Востока'},
        };

        final fullModel = ReceiptDataModel.fromJson(fullMonthJson);
        expect(fullModel.documentTotalPaid, 8837.31);
        expect(fullModel.visibleServices.map((s) => s.label).toList(), [
          'Техобслуживание',
          'ОДН Электричество',
        ]);

        // Проверяем генерацию PDF для Термо 58 мм и Полный A4
        final thermal58Pdf = await ReceiptPdfGenerator.generate(
          data: fullModel,
          layout: ReceiptPrintLayout.thermal58,
          style: ReceiptDisplayStyle.detailed,
        );
        expect(thermal58Pdf.length, greaterThan(500));
        expect(ascii.decode(thermal58Pdf.take(5).toList()), '%PDF-');

        final a4Pdf = await ReceiptPdfGenerator.generate(
          data: fullModel,
          layout: ReceiptPrintLayout.a4Full,
          style: ReceiptDisplayStyle.detailed,
        );
        expect(a4Pdf.length, greaterThan(500));
        expect(ascii.decode(a4Pdf.take(5).toList()), '%PDF-');

        // Проверяем рендер полного чека в диалоге жильца
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () => ReceiptView.show(
                        ctx,
                        receiptData: fullMonthJson,
                      ),
                      child: const Text('Открыть полный чек'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Открыть полный чек'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Техобслуживание'), findsWidgets);
        expect(find.textContaining('ОДН Электричество'), findsWidgets);
        expect(find.textContaining('8 837,31 ₽'), findsWidgets);
        expect(find.byKey(const Key('receipt_partial_operation_banner')), findsNothing);

        Navigator.of(
          tester.element(find.byKey(const Key('resident_receipt_dialog'))),
        ).pop();
        await tester.pumpAndSettle();

        // Проверяем баннер-подсказку при receipt_scope == 'operation' с document_total_paid > total_paid
        final singleOpJson = <String, dynamic>{
          ...fullMonthJson,
          'receipt_scope': 'operation',
          'receipt_number': 'Ч-423087-600009',
          'services': [
            {
              'key': 'odn_electricity',
              'label': 'ОДН Электричество',
              'debt_start': 230.2,
              'charged': 230.2,
              'recalc': 0.0,
              'paid': 460.4,
              'debt_end': 0.0,
            },
          ],
          'total_debt_start': 230.2,
          'total_charged': 230.2,
          'total_paid': 460.4,
          'document_total_paid': 8837.31,
        };
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () => ReceiptView.show(
                        ctx,
                        receiptData: singleOpJson,
                      ),
                      child: const Text('Открыть чек 1 операции'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Открыть чек 1 операции'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('receipt_partial_operation_banner')), findsOneWidget);
        expect(find.textContaining('460,40 ₽'), findsWidgets);
        expect(find.textContaining('8 837,31 ₽'), findsWidgets);
      },
    );
  });
}
