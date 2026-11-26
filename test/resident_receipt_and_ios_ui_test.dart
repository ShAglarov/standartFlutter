import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teploservice_flutter/models/receipt_models.dart';
import 'package:teploservice_flutter/services/receipt_pdf_generator.dart';
import 'package:teploservice_flutter/utils/app_theme.dart';
import 'package:teploservice_flutter/utils/cp1251.dart';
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
  group('Unified resident receipt model & PDF', () {
    test('ReceiptPdfGenerator собирает A4 PDF для переплаты и для долга с CP1251 QR (Roboto)', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final overModel = ReceiptDataModel.fromJson(_sampleOverpaymentReceipt());
      expect(overModel.receiptNumber, 'Ч-208748-54211');
      expect(overModel.paidMonthsBreakdown.length, 2);
      expect(overModel.advanceBreakdown?.text, contains('Ноябрь, Декабрь 2026'));

      final overPdf = await ReceiptPdfGenerator.generate(data: overModel);
      expect(overPdf.length, greaterThan(10000));

      final debtModel = ReceiptDataModel.fromJson(_sampleDebtReceipt());
      expect(debtModel.hasPayment, isFalse);
      expect(debtModel.totalDebt, 2124.0);
      expect(debtModel.debtBreakdown.length, 2);

      final debtPdf = await ReceiptPdfGenerator.generate(data: debtModel);
      expect(debtPdf.length, greaterThan(10000));
    });
  });

  group('Unified resident receipt UI (mobile & desktop)', () {
    testWidgets('на смартфоне 390×844 чек с переплатой без overflow и без дублей «переплата»', (tester) async {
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
                child: FilledButton(
                  onPressed: () => ReceiptView.show(
                    ctx,
                    receiptData: _sampleOverpaymentReceipt(),
                  ),
                  child: const Text('Открыть чек'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Открыть чек'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('resident_receipt_dialog')), findsOneWidget);
      expect(find.byKey(const Key('unified_receipt_sheet')), findsOneWidget);
      expect(find.text('ЧЕК Ч-208748-54211'), findsOneWidget);
      expect(find.text('ИТОГО ОПЛАЧЕНО:'), findsOneWidget);
      expect(find.text('4 248,00 ₽'), findsWidgets);
      expect(find.byKey(const Key('receipt_advance_box')), findsOneWidget);
      expect(
        find.text('Переплата (аванс за Ноябрь, Декабрь 2026): 2 124,00 ₽'),
        findsOneWidget,
      );
      // Дублирующая строка «Переплата (аванс) после оплаты» скрыта
      expect(find.byKey(const Key('receipt_balance_after_text')), findsNothing);
      // ФИО кассира пустое → строка не рисуется
      expect(find.textContaining('Кассир:'), findsNothing);
    });

    testWidgets('на десктопе 1280×800 квитанция с долгом показывает таблицу услуг и QR', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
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
      );

      await tester.tap(find.text('Открыть квитанцию'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('unified_receipt_sheet')), findsOneWidget);
      expect(find.text('КВИТАНЦИЯ Ч-208748'), findsOneWidget);
      expect(find.text('Долг нач.'), findsOneWidget);
      expect(find.text('Начисл.'), findsOneWidget);
      expect(find.text('ИТОГО К ОПЛАТЕ:'), findsOneWidget);
      expect(find.text('Задолженность за периоды:'), findsOneWidget);
      expect(find.textContaining('Сентябрь 2026'), findsOneWidget);
      expect(find.text('Отсканируйте в приложении банка для оплаты'), findsOneWidget);
    });
  });
}
