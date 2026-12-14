import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teploservice_flutter/models/resident_meter_models.dart';
import 'package:teploservice_flutter/screens/resident_meters_screen.dart';
import 'package:teploservice_flutter/services/base_api_service.dart';
import 'package:teploservice_flutter/services/resident_meter_service.dart';
import 'package:teploservice_flutter/utils/meter_number.dart';
import 'package:teploservice_flutter/widgets/resident_meter_submit_sheet.dart';

class _MockAdapter implements HttpClientAdapter {
  final Map<String, dynamic Function(RequestOptions)> handlers = {};
  final List<RequestOptions> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    final key = '${options.method} ${options.path}';
    final fn = handlers[key];
    if (fn == null) {
      return ResponseBody.fromString(
        jsonEncode({'detail': 'Not found: $key'}),
        404,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(fn(options)),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _sampleOverviewJson() => {
      'match_mode': 'exact_account',
      'exact_account_match': true,
      'resident_submission_enabled': true,
      'window_start_day': 15,
      'window_end_day': 25,
      'is_in_window': true,
      'window_message': 'Приём показаний открыт с 15 по 25 число каждого месяца',
      'block_on_expired_verification': false,
      'total': 2,
      'items': [
        {
          'id': 11,
          'serial_number': 'CW-001',
          'brand': 'Бетар',
          'model': 'СГВ-15',
          'tariff_count': 1,
          'verification_status': 'ok',
          'next_verification_date': '2029-05-10',
          'account_id': 7,
          'account_number': '0077-1',
          'can_submit': true,
          'resources': [
            {
              'id': 110,
              'resource': 'cold_water',
              'resource_label': 'Холодная вода',
              'effective_unit_label': 'Кубический метр',
              'is_primary': true,
              'latest_value': {
                'id': 1100,
                'meter_id': 11,
                'meter_resource_id': 110,
                'period': '2026-10-01',
                'reading_date': '2026-10-20',
                'value_t1': '120.5',
                'delta_t1': '8.5',
                'source': 'resident',
              },
            },
          ],
          'recent_values': [
            {
              'id': 1100,
              'meter_id': 11,
              'meter_resource_id': 110,
              'period': '2026-10-01',
              'reading_date': '2026-10-20',
              'value_t1': '120.5',
              'delta_t1': '8.5',
              'source': 'resident',
            },
          ],
        },
        {
          'id': 12,
          'serial_number': 'EE-002',
          'brand': 'Меркурий',
          'model': '200.02',
          'tariff_count': 2,
          'verification_status': 'expired',
          'next_verification_date': '2025-01-15',
          'account_id': 7,
          'account_number': '0077-1',
          'can_submit': false,
          'cannot_submit_reason': 'Срок поверки прибора учёта истёк — обратитесь в УК.',
          'resources': [
            {
              'id': 120,
              'resource': 'electricity',
              'resource_label': 'Электроэнергия',
              'effective_unit_label': 'Киловатт-час',
              'is_primary': true,
              'latest_value': {
                'id': 1200,
                'meter_id': 12,
                'meter_resource_id': 120,
                'period': '2026-10-01',
                'reading_date': '2026-10-20',
                'value_t1': '500',
                'value_t2': '200',
                'delta_t1': '40',
                'delta_t2': '15',
                'source': 'resident',
              },
            },
          ],
          'recent_values': const [],
        },
      ],
    };

void main() {
  group('Resident MeterNumber & Service', () {
    test('computes resident delta strictly without decrease and without double drift', () {
      final prev = MeterNumber.parse('120,5000001');
      final cur = MeterNumber.parse('125.7500003');
      final delta = MeterNumber.computeResidentDelta(previous: prev, current: cur);
      expect(delta?.toApiString(), '5.2500002');
      expect(delta?.toDisplayString(), '5,2500002');

      expect(
        () => MeterNumber.computeResidentDelta(
          previous: MeterNumber.parse('120.5'),
          current: MeterNumber.parse('120.49'),
        ),
        throwsA(
          isA<MeterDeltaError>().having(
            (e) => e.code,
            'code',
            MeterDeltaErrorCode.decreased,
          ),
        ),
      );

      // volumeMode=true не умножает на K_transf (как domain.py)
      final vol = MeterNumber.computeResidentDelta(
        previous: prev,
        current: MeterNumber.parse('4.25'),
        coeff: MeterNumber.parse('40'),
        volumeMode: true,
      );
      expect(vol?.toApiString(), '4.25');

      // Контракт ресурса 'heat' (P0.1)
      expect(ResidentMeterUiHelper.resourceLabel('heat'), 'Тепловая энергия');
      expect(ResidentMeterUiHelper.defaultUnit('heat'), 'Гкал');
    });

    test('ResidentMeterService calls /residents/me/meters endpoints', () async {
      final adapter = _MockAdapter();
      adapter.handlers['GET /residents/me/meters'] = (_) => _sampleOverviewJson();
      adapter.handlers['POST /residents/me/meters/11/values'] = (opts) => {
            'id': 999,
            'meter_id': 11,
            'meter_resource_id': 110,
            'period': '2026-11-01',
            'reading_date': '2026-11-20',
            'value_t1': (opts.data as Map)['value_t1'],
            'delta_t1': '10',
            'source': 'resident',
          };
      final dio = Dio(BaseOptions(baseUrl: ''))..httpClientAdapter = adapter;
      final service = ResidentMeterService(dio);

      final overview = await service.getMyMeters();
      expect(overview.total, 2);
      expect(overview.isInWindow, isTrue);
      expect(overview.items[0].canSubmit, isTrue);
      expect(overview.items[1].canSubmit, isFalse);

      final saved = await service.submitValue(11, meterResourceId: 110, valueT1: '130.5');
      expect(saved.valueT1, '130.5');
      expect(saved.deltaT1, '10');
    });
  });

  group('ResidentMetersScreen & ResidentMeterSubmitSheet widgets', () {
    testWidgets('Повторное показание использует прошлый период по всем тарифам', (tester) async {
      final item = _sampleOverviewJson()['items'][1];
      final res = item['resources'].first;
      final now = DateTime.now();
      final month = DateTime(now.year, now.month);
      final period = month.toIso8601String().substring(0, 10);
      res['latest_value']['period'] = period;
      res['previous_for_period'] = period;
      res['previous_value'] = {
        'meter_resource_id': 120,
        'reading_date': '2026-09-15',
        'value_t1': '450',
        'value_t2': '175',
      };
      final meter = ResidentMeterItem.fromJson(item);
      final next = DateTime(now.year, now.month + 1);
      expect(meter.primaryResource!.previousReading(next).t1, '500');
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ResidentMeterSubmitSheet(meter: meter, windowMessage: ''),
          ),
        ),
      ));
      await tester.enterText(find.byKey(const Key('resident_submit_t1_field')), '490');
      await tester.enterText(find.byKey(const Key('resident_submit_t2_field')), '195');
      await tester.pump();
      expect(find.textContaining('Расход за период: 60 кВт·ч'), findsOneWidget);
      expect(find.textContaining('450 · Т2 175'), findsOneWidget);
    });

    test('Старый ответ использует историю текущего ресурса, затем базу', () {
      final item = _sampleOverviewJson()['items'][0];
      final raw = item['resources'].first;
      raw['base_value_t1'] = '50';
      raw['base_reading_date'] = '2026-08-15';
      raw['unit_code'] = '112';
      raw.remove('effective_unit_label');
      final meter = ResidentMeterItem.fromJson(item);
      final resource = meter.primaryResource!;
      expect(resource.shortUnit, 'л');
      final month = DateTime(2026, 10);
      expect(resource.previousReading(month).t1, '50');
      final history = [
        ResidentMeterValue.fromJson({
          'meter_resource_id': 110,
          'period': '2026-09-01',
          'value_t1': '100',
        }),
      ];
      expect(resource.previousReading(month, history: history).t1, '100');
    });

    testWidgets('displays window banner, verification badges, history toggle and blocks disabled meter', (tester) async {
      final adapter = _MockAdapter();
      adapter.handlers['GET /residents/me/meters'] = (_) => _sampleOverviewJson();
      final dio = Dio(BaseOptions(baseUrl: ''))..httpClientAdapter = adapter;

      await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: const MaterialApp(home: ResidentMetersScreen()),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('resident_meters_window_banner')), findsOneWidget);
      expect(find.text('Приём показаний открыт'), findsOneWidget);
      expect(find.textContaining('CW-001'), findsOneWidget);
      expect(find.textContaining('Поверка до 10.05.2029'), findsOneWidget);
      expect(find.textContaining('Поверка истекла 15.01.2025'), findsOneWidget);

      // Для CW-001 кнопка «Передать показания» видна; для EE-002 — причина блокировки
      expect(find.byKey(const Key('resident_meter_submit_btn_11')), findsOneWidget);
      expect(find.byKey(const Key('resident_meter_submit_btn_12')), findsNothing);
      expect(find.byKey(const Key('resident_meter_blocked_reason_12')), findsOneWidget);

      // Раскрытие мини-истории
      await tester.tap(find.text('История показаний (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Октябрь 2026'), findsOneWidget);
      expect(find.text('+8,5'), findsOneWidget);
    });

    testWidgets('ResidentMeterSubmitSheet computes live Δ, strictly blocks decrease, supports 2-tariff and shows success view', (tester) async {
      Map<String, dynamic>? posted;
      final adapter = _MockAdapter();
      adapter.handlers['POST /residents/me/meters/12/values'] = (opts) {
        posted = Map<String, dynamic>.from(opts.data as Map);
        return {
          'id': 777,
          'meter_id': 12,
          'meter_resource_id': 120,
          'period': '2026-11-01',
          'reading_date': '2026-11-20',
          'value_t1': posted!['value_t1'],
          'value_t2': posted!['value_t2'],
          'delta_t1': '25',
          'delta_t2': '10',
          'source': 'resident',
        };
      };
      final dio = Dio(BaseOptions(baseUrl: ''))..httpClientAdapter = adapter;

      final meter = ResidentMeterItem.fromJson(
        (_sampleOverviewJson()['items'] as List)[1] as Map<String, dynamic>,
      );

      await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: MaterialApp(
          home: Scaffold(
            body: ResidentMeterSubmitSheet(
              meter: meter,
              windowMessage: 'Приём показаний открыт с 15 по 25 число месяца',
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      FilledButton sendBtn() => tester.widget<FilledButton>(
            find.byKey(const Key('resident_submit_send_btn')),
          );

      // 1) Ввод меньше предыдущего (490 < 500) → красный баннер и кнопка disabled (никакого rollover!)
      await tester.enterText(find.byKey(const Key('resident_submit_t1_field')), '490');
      await tester.enterText(find.byKey(const Key('resident_submit_t2_field')), '210');
      await tester.pump();
      expect(find.byKey(const Key('resident_submit_error_banner')), findsOneWidget);
      expect(sendBtn().onPressed, isNull);

      // 2) Корректный 2-тарифный ввод: Т1=525 (+25), Т2=210 (+10) → Δ = 35 кВт·ч
      await tester.enterText(find.byKey(const Key('resident_submit_t1_field')), '525');
      await tester.pump();
      expect(find.byKey(const Key('resident_submit_error_banner')), findsNothing);
      expect(find.text('Расход за период: 35 кВт·ч'), findsOneWidget);
      expect(sendBtn().onPressed, isNotNull);

      // 3) Отправка → success-анимация «Показания приняты!»
      await tester.ensureVisible(find.byKey(const Key('resident_submit_send_btn')));
      await tester.tap(find.byKey(const Key('resident_submit_send_btn')));
      await tester.pumpAndSettle();

      expect(posted, isNotNull);
      expect(posted!['value_t1'], '525');
      expect(posted!['value_t2'], '210');
      expect(find.byKey(const Key('resident_submit_success_view')), findsOneWidget);
      expect(find.text('Показания приняты!'), findsOneWidget);
    });
  });
}
