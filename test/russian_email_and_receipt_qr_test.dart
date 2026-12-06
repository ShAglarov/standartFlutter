import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:teploservice_flutter/models/receipt_models.dart';
import 'package:teploservice_flutter/services/print_service.dart';
import 'package:teploservice_flutter/services/receipt_pdf_generator.dart';
import 'package:teploservice_flutter/utils/russian_email_validator.dart';
import 'package:teploservice_flutter/widgets/receipt_view.dart';

const _sampleResidentInviteToken = 'k9P2mX7vQ4wL8nRt';
const _sampleResidentPersonalUrl =
    'https://standart.teploservis05.ru/jkh/?r=$_sampleResidentInviteToken';

Map<String, dynamic> _sampleResidentReceiptJson({
  required double totalDebt,
  double overpayment = 0.0,
  bool withChannel = true,
  String inviteToken = _sampleResidentInviteToken,
}) {
  final personalUrl = ReceiptDataModel.buildJkhPortalUrl(inviteToken);
  return {
    'doc_id': 202,
    'receipt_scope': 'document',
    'receipt_number': 'Ч-202',
    'payment_date': '2026-12-06',
    'account_number': '777001',
    'account_qr_invite_token': inviteToken,
    'jkh_portal_url': personalUrl,
    'fio': 'Петров Пётр Петрович',
    'address': 'г. Махачкала, ул. Гагарина, д. 12, кв. 8',
    'period_date': '2026-12-01',
    'period_label': 'Декабрь 2026',
    'services': [
      {
        'key': 'heating',
        'label': 'Отопление',
        'debt_start': 0.0,
        'charged': 1200.0,
        'recalc': 0.0,
        'paid': totalDebt > 0 ? 0.0 : 1200.0 + overpayment,
        'debt_end': overpayment > 0 ? -overpayment : totalDebt,
      },
    ],
    'total_debt_start': 0.0,
    'total_charged': 1200.0,
    'total_recalc': 0.0,
    'total_paid': totalDebt > 0 ? 0.0 : 1200.0 + overpayment,
    'total_debt': totalDebt,
    'overpayment': overpayment,
    'info_qrs': [
      {
        'key': 'jkh_portal',
        'title': 'Кабинет жильца',
        'label': 'Кабинет жильца',
        'url': personalUrl,
      },
      if (withChannel)
        {
          'key': 'org_channel',
          'title': 'Канал УК MAX',
          'label': 'Канал УК MAX',
          'url': 'https://max.ru/id500048586_biz',
        },
      {
        'key': 'org_requisites',
        'title': 'Реквизиты УК',
        'label': 'Реквизиты УК',
        'url': 'https://standart.teploservis05.ru/uk-standart',
      },
    ],
    'org': {
      'name': 'ООО «Стандарт»',
      'inn': '0572012345',
      'bik': '040702615',
      'bank_name': 'ПАО Сбербанк',
      'account_number': '40702810960320001234',
      'corr_account': '30101810907020000615',
      if (withChannel) 'channel_name': 'Канал УК MAX',
      if (withChannel) 'channel_url': 'https://max.ru/id500048586_biz',
      'public_slug': 'uk-standart',
      'public_requisites_url': 'https://standart.teploservis05.ru/uk-standart',
      'jkh_portal_url': personalUrl,
      'account_qr_invite_token': inviteToken,
    },
  };
}

ReceiptDataModel _sampleResidentReceipt({
  required double totalDebt,
  double overpayment = 0.0,
  bool withChannel = true,
  String inviteToken = _sampleResidentInviteToken,
}) {
  return ReceiptDataModel.fromJson(
    _sampleResidentReceiptJson(
      totalDebt: totalDebt,
      overpayment: overpayment,
      withChannel: withChannel,
      inviteToken: inviteToken,
    ),
  );
}

