import 'dart:async';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:convert';
import '../utils/constants.dart';

const String _deviceIdKey = 'device_unique_id';

/// Единое хранилище приложения «Кабинет жильца».
/// На Web задаётся отдельный `dbName`/`publicKey`, чтобы полностью изолировать
/// токены и настройки жильца от панели сотрудников `/` на том же домене.
const FlutterSecureStorage appSecureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(),
  iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  mOptions: MacOsOptions(accessibility: KeychainAccessibility.first_unlock),
  webOptions: WebOptions(
    dbName: 'StandartJkhEncryptedStorage',
    publicKey: 'StandartJkhStorage',
  ),
);

final secureStorageServiceProvider = Provider<SecureStorageService>((ref) {
  return SecureStorageService();
});

class SecureStorageService {
  final FlutterSecureStorage _storage = appSecureStorage;

  /// Сквозной write-through кэш в памяти инстанса + глобальная FIFO-очередь
  /// для защиты от гонки read/write в `DpapiJsonFileMapStorage` на Windows.
  final Map<String, String?> _memCache = <String, String?>{};
  int _seenEpoch = _globalClearEpoch;

  static int _globalClearEpoch = 0;
  static Future<void> _serialTail = Future<void>.value();

  static Future<T> synchronized<T>(Future<T> Function() action) {
    final prev = _serialTail;
    final gate = Completer<void>();
    _serialTail = gate.future;
    return prev.then((_) => action()).whenComplete(() {
      if (!gate.isCompleted) gate.complete();
    });
  }

  static Future<String?> readRaw(String key) => synchronized(() async {
        try {
          return await appSecureStorage.read(key: key);
        } catch (e) {
          debugPrint('⚠️ [SecureStorageService] Raw read failed ($key): $e');
          return null;
        }
      });

  static Future<void> writeRaw(String key, String value) =>
      synchronized(() async {
        try {
          await appSecureStorage.write(key: key, value: value);
        } catch (e) {
          debugPrint('⚠️ [SecureStorageService] Raw write failed ($key): $e');
        }
      });

  static Future<void> deleteRaw(String key) => synchronized(() async {
        if (key == AppConstants.accessTokenKey ||
            key == AppConstants.refreshTokenKey) {
          _globalClearEpoch++;
        }
        try {
          await appSecureStorage.delete(key: key);
        } catch (e) {
          debugPrint('⚠️ [SecureStorageService] Raw delete failed ($key): $e');
        }
      });

  void _syncEpoch() {
    if (_seenEpoch != _globalClearEpoch) {
      _memCache.clear();
      _seenEpoch = _globalClearEpoch;
    }
  }

  Future<void> _safeWrite(String key, String value) async {
    _syncEpoch();
    _memCache[key] = value;
    await synchronized(() async {
      try {
        await _storage.write(key: key, value: value);
      } on PlatformException catch (e) {
        debugPrint('⚠️ [SecureStorageService] Write failed ($key): ${e.message}.');
      } on MissingPluginException catch (e) {
        debugPrint('⚠️ [SecureStorageService] Plugin missing on write ($key): $e');
      } catch (e) {
        debugPrint('⚠️ [SecureStorageService] Unexpected write error ($key): $e');
      }
    });
  }

  Future<String?> _safeRead(String key) async {
    _syncEpoch();
    if (_memCache.containsKey(key)) {
      return _memCache[key];
    }
    return synchronized(() async {
      _syncEpoch();
      if (_memCache.containsKey(key)) {
        return _memCache[key];
      }
      try {
        final val = await _storage.read(key: key);
        _memCache[key] = val;
        return val;
      } on PlatformException catch (e) {
        debugPrint('⚠️ [SecureStorageService] Read failed ($key): ${e.message}.');
        return _memCache[key];
      } on MissingPluginException catch (e) {
        debugPrint('⚠️ [SecureStorageService] Plugin missing on read ($key): $e');
        return _memCache[key];
      } catch (e) {
        debugPrint('⚠️ [SecureStorageService] Unexpected read error ($key): $e');
        return _memCache[key];
      }
    });
  }

  Future<void> _safeDelete(String key) async {
    _syncEpoch();
    _memCache[key] = null;
    await synchronized(() async {
      try {
        await _storage.delete(key: key);
      } on PlatformException catch (e) {
        debugPrint('⚠️ [SecureStorageService] Delete failed ($key): ${e.message}.');
      } on MissingPluginException catch (e) {
        debugPrint('⚠️ [SecureStorageService] Plugin missing on delete ($key): $e');
      } catch (e) {
        debugPrint('⚠️ [SecureStorageService] Unexpected delete error ($key): $e');
      }
    });
  }

