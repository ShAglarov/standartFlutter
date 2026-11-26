import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'base_api_service.dart';

/// Модель непрочитанных сообщений чата по инциденту для жильца.
class ResidentUnreadCountItem {
  final int incidentId;
  final int unreadCount;
  final int totalComments;
  final int maxCommentId;
  final int lastReadCommentId;

  const ResidentUnreadCountItem({
    required this.incidentId,
    required this.unreadCount,
    required this.totalComments,
    required this.maxCommentId,
    required this.lastReadCommentId,
  });

  factory ResidentUnreadCountItem.fromJson(Map<String, dynamic> json) {
    return ResidentUnreadCountItem(
      incidentId: (json['incident_id'] as num).toInt(),
      unreadCount: (json['unread_count'] as num).toInt(),
      totalComments: (json['total_comments'] as num?)?.toInt() ?? 0,
      maxCommentId: (json['max_comment_id'] as num?)?.toInt() ?? 0,
      lastReadCommentId: (json['last_read_comment_id'] as num?)?.toInt() ?? 0,
    );
  }
}

final residentChatReadServiceProvider = Provider<ResidentChatReadService>((ref) {
  final dio = ref.watch(dioProvider);
  return ResidentChatReadService(dio);
});

/// Состояние непрочитанных сообщений чата жильца: `Map<int, int>` (incidentId -> unreadCount).
/// Зеркалирует `unreadCountsProvider` из приложения УК с полной защитой от гонок
/// между WebSocket, `markAsRead` и `fetchAll`.
final residentUnreadCountsProvider =
    NotifierProvider<ResidentUnreadCountsNotifier, Map<int, int>>(
  ResidentUnreadCountsNotifier.new,
);

class ResidentUnreadCountsNotifier extends Notifier<Map<int, int>> {
  final Map<int, int> _openIncidentRefs = {};
  final Set<int> _pendingMarkRead = {};
  int _seq = 0;
  final Map<int, int> _lastLocalMutationSeq = {};
  final Map<int, DateTime> _recentlyReadAt = {};

  @override
  Map<int, int> build() => {};

  bool isIncidentOpen(int incidentId) => (_openIncidentRefs[incidentId] ?? 0) > 0;

  /// Жилец открыл карточку инцидента: мгновенно снимаем бейдж/дёргание и
  /// фиксируем прочтение на сервере. Пока экран открыт, новые сообщения
  /// также сразу помечаются прочитанными.
  Future<void> enterIncident(int incidentId) async {
    _openIncidentRefs[incidentId] = (_openIncidentRefs[incidentId] ?? 0) + 1;
    await markAsRead(incidentId);
  }

  /// Жилец закрыл карточку инцидента.
  void leaveIncident(int incidentId) {
    final current = _openIncidentRefs[incidentId] ?? 0;
    if (current <= 1) {
      _openIncidentRefs.remove(incidentId);
    } else {
      _openIncidentRefs[incidentId] = current - 1;
    }
  }

  /// Локально очистить счётчик по инциденту (например, если он завершился).
  void clearIncident(int incidentId) {
    _lastLocalMutationSeq[incidentId] = ++_seq;
    _recentlyReadAt[incidentId] = DateTime.now();
    if (state.containsKey(incidentId)) {
      final next = Map<int, int>.from(state);
      next.remove(incidentId);
      state = next;
    }
  }

  /// Сбросить состояние при выходе из аккаунта.
  void reset() {
    _openIncidentRefs.clear();
    _pendingMarkRead.clear();
    _lastLocalMutationSeq.clear();
    _recentlyReadAt.clear();
    _seq = 0;
    if (state.isNotEmpty) {
      state = {};
    }
  }

  /// Загрузить счётчики с сервера с защитой от гонок с WS и markAsRead.
  Future<void> fetchAll() async {
    final fetchStartSeq = _seq;
    try {
      final service = ref.read(residentChatReadServiceProvider);
      final items = await service.getUnreadCounts();

      final now = DateTime.now();
      _recentlyReadAt.removeWhere((_, ts) => now.difference(ts).inSeconds >= 5);

      final Map<int, int> serverCounts = {};
      for (final item in items) {
        if (item.unreadCount > 0) {
          serverCounts[item.incidentId] = item.unreadCount;
        }
      }

      final Map<int, int> merged = {};
      final allIds = <int>{...serverCounts.keys, ...state.keys};

      for (final id in allIds) {
        if (isIncidentOpen(id) || _pendingMarkRead.contains(id)) {
          continue;
        }
        final mutatedAfterStart =
            (_lastLocalMutationSeq[id] ?? 0) > fetchStartSeq;
        final srv = serverCounts[id] ?? 0;
        final loc = state[id] ?? 0;

        if (mutatedAfterStart) {
          if (loc > 0) {
            merged[id] = loc > srv ? loc : srv;
          }
          continue;
        }

        if (_recentlyReadAt.containsKey(id) && loc == 0) {
          continue;
        }

        if (srv > 0) {
          merged[id] = srv;
        }
      }

      state = merged;
    } catch (_) {
      // Тихий fallback при кратковременной недоступности сети.
    }
  }

  /// Пометить сообщения чата инцидента прочитанными.
  Future<void> markAsRead(int incidentId) async {
    _pendingMarkRead.add(incidentId);
    _lastLocalMutationSeq[incidentId] = ++_seq;
    _recentlyReadAt[incidentId] = DateTime.now();

    if (state.containsKey(incidentId)) {
      final next = Map<int, int>.from(state);
      next.remove(incidentId);
      state = next;
    }

    try {
      final service = ref.read(residentChatReadServiceProvider);
      await service.markAsRead(incidentId);
      _recentlyReadAt[incidentId] = DateTime.now();
    } catch (_) {
      _recentlyReadAt.remove(incidentId);
      _pendingMarkRead.remove(incidentId);
      await fetchAll();
      return;
    } finally {
      _pendingMarkRead.remove(incidentId);
    }
  }

  /// Обработка входящего чужого комментария через WebSocket.
  void handleIncomingComment(int incidentId) {
    if (isIncidentOpen(incidentId)) {
      markAsRead(incidentId);
      return;
    }
    incrementUnread(incidentId);
  }

  /// Увеличить счётчик непрочитанных по инциденту (+1).
  void incrementUnread(int incidentId) {
    _recentlyReadAt.remove(incidentId);
    _lastLocalMutationSeq[incidentId] = ++_seq;
    final next = Map<int, int>.from(state);
    next[incidentId] = (next[incidentId] ?? 0) + 1;
    state = next;
  }
}

/// API-клиент для read-cursor жильца.
class ResidentChatReadService {
  final Dio _dio;

  ResidentChatReadService(this._dio);

  Future<List<ResidentUnreadCountItem>> getUnreadCounts() async {
    final response = await _dio.get('/residents/me/chat/unread-counts');
    return (response.data as List)
        .map((e) => ResidentUnreadCountItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> markAsRead(int incidentId) async {
    await _dio.post('/residents/me/incidents/$incidentId/chat/mark-read');
  }
}
