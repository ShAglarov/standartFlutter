// Запуск после test_house_lifecycle.py, см. TEPLO_HOUSE_E2E.
// flutter test --dart-define=TEPLO_HOUSE_E2E=/tmp/teplo-house-e2e.json tool/house_e2e_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:teploservice_flutter/models/receipt_models.dart';
import 'package:teploservice_flutter/screens/resident_debt_screen.dart';
import 'package:teploservice_flutter/screens/resident_meters_screen.dart';
import 'package:teploservice_flutter/services/base_api_service.dart';
import 'package:teploservice_flutter/services/print_service.dart';
import 'package:teploservice_flutter/services/receipt_pdf_generator.dart';
import 'package:teploservice_flutter/services/resident_auth_service.dart';
import 'package:teploservice_flutter/services/secure_storage_service.dart';
import 'package:teploservice_flutter/utils/cp1251.dart';
import 'package:teploservice_flutter/utils/meter_number.dart';
import 'package:teploservice_flutter/widgets/receipt_view.dart';

typedef _Json = Map<String, dynamic>;
const _input = String.fromEnvironment('TEPLO_HOUSE_E2E');
const _output = String.fromEnvironment('TEPLO_HOUSE_OUT');

/// Проигрывает ответы настоящих маршрутов из изолированной тестовой БД.
class _Api implements HttpClientAdapter {
  final _Json account;
  _Api(this.account);
  final calls = <RequestOptions>[];
  _Json? posted;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? stream,
    Future<void>? cancelFuture,
  ) async {
    final path = '${options.method} ${options.path}';
    calls.add(options);
    final Object data;
    if (path == 'GET /residents/me/debt') {
      data = account['debt'];
    } else if (path == 'GET /residents/me/receipt/${account["document_id"]}') {
      data = account['resident'];
    } else if (path == 'GET /residents/me/meters') {
      data = account[posted == null ? 'meter_before' : 'meter_after'];
    } else if (path ==
        'POST /residents/me/meters/${account["submitted"]["meter_id"]}/values') {
      posted = Map<String, dynamic>.from(options.data as Map);
      data = account['submitted'];
    } else {
      throw StateError('Неожиданный запрос в кабинете жильца $path');
    }
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
  Dio dio() => Dio()..httpClientAdapter = this;
}

MeterNumber _number(Object value) => MeterNumber.parse(value.toString());