  Future<void> saveAccessToken(String token) async {
    await _safeWrite(AppConstants.accessTokenKey, token);
  }

  Future<String?> getAccessToken() async {
    return await _safeRead(AppConstants.accessTokenKey);
  }

  Future<void> saveRefreshToken(String token) async {
    await _safeWrite(AppConstants.refreshTokenKey, token);
  }

  Future<String?> getRefreshToken() async {
    return await _safeRead(AppConstants.refreshTokenKey);
  }

  /// Очищает только аутентификационные данные (токены).
  /// КРИТИЧНО: НЕ удаляет device_unique_id — он должен переживать logout.
  /// Раньше использовался clearAll() → deleteAll(), который стирал device_id
  /// при каждом logout, генерируя новый UUID при следующем login.
  Future<void> clearAuthData() async {
    await deleteAccessToken();
    await deleteRefreshToken();
  }

  /// Полная очистка хранилища (включая device_id).
  /// Использовать ТОЛЬКО при полном сбросе данных приложения.
  Future<void> clearEverything() async {
    _globalClearEpoch++;
    _memCache.clear();
    _seenEpoch = _globalClearEpoch;
    await synchronized(() async {
      try {
        await _storage.deleteAll();
      } catch (_) {
        // Ignored
      }
    });
  }

  Future<void> deleteAccessToken() async {
    await _safeDelete(AppConstants.accessTokenKey);
  }

  Future<void> deleteRefreshToken() async {
    await _safeDelete(AppConstants.refreshTokenKey);
  }

  Future<void> saveDeviceId(String id) async {
    await _safeWrite(_deviceIdKey, id);
  }

  Future<String?> getDeviceId() async {
    return await _safeRead(_deviceIdKey);
  }

  /// Сохраняет или очищает учётные данные жильца для опции «Запомнить вход».
  Future<void> saveRememberedCredentials({
    required String username,
    required String password,
    required bool rememberMe,
  }) async {
    await _safeWrite(AppConstants.rememberMeKey, rememberMe ? '1' : '0');
    if (rememberMe) {
      await _safeWrite(AppConstants.savedUsernameKey, username.trim());
      await _safeWrite(AppConstants.savedPasswordKey, password);
    } else {
      await _safeDelete(AppConstants.savedUsernameKey);
      await _safeDelete(AppConstants.savedPasswordKey);
    }
  }

  /// По умолчанию включено (`true`), чтобы жильцу не приходилось каждый раз вводить пароль.
  Future<bool> getRememberMe() async {
    final v = await _safeRead(AppConstants.rememberMeKey);
    if (v == null || v.isEmpty) return true;
    return v == '1' || v.toLowerCase() == 'true';
  }

  Future<String?> getSavedUsername() async {
    return await _safeRead(AppConstants.savedUsernameKey);
  }

  Future<String?> getSavedPassword() async {
    return await _safeRead(AppConstants.savedPasswordKey);
  }

  Future<void> clearSavedCredentials() async {
    await _safeDelete(AppConstants.savedUsernameKey);
    await _safeDelete(AppConstants.savedPasswordKey);
  }

  /// Проверяет, является ли текущий токен резидентским (жильца).
  /// Жильцу соответствует `sub='resident:<id>'`, сотруднику — `sub=<number>`.
  Future<bool> isResidentToken() async {
    final token = await getAccessToken();
    if (token == null) {
      if (kDebugMode) debugPrint('ℹ️ [Storage] isResidentToken: no token');
      return false;
    }
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      String payload = parts[1];
      switch (payload.length % 4) {
        case 2: payload += '=='; break;
        case 3: payload += '='; break;
      }
      final decoded = utf8.decode(base64Url.decode(payload));
      final json = jsonDecode(decoded) as Map<String, dynamic>;
      final sub = json['sub'];
      final isResident = sub != null && sub.toString().startsWith('resident:');
      if (kDebugMode) debugPrint('ℹ️ [Storage] isResidentToken: sub=$sub (${sub.runtimeType}), isResident=$isResident');
      return isResident;
    } catch (e) {
      if (kDebugMode) debugPrint('⚠️ [Storage] isResidentToken error: $e');
      return false;
    }
  }
}
