import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'qr_invite_url_cleaner_stub.dart'
    if (dart.library.js_interop) 'qr_invite_url_cleaner_web.dart';

final RegExp _validQrInviteTokenRe = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

/// Извлекает персональный крипто-токен QR-инвайта (`?r={token}`) из URL запуска.
///
/// Поддерживает как обычный query-параметр (`/jkh/?r=k9P2mX7vQ4wL8nRt`),
/// так и hash-маршрутизацию (`/jkh/#/?r=k9P2mX7vQ4wL8nRt`).
/// Возвращает `null`, если параметр отсутствует или не похож на валидный токен.
String? extractQrInviteToken(Uri uri) {
  String? raw = uri.queryParameters['r'];
  if ((raw == null || raw.trim().isEmpty) && uri.fragment.contains('?')) {
    final qIdx = uri.fragment.indexOf('?');
    final queryPart = uri.fragment.substring(qIdx + 1);
    try {
      raw = Uri.splitQueryString(queryPart)['r'];
    } catch (_) {
      raw = null;
    }
  }
  final trimmed = (raw ?? '').trim();
  if (trimmed.isEmpty || !_validQrInviteTokenRe.hasMatch(trimmed)) {
    return null;
  }
  return trimmed;
}

/// Текущий активный QR-токен приглашения (из URL `?r=...` или переданный в тестах).
/// Пока не `null` и пользователь не авторизован — открывается экран регистрации по QR.
class QrInviteTokenNotifier extends Notifier<String?> {
  bool _cleared = false;

  @override
  String? build() {
    if (_cleared) return null;
    return extractQrInviteToken(Uri.base);
  }

  void setToken(String? token) {
    final trimmed = (token ?? '').trim();
    if (trimmed.isNotEmpty && _validQrInviteTokenRe.hasMatch(trimmed)) {
      _cleared = false;
      state = trimmed;
    } else {
      state = null;
    }
  }

  void clear() {
    _cleared = true;
    state = null;
    clearQrInviteFromBrowserUrl();
  }
}

final qrInviteTokenProvider =
    NotifierProvider<QrInviteTokenNotifier, String?>(
  QrInviteTokenNotifier.new,
);

/// Одноразовое информационное сообщение на экране входа (например, при сканировании
/// QR уже зарегистрированной квартиры: «Эта квартира уже зарегистрирована...»).
class LoginNoticeNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void show(String message) {
    final trimmed = message.trim();
    state = trimmed.isEmpty ? null : trimmed;
  }

  void clear() => state = null;
}

final loginNoticeProvider = NotifierProvider<LoginNoticeNotifier, String?>(
  LoginNoticeNotifier.new,
);