void _verifyReceipt(
  _Json account,
  String period,
  ResidentDebt debt,
  ReceiptDataModel receipt,
) {
  final expected = account['expected'] as _Json;
  final due = _number(expected['due']);
  final closing = _number(expected['closing']);
  final overpayment = due - closing;
  final latest = debt.history.first;
  expect(debt.accountNumber, account['account_number']);
  expect(debt.lastDocId, account['document_id']);
  expect(latest.docId, debt.lastDocId);
  expect(_number(latest.balance), closing);
  expect(_number(debt.debt), due);
  expect(_number(debt.overpayment), overpayment);
  expect(debt.hasDebt, due.isPositive);
  expect(latest.isOverpayment, overpayment.isPositive);
  expect(receipt.docId, latest.docId);
  expect(receipt.accountNumber, debt.accountNumber);
  expect(receipt.periodDate, period);
  expect(_number(receipt.totalDebt), due);
  expect(_number(receipt.overpayment), overpayment);
  expect(_number(receipt.qrAmount), due);
  expect(_number(receipt.totalDebtStart), _number(expected['opening']));
  for (final entry in {
    'charged': [receipt.totalCharged, latest.charged],
    'recalc': [receipt.totalRecalc, latest.recalc],
    'paid': [receipt.totalPaid, latest.paid],
  }.entries) {
    for (final value in entry.value) {
      expect(_number(value), _number(expected[entry.key]), reason: entry.key);
    }
  }
  final services = expected['services'] as _Json;
  expect(
    receipt.visibleServices.map((s) => s.key),
    unorderedEquals(services.keys),
  );
  for (final row in receipt.visibleServices) {
    final ref = services[row.key] as _Json;
    for (final entry in {
      'opening': row.debtStart,
      'charged': row.charged,
      'paid': row.paid,
      'recalc': row.recalc,
      'closing': row.debtEnd,
    }.entries) {
      expect(
        _number(entry.value),
        _number(ref[entry.key]),
        reason: '${row.key} ${entry.key}',
      );
    }
    final detail = row.breakdown!;
    expect(row.formula, ref['formula']);
    expect(row.summary, isNotEmpty);
    for (final key in ['unit', 'mode']) {
      expect(detail[key], ref[key]);
    }
    for (final key in ['volume', 'rate', 'auto_recalc']) {
      expect(_number(detail[key]), _number(ref[key]));
    }
    expect(_number(detail['amount']), _number(row.charged));
    for (final meter in (detail['meters'] as List? ?? const [])) {
      expect(
        (meter as Map).keys,
        isNot(
          anyElement(
            isIn([
              'meter_id',
              'value_id',
              'previous_value_id',
              'reason',
              'account_id',
              'organization_id',
            ]),
          ),
        ),
      );
      if ((meter['curr'] as List? ?? const []).isNotEmpty) {
        expect(row.readings, contains(meter['serial']));
      }
    }
  }
  final bytes = ReceiptPdfGenerator.qrPayloadBytes(
    receipt.qrBytesBase64,
    receipt.qrString,
  );
  if (!due.isPositive) {
    expect(bytes, isNull);
    expect(receipt.qrString, isNull);
    expect(receipt.qrBytesBase64, isNull);
    return;
  }
  final qr = receipt.qrString!;
  expect(qr, startsWith('ST00011|'));
  expect(bytes, orderedEquals(cp1251Encode(qr)));
  expect(bytes, orderedEquals(base64Decode(account['receipt']['qr_bytes'])));
  final fields = qr.split('|');
  expect(fields, contains('PersAcc=${debt.accountNumber}'));
  expect(
    fields,
    contains('PaymPeriod=${period.substring(5, 7)}.${period.substring(0, 4)}'),
  );
  expect(fields.where((s) => s.startsWith('Sum=')), [
    'Sum=${due.scaled ~/ BigInt.from(100000)}',
  ]);
}

