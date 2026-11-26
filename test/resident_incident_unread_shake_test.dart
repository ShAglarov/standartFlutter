import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teploservice_flutter/models/incident_models.dart';
import 'package:teploservice_flutter/screens/resident_home_screen.dart';
import 'package:teploservice_flutter/services/resident_chat_read_service.dart';

class _FakeResidentChatReadService extends ResidentChatReadService {
  List<ResidentUnreadCountItem> nextCounts = const [];
  Completer<List<ResidentUnreadCountItem>>? pendingFetch;
  final List<int> markedReadIds = [];

  _FakeResidentChatReadService() : super(Dio());

  @override
  Future<List<ResidentUnreadCountItem>> getUnreadCounts() {
    if (pendingFetch != null) return pendingFetch!.future;
    return Future.value(nextCounts);
  }

  @override
  Future<void> markAsRead(int incidentId) async {
    markedReadIds.add(incidentId);
  }
}

IncidentResponse _sampleIncident({int id = 42}) {
  return IncidentResponse(
    id: id,
    title: 'Отключение воды',
    description: 'Плановые работы на стояке',
    status: IncidentStatus.open,
    createdAt: DateTime.now().toIso8601String(),
  );
}

void main() {
  group('ResidentUnreadCountsNotifier', () {
    test('incoming comment increments, enterIncident clears and protects against stale fetchAll', () async {
      final fakeService = _FakeResidentChatReadService();
      final container = ProviderContainer(
        overrides: [
          residentChatReadServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(residentUnreadCountsProvider.notifier);

      // 1) Пришло новое сообщение — счётчик стал 1
      notifier.handleIncomingComment(42);
      expect(container.read(residentUnreadCountsProvider)[42], 1);

      // 2) Стартует fetchAll() со старыми данными (1), но пользователь уже открыл инцидент
      final staleFetch = Completer<List<ResidentUnreadCountItem>>();
      fakeService.pendingFetch = staleFetch;
      final fetchFuture = notifier.fetchAll();

      await notifier.enterIncident(42);
      expect(container.read(residentUnreadCountsProvider)[42], isNull);
      expect(fakeService.markedReadIds, [42]);

      // Пока экран открыт, входящее сообщение сразу помечается прочитанным
      notifier.handleIncomingComment(42);
      expect(container.read(residentUnreadCountsProvider)[42], isNull);

      // Опоздавший fetchAll со старым unreadCount=1 НЕ воскрешает бейдж
      staleFetch.complete([
        const ResidentUnreadCountItem(
          incidentId: 42,
          unreadCount: 1,
          totalComments: 1,
          maxCommentId: 100,
          lastReadCommentId: 0,
        ),
      ]);
      await fetchFuture;
      expect(container.read(residentUnreadCountsProvider)[42], isNull);

      // 3) Вышли из инцидента — новое сообщение снова даёт 1
      notifier.leaveIncident(42);
      notifier.handleIncomingComment(42);
      expect(container.read(residentUnreadCountsProvider)[42], 1);

      // 4) reset очищает всё
      notifier.reset();
      expect(container.read(residentUnreadCountsProvider), isEmpty);
    });
  });

  group('ResidentIncidentCard unread shake & badge', () {
    testWidgets('shows badge 1, shakes continuously across cycles, and stops immediately when read', (tester) async {
      final inc = _sampleIncident(id: 77);
      final unreadNotifier = ValueNotifier<int>(1);
      addTearDown(unreadNotifier.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<int>(
              valueListenable: unreadNotifier,
              builder: (_, unread, _) => ResidentIncidentCard(
                incident: inc,
                unreadChatCount: unread,
                onTap: () {},
              ),
            ),
          ),
        ),
      );

      // Бейдж с цифрой 1 виден
      final badgeFinder = find.byKey(const ValueKey('resident_incident_unread_badge_77'));
      expect(badgeFinder, findsOneWidget);
      expect(find.descendant(of: badgeFinder, matching: find.text('1')), findsOneWidget);

      // На первом цикле (~70ms) карточка реально смещается по X (дергание активно)
      await tester.pump(const Duration(milliseconds: 70));
      final transformsCycle1 = tester
          .widgetList<Transform>(
            find.descendant(
              of: find.byType(ResidentIncidentCard),
              matching: find.byType(Transform),
            ),
          )
          .map((t) => t.transform.getTranslation().x)
          .toList();
      expect(transformsCycle1.any((dx) => dx.abs() > 0.5), isTrue);

      // Спустя полный цикл 1800ms + 70ms дергание НЕ прекратилось (repeat работает)
      await tester.pump(const Duration(milliseconds: 1800));
      final transformsCycle2 = tester
          .widgetList<Transform>(
            find.descendant(
              of: find.byType(ResidentIncidentCard),
              matching: find.byType(Transform),
            ),
          )
          .map((t) => t.transform.getTranslation().x)
          .toList();
      expect(transformsCycle2.any((dx) => dx.abs() > 0.5), isTrue);

      // Прочитано (unreadChatCount -> 0): бейдж исчезает, тряска останавливается мгновенно
      unreadNotifier.value = 0;
      await tester.pump();
      expect(badgeFinder, findsNothing);

      // Убеждаемся, что после прочтения анимаций Transform в карточке больше нет
      final transformsAfterRead = tester.widgetList<Transform>(
        find.descendant(
          of: find.byType(ResidentIncidentCard),
          matching: find.byType(Transform),
        ),
      );
      expect(transformsAfterRead, isEmpty);
    });
  });
}