void main() {
  group('RussianEmailValidator', () {
    test('allows Russian email providers and .ru / .рф domains', () {
      for (final email in const [
        'ivan@mail.ru',
        'petr@yandex.ru',
        'olga@ya.ru',
        'test@bk.ru',
        'test@list.ru',
        'test@inbox.ru',
        'test@rambler.ru',
        'user@vk.ru',
        'user@vk.com',
        'owner@teploservis05.ru',
        'resident@дом.рф',
      ]) {
        expect(
          RussianEmailValidator.validate(email),
          isNull,
          reason: '$email must be accepted',
        );
      }
    });

    test('strictly blocks Gmail, Hotmail, Outlook, iCloud, Yahoo, Proton and other foreign domains', () {
      for (final email in const [
        'user@gmail.com',
        'USER@GMAIL.COM',
        'user@googlemail.com',
        'user@hotmail.com',
        'user@hotmail.ru',
        'user@hotmail.co.uk',
        'user@outlook.com',
        'user@outlook.ru',
        'user@icloud.com',
        'user@yahoo.com',
        'user@yahoo.ru',
        'user@proton.me',
        'user@protonmail.com',
        'user@live.com',
        'user@yandex.com',
        'user@company.de',
        'user@example.org',
        '',
        'invalid',
      ]) {
        expect(
          RussianEmailValidator.validate(email),
          isNotNull,
          reason: '$email must be blocked',
        );
      }
    });
  });

  group('Resident ReceiptPdfGenerator & ReceiptView personal QR 1 + info QRs', () {
    test('parses personal QR 1 (?r=token), upgrades generic jkh_portal via token, preserves in copyWith and filters unsafe URLs', () {
      final full = _sampleResidentReceipt(totalDebt: 0.0);
      expect(full.accountQrInviteToken, _sampleResidentInviteToken);
      expect(full.effectiveInfoQrs.length, 3);
      expect(full.effectiveInfoQrs[0].url, _sampleResidentPersonalUrl);
      expect(full.copyWithCashierName('Кассир А.А.').effectiveInfoQrs[0].url,
          _sampleResidentPersonalUrl);

      final fromAlias = ReceiptDataModel.fromJson({
        'doc_id': 203,
        'period_label': 'Декабрь 2026',
        'account_qr_invite_token': 'ResAliasTok98765',
        'services': const [],
        'total_debt': 0.0,
        'info_qr_codes': [
          {
            'key': 'jkh_portal',
            'label': 'Кабинет жильца',
            'url': 'https://standart.teploservis05.ru/jkh',
          },
          {
            'key': 'org_requisites',
            'label': 'Реквизиты УК',
            'url': 'https://standart.teploservis05.ru/uk-18',
          },
        ],
        'org': const {},
      });
      expect(fromAlias.effectiveInfoQrs.length, 2);
      expect(fromAlias.effectiveInfoQrs[0].title, 'Кабинет жильца');
      expect(
        fromAlias.effectiveInfoQrs[0].url,
        'https://standart.teploservis05.ru/jkh/?r=ResAliasTok98765',
      );

      final unsafeFallback = ReceiptDataModel.fromJson({
        'doc_id': 204,
        'period_label': 'Декабрь 2026',
        'services': const [],
        'total_debt': 0.0,
        'org': {
          'account_qr_invite_token': 'FallbackTok54321',
          'channel_name': 'Unsafe',
          'channel_url': 'javascript:alert(1)',
          'public_slug': 'uk-18',
        },
      });
      expect(
        unsafeFallback.effectiveInfoQrs.map((e) => e.key).toList(),
        ['jkh_portal', 'org_requisites'],
      );
      expect(
        unsafeFallback.effectiveInfoQrs[0].url,
        'https://standart.teploservis05.ru/jkh/?r=FallbackTok54321',
      );
    });

    test('renders all 5 styles x 7 layouts with personal QR 1, debt, zero debt, overpayment and 2/3 info QRs', () async {
      final font = pw.Font.helvetica();
      final scenarios = <(double debt, double overpayment, bool withChannel)>[
        (1200.0, 0.0, true),
        (0.0, 0.0, true),
        (0.0, 450.0, true),
        (0.0, 0.0, false),
      ];
      for (final (debt, overpayment, withChannel) in scenarios) {
        final data = _sampleResidentReceipt(
          totalDebt: debt,
          overpayment: overpayment,
          withChannel: withChannel,
        );
        expect(data.effectiveInfoQrs.length, withChannel ? 3 : 2);
        expect(data.effectiveInfoQrs[0].url, _sampleResidentPersonalUrl);
        for (final style in ReceiptDisplayStyle.values) {
          for (final layout in ReceiptPrintLayout.values) {
            final bytes = await ReceiptPdfGenerator.generate(
              data: data,
              layout: layout,
              style: style,
              overrideFont: font,
              overrideBoldFont: font,
            );
            expect(
              bytes.length,
              greaterThan(1500),
              reason: 'Resident PDF failed for debt=$debt overpayment=$overpayment channel=$withChannel style=$style layout=$layout',
            );
          }
        }
      }
    });

    testWidgets('ReceiptView renders personal QR 1 (?r=token) and all 3 info QRs strip even when totalDebt == 0', (tester) async {
      tester.view.physicalSize = const Size(1100, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final receiptJson = _sampleResidentReceiptJson(totalDebt: 0.0);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => ReceiptView.show(ctx, receiptData: receiptJson),
                  child: const Text('Открыть чек'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть чек'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Кабинет жильца'), findsWidgets);
      expect(find.text('Канал УК MAX'), findsWidgets);
      expect(find.text('Реквизиты УК'), findsWidgets);
      expect(find.byTooltip(_sampleResidentPersonalUrl), findsWidgets);
    });

    test('qrPayloadBytes respects ST00012 UTF-8 vs ST00011 CP1251 and effectiveInfoQrs filters unsafe URLs', () {
      const utf8Payload = 'ST00012|Name=ООО УК-18|Sum=150000';
      final utf8Bytes = ReceiptPdfGenerator.qrPayloadBytes(null, utf8Payload);
      expect(utf8Bytes, isNotNull);
      expect(utf8.decode(utf8Bytes!), utf8Payload);

      const cp1251Payload = 'ST00011|Name=ООО УК-18|Sum=150000';
      final cpBytes = ReceiptPdfGenerator.qrPayloadBytes(null, cp1251Payload);
      expect(cpBytes, isNotNull);
      expect(cpBytes!.length, cp1251Payload.length); // 1 byte per char in CP1251

      expect(RussianEmailValidator.validate('u@gmail.com.ru'), isNotNull);

      final unsafeJson = _sampleResidentReceiptJson(totalDebt: 0.0);
      unsafeJson['info_qrs'] = [
        {'key': 'jkh_portal', 'title': 'Кабинет', 'url': 'https://standart.teploservis05.ru/jkh'},
        {'key': 'evil', 'title': 'Evil', 'url': 'javascript:alert(1)'},
      ];
      final model = ReceiptDataModel.fromJson(unsafeJson);
      expect(model.effectiveInfoQrs.length, 1);
      expect(model.effectiveInfoQrs.single.url, _sampleResidentPersonalUrl);
    });
  });
}