void _size(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (_input.isEmpty) {
    throw StateError(
      'Укажите --dart-define=TEPLO_HOUSE_E2E с данными пяти месяцев',
    );
  }
  final fixture = jsonDecode(File(_input).readAsStringSync()) as _Json;
  final months = (fixture['months'] as List).cast<_Json>();
  pw.Font font(String kind) => pw.Font.ttf(
    File('assets/fonts/Roboto-$kind.ttf').readAsBytesSync().buffer.asByteData(),
  );
  final normal = font('Regular');
  final bold = font('Bold');
  if (_output.isNotEmpty) {
    Directory(_output).createSync(recursive: true);
  }
  test('Полная история дома с семью ЛС за пять последовательных месяцев', () {
    expect(months.map((m) => m['period']), [
      for (var i = 1; i <= 5; i++) '2026-0$i-01',
    ]);
    for (final month in months) {
      final accounts = (month['accounts'] as List).cast<_Json>();
      expect(
        accounts.map((a) => a['role']),
        unorderedEquals([
          'regular',
          'late',
          'expired',
          'owners',
          'split1',
          'split2',
          'shop',
        ]),
      );
      expect(
        accounts.where((a) => a['submitted'] != null).map((a) => a['role']),
        unorderedEquals([
          'regular',
          if (month['period'] == '2026-03-01') 'late',
        ]),
      );
    }
  });

  for (final month in months) {
    final period = month['period'] as String;
    final accounts = (month['accounts'] as List).cast<_Json>();
    for (final (index, account) in accounts.indexed) {
      final role = account['role'] as String;
      final label = '${period.substring(0, 7)}-$role';
      test(
        '$label — история, расшифровка /jkh, QR и три размера ЕПД',
        () async {
          final api = _Api(account);
          final client = ResidentAuthService(api.dio(), SecureStorageService());
          final debt = (await client.getMyDebt())!;
          final raw = await client.getMyReceipt(debt.lastDocId!);
          final receipt = ReceiptDataModel.fromJson(raw);
          _verifyReceipt(account, period, debt, receipt);
          for (final layout in [
            ReceiptPrintLayout.a4Full,
            ReceiptPrintLayout.a4Quarter,
            ReceiptPrintLayout.a4Eighth,
          ]) {
            final bytes = await ReceiptPdfGenerator.generate(
              data: receipt,
              layout: layout,
              // За пять месяцев проверяем каждую позицию на А4.
              sector: 1 + (index + DateTime.parse(period).month - 1) % layout.maxSectors,
              style: ReceiptDisplayStyle.epd43,
              overrideFont: normal,
              overrideBoldFont: bold,
            );
            expect(bytes.take(5), orderedEquals(ascii.encode('%PDF-')));
            if (_output.isNotEmpty) {
              File(
                '$_output/resident-$label-${layout.maxSectors}.pdf',
              ).writeAsBytesSync(bytes);
            }
          }
        },
      );
      if (account['submitted'] != null) {
        testWidgets('$label — передача показания через мобильный кабинет', (
          tester,
        ) async {
          _size(tester, 390);
          final api = _Api(account);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [dioProvider.overrideWithValue(api.dio())],
              child: const MaterialApp(home: ResidentMetersScreen()),
            ),
          );
          await tester.pumpAndSettle();
          final saved = account['submitted'];
          expect(saved['period'], period);
          expect(saved['source'], 'resident');
          await _tap(
            tester,
            find.byKey(Key('resident_meter_submit_btn_${saved['meter_id']}')),
          );
          await tester.enterText(
            find.byKey(const Key('resident_submit_t1_field')),
            _number(saved['value_t1']).toDisplayString(),
          );
          await tester.pump();
          expect(
            find.textContaining(
              'Расход за период: ${_number(saved['delta_t1']).toDisplayString()} ',
            ),
            findsOneWidget,
          );
          await _tap(tester, find.byKey(const Key('resident_submit_send_btn')));
          expect(api.posted, {
            'resource': saved['resource'],
            'meter_resource_id': saved['meter_resource_id'],
            'value_t1': saved['value_t1'],
          });
          expect(
            find.byKey(const Key('resident_submit_success_view')),
            findsOneWidget,
          );
          await _tap(tester, find.byKey(const Key('resident_submit_done_btn')));
          expect(api.calls.map((c) => c.method), ['GET', 'POST', 'GET']);
        });
      }
      if (period == '2026-03-01' && (role == 'late' || role == 'regular')) {
        for (final width in [390.0, 1280.0]) {
          testWidgets(
            '$label — квитанция, формулы и восьмой сектор на ширине $width',
            (tester) async {
              _size(tester, width);
              final api = _Api(account);
              final debt = ResidentDebt.fromJson(account['debt']);
              final home = debt.hasDebt
                  ? ResidentDebtScreen(debt: debt, onContinue: () {})
                  : Builder(
                      builder: (ctx) => Scaffold(
                        body: TextButton(
                          onPressed: () => ReceiptView.show(
                            ctx,
                            receiptData: account['resident'],
                          ),
                          child: const Text('Чек'),
                        ),
                      ),
                    );
              await tester.pumpWidget(
                ProviderScope(
                  overrides: [dioProvider.overrideWithValue(api.dio())],
                  child: MaterialApp(home: home),
                ),
              );
              await tester.pumpAndSettle();
              await _tap(
                tester,
                find.text(debt.hasDebt ? 'Получить чек и QR' : 'Чек'),
              );
              await _tap(tester, find.text('Как рассчитана плата'));
              for (final item
                  in (account['expected']['services'] as _Json).values) {
                expect(find.text(item['formula']), findsWidgets);
              }
              if (width < 800) {
                await _tap(tester, find.text('Настройки печати'));
              }
              await _tap(
                tester,
                find.byKey(const Key('receipt_layout_a4_eighth')),
              );
              await _tap(
                tester,
                find.byKey(const Key('receipt_sector_tile_8')),
              );
              expect(find.text('Сектор 8 из 8'), findsOneWidget);
            },
          );
        }
      }
    }
  }
}
