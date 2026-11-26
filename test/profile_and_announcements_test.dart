import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:teploservice_flutter/models/resident_account_profile_models.dart';
import 'package:teploservice_flutter/screens/fullscreen_announcement_screen.dart';
import 'package:teploservice_flutter/utils/profile_validators.dart';

void main() {
  group('ProfileValidators (partial save)', () {
    test('empty values pass validation', () {
      expect(ProfileValidators.validateSnils(''), isNull);
      expect(ProfileValidators.validateInn(''), isNull);
      expect(ProfileValidators.validatePassportSeries(''), isNull);
      expect(ProfileValidators.validatePassportNumber(''), isNull);
      expect(ProfileValidators.validateDeptCode(''), isNull);
      expect(ProfileValidators.validateShare(''), isNull);
      expect(ProfileValidators.validateEmail(''), isNull);
    });

    test('validates SNILS & INN checksums when filled', () {
      expect(ProfileValidators.validateSnils('112-233-445 95'), isNull);
      expect(ProfileValidators.validateSnils('112-233-445 00'), isNotNull);
      expect(ProfileValidators.validateInn('500100732259'), isNull);
      expect(ProfileValidators.validateInn('500100732250'), isNotNull);
    });
  });

  group('ResidentAnnouncementsFeed one-time & fullscreen logic', () {
    test('one-time seen announcement excluded from fullscreenQueue but kept in items', () {
      final feed = ResidentAnnouncementsFeed.fromJson({
        'total_active_count': 2,
        'fullscreen_count': 1,
        'organization_name': 'ООО УК Стандарт-Сервис',
        'items': [
          {
            'id': 10,
            'title': 'Срочное отключение',
            'body': 'Вода отключена до 18:00',
            'priority': 'urgent',
            'target_type': 'location',
            'is_personal': false,
            'starts_at': '2026-11-26T08:00:00Z',
            'expires_at': '2026-11-27T08:00:00Z',
            'show_on_every_launch': true,
            'force_fullscreen': true,
            'seen': true,
            'views_count': 1,
            'should_show_fullscreen': true,
            'organization_name': 'ООО УК Стандарт-Сервис',
          },
          {
            'id': 11,
            'title': 'График работы офиса',
            'body': 'Суббота — выходной',
            'priority': 'info',
            'target_type': 'all',
            'is_personal': false,
            'starts_at': '2026-11-26T08:00:00Z',
            'expires_at': '2026-11-28T08:00:00Z',
            'show_on_every_launch': false,
            'force_fullscreen': true,
            'seen': true,
            'views_count': 1,
            'should_show_fullscreen': false,
            'organization_name': 'ООО УК Стандарт-Сервис',
          },
        ],
      });

      expect(feed.items.length, 2);
      expect(feed.fullscreenQueue.length, 1);
      expect(feed.fullscreenQueue.first.id, 10);
    });

    testWidgets('FullscreenAnnouncementScreen pages 1 of 2 and calls onAck',
        (tester) async {
      final ackedIds = <int>[];
      final now = DateTime.now();
      final items = [
        ResidentAnnouncementItem(
          id: 1,
          title: 'Личное срочное сообщение',
          body: 'Передайте показания до конца дня',
          priority: 'urgent',
          targetType: 'account',
          isPersonal: true,
          startsAt: now,
          expiresAt: now.add(const Duration(hours: 24)),
          showOnEveryLaunch: true,
          forceFullscreen: true,
          seen: false,
          viewsCount: 0,
          shouldShowFullscreen: true,
          organizationName: 'ООО УК Стандарт-Сервис',
        ),
        ResidentAnnouncementItem(
          id: 2,
          title: 'Общее объявление',
          body: 'Плановые работы в пятницу',
          priority: 'info',
          targetType: 'all',
          isPersonal: false,
          startsAt: now,
          expiresAt: now.add(const Duration(hours: 24)),
          showOnEveryLaunch: true,
          forceFullscreen: true,
          seen: false,
          viewsCount: 0,
          shouldShowFullscreen: true,
          organizationName: 'ООО УК Стандарт-Сервис',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: FullscreenAnnouncementScreen(
            items: items,
            onAck: (item) async => ackedIds.add(item.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Первый экран — 1 из 2, PopScope блокирует кнопку Назад
      expect(find.text('1 из 2'), findsOneWidget);
      expect(find.text('Личное срочное сообщение'), findsOneWidget);
      final popScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(popScope.canPop, isFalse);

      // Нажимаем «Ознакомлен · Далее (2 из 2)»
      await tester.tap(find.byKey(const Key('fullscreen_announcement_ack_btn')));
      await tester.pumpAndSettle();

      expect(ackedIds, [1]);
      expect(find.text('2 из 2'), findsOneWidget);
      expect(find.text('Общее объявление'), findsOneWidget);

      // Нажимаем «Ознакомлен / Понятно»
      await tester.tap(find.byKey(const Key('fullscreen_announcement_ack_btn')));
      await tester.pumpAndSettle();

      expect(ackedIds, [1, 2]);
    });
  });
}
