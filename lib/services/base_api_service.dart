import 'dart:async';
import 'request_trace.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'secure_storage_service.dart';
import 'event_service.dart';
import 'device_id_service.dart';
import 'server_manager.dart';
import '../utils/constants.dart';

final dioProvider = Provider<Dio>((ref) {
  // КРИТИЧНО: Наблюдаем за serverStateProvider, чтобы Dio пересоздавался при смене сервера
  final serverState = ref.watch(serverStateProvider).value ?? ref.read(serverManagerProvider).state;
  final currentBaseUrl = serverState.currentBaseUrl;
  
  final dio = Dio(
    BaseOptions(
      baseUrl: currentBaseUrl,
      connectTimeout: const Duration(seconds: 120),
      receiveTimeout: const Duration(seconds: 180),
    ),
  );

  final storageService = ref.watch(secureStorageServiceProvider);
  final eventService = ref.watch(eventServiceProvider);
  final deviceIdService = ref.watch(deviceIdServiceProvider);
  
  dio.interceptors.add(RequestTraceInterceptor());
  dio.interceptors.add(
    AuthInterceptor(storageService, eventService, deviceIdService, currentBaseUrl),
  );

  return dio;
});


class AuthInterceptor extends Interceptor {
  final SecureStorageService _storageService;
  final EventService _eventService;
  final DeviceIdService _deviceIdService;
  final String _baseUrl;

  /// Mutex: if a refresh is already in progress, other 401 handlers wait for it.
  Completer<_RefreshResult>? _refreshCompleter;
  
  /// Флаг: фоновое обновление уже запущено (чтобы не запускать параллельно из onRequest)
  bool _proactiveRefreshInProgress = false;

  AuthInterceptor(
    this._storageService,
    this._eventService,
    this._deviceIdService,
    this._baseUrl,
  );

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final skipAuth = options.extra['skipAuth'] == true;
    final token = skipAuth ? null : await _storageService.getAccessToken();
    if (token != null && token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
      
      // Проактивная проверка: если до истечения < 5 минут — запускаем фоновый refresh
      // Текущий запрос всё равно уйдёт с текущим токеном (он ещё валиден)
      _checkAndRefreshProactively(token);
    }

    final deviceId = await _deviceIdService.getDeviceId();
    options.headers['X-Device-Id'] = deviceId;
    
    // Many backend endpoints require device_id as a query parameter
    final queryParams = Map<String, dynamic>.from(options.queryParameters);
    queryParams['device_id'] = deviceId;
    options.queryParameters = queryParams;

    return handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (err.response?.statusCode == 401) {
      final path = err.requestOptions.path;
      // Don't refresh for the refresh endpoint itself (avoid infinite loop)
      if (path == AppConstants.refresh) {
        await _storageService.clearAuthData();
        _eventService.fire(AppEvent.logout);
        return handler.next(err);
      }

      final skipAuth = err.requestOptions.extra['skipAuth'] == true ||
          path == AppConstants.login ||
          path.contains('/login') ||
          path.contains('/register') ||
          path.startsWith('/public') ||
          path.startsWith('/health');
      if (skipAuth) {
        return handler.next(err);
      }

      // Если запрос ушёл без Authorization (например, потеря access_token на диске),
      // пробуем тихий refresh / silent re-login по сохранённым учётным данным.
      final sentToken = err.requestOptions.headers['Authorization'];
      if (sentToken == null) {
        final storedRefresh = await _storageService.getRefreshToken();
        final savedUser = await _storageService.getSavedUsername();
        final currentAccess = await _storageService.getAccessToken();
        if ((currentAccess == null || currentAccess.isEmpty) &&
            (storedRefresh == null || storedRefresh.isEmpty) &&
            (savedUser == null || savedUser.isEmpty)) {
          _eventService.fire(AppEvent.logout);
          return handler.next(err);
        }
      }

      // Если параллельный refresh уже сохранил более свежий токен — сразу ретраим без повторного /auth/refresh
      final currentStoredToken = await _storageService.getAccessToken();
      if (currentStoredToken != null &&
          currentStoredToken.isNotEmpty &&
          'Bearer $currentStoredToken' != sentToken) {
        try {
          final opts = err.requestOptions;
          opts.headers['Authorization'] = 'Bearer $currentStoredToken';
          final dio = Dio(BaseOptions(
            baseUrl: opts.baseUrl,
            connectTimeout: opts.connectTimeout,
            receiveTimeout: opts.receiveTimeout,
          ));
          final response = await dio.fetch(opts);
          return handler.resolve(response);
        } catch (_) {}
      }

      // Try silent refresh (и при 401/403 refresh-токена — тихий автовход, если включён «Запомнить вход»)
      final refreshRes = await _tryRefreshToken();
      if (refreshRes == _RefreshResult.refreshed) {
        // Retry the original request with the new token
        try {
          final newToken = await _storageService.getAccessToken();
          final opts = err.requestOptions;
          opts.headers['Authorization'] = 'Bearer $newToken';

          final dio = Dio(BaseOptions(
            baseUrl: opts.baseUrl,
            connectTimeout: opts.connectTimeout,
            receiveTimeout: opts.receiveTimeout,
          ));
          final response = await dio.fetch(opts);
          return handler.resolve(response);
        } catch (retryError) {
          // Retry also failed — if still 401 after fresh token, check path
          if (retryError is DioException && retryError.response?.statusCode == 401) {
            final path = err.requestOptions.path;
            // Only force logout for auth-critical endpoints (profile, auth).
            // Non-critical endpoints (sync, presence) may legitimately 401
            // for resident tokens hitting staff-only routes — just skip them.
            final isCriticalPath = path.contains('/me') ||
                path.startsWith('/auth/') ||
                path.startsWith('/residents/');
            if (isCriticalPath) {
              if (kDebugMode) debugPrint('❌ [AuthInterceptor] Retry after refresh still 401 on critical path ($path) — forcing logout');
              await _storageService.clearAuthData();
              _eventService.fire(AppEvent.logout);
              return handler.next(retryError);
            }
            if (kDebugMode) debugPrint('⚠️ [AuthInterceptor] Retry after refresh still 401 on non-critical path ($path) — skipping logout');
            return handler.next(retryError);
          }
          if (retryError is DioException) {
            return handler.next(retryError);
          }
          return handler.next(err);
        }
      } else if (refreshRes == _RefreshResult.networkError) {
        // Временная ошибка сети — НЕ стираем токены и не выбрасываем пользователя
        return handler.next(err);
      } else {
        // Refresh failed with auth error — session is truly expired, log out
        await _storageService.clearAuthData();
        _eventService.fire(AppEvent.logout);
        return handler.next(err);
      }
    }
    return handler.next(err);
  }

  /// Проактивно проверяет JWT exp и обновляет токен ДО истечения.
  /// Запускается в фоне при каждом onRequest — не блокирует текущий запрос.
  void _checkAndRefreshProactively(String token) {
    if (_proactiveRefreshInProgress) return;
    if (_refreshCompleter != null) return; // Уже идёт реактивный refresh

    final expiresAt = _getTokenExpiration(token);
    if (expiresAt == null) return;

    final now = DateTime.now().toUtc();
    final timeLeft = expiresAt.difference(now);

    // Если до истечения < 5 минут — обновляем в фоне
    if (timeLeft.inMinutes < 5) {
      _proactiveRefreshInProgress = true;
      if (kDebugMode) debugPrint('🔄 [AuthInterceptor] Token expires in ${timeLeft.inMinutes}m ${timeLeft.inSeconds % 60}s — proactive refresh');
      _tryRefreshToken().then((_) {
        _proactiveRefreshInProgress = false;
      });
    }
  }

  /// Декодирует JWT и возвращает DateTime из exp claim
  DateTime? _getTokenExpiration(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      String payload = parts[1];
      // Добавляем padding для base64
      switch (payload.length % 4) {
        case 2: payload += '=='; break;
        case 3: payload += '='; break;
      }
      final decoded = utf8.decode(base64Url.decode(payload));
      final json = jsonDecode(decoded) as Map<String, dynamic>;
      final exp = json['exp'] as int?;
      if (exp == null) return null;
      return DateTime.fromMillisecondsSinceEpoch(exp * 1000, isUtc: true);
    } catch (_) {
      return null;
    }
  }

  /// Attempts to refresh the access token using the stored refresh token,
  /// falling back to silent re-login if «Запомнить вход» is enabled.
  Future<_RefreshResult> _tryRefreshToken() async {
    // If another request is already refreshing, wait for it
    if (_refreshCompleter != null) {
      return _refreshCompleter!.future;
    }

    _refreshCompleter = Completer<_RefreshResult>();

    try {
      final dio = Dio(BaseOptions(
        baseUrl: _baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ));

      final refreshToken = await _storageService.getRefreshToken();
      if (refreshToken != null && refreshToken.isNotEmpty) {
        try {
          final response = await dio.post(
            AppConstants.refresh,
            data: {'refresh_token': refreshToken},
          );
          if (response.statusCode == 200 && response.data != null) {
            final newAccessToken = response.data['access_token'] as String?;
            final newRefreshToken = response.data['refresh_token'] as String?;
            if (newAccessToken != null) {
              await _storageService.saveAccessToken(newAccessToken);
            }
            if (newRefreshToken != null) {
              await _storageService.saveRefreshToken(newRefreshToken);
            }
            if (kDebugMode) debugPrint('🔄 [AuthInterceptor] Token refreshed successfully');
            _refreshCompleter!.complete(_RefreshResult.refreshed);
            return _RefreshResult.refreshed;
          }
        } on DioException catch (e) {
          final status = e.response?.statusCode;
          if (status == null || status >= 500) {
            if (kDebugMode) debugPrint('⚠️ [AuthInterceptor] Refresh transient error: $e');
            _refreshCompleter!.complete(_RefreshResult.networkError);
            return _RefreshResult.networkError;
          }
          // 401/403 — refresh token истёк, пробуем тихий автовход ниже
        }
      }

      // Тихий автовход по сохранённым учётным данным (если включён «Запомнить вход»)
      final remember = await _storageService.getRememberMe();
      if (remember) {
        final savedUser = await _storageService.getSavedUsername();
        final savedPass = await _storageService.getSavedPassword();
        if (savedUser != null &&
            savedUser.isNotEmpty &&
            savedPass != null &&
            savedPass.isNotEmpty) {
          try {
            final loginResp = await dio.post(
              AppConstants.residentLogin,
              data: {'username': savedUser, 'password': savedPass},
              options: Options(contentType: Headers.formUrlEncodedContentType),
            );
            if (loginResp.statusCode == 200 && loginResp.data is Map) {
              final newAccess = loginResp.data['access_token'] as String?;
              final newRefresh = loginResp.data['refresh_token'] as String?;
              if (newAccess != null) {
                await _storageService.saveAccessToken(newAccess);
              }
              if (newRefresh != null) {
                await _storageService.saveRefreshToken(newRefresh);
              }
              if (kDebugMode) debugPrint('🔄 [AuthInterceptor] Silent re-login succeeded');
              _refreshCompleter!.complete(_RefreshResult.refreshed);
              return _RefreshResult.refreshed;
            }
          } on DioException catch (e) {
            final status = e.response?.statusCode;
            if (status == null || status >= 500) {
              _refreshCompleter!.complete(_RefreshResult.networkError);
              return _RefreshResult.networkError;
            }
          }
        }
      }

      _refreshCompleter!.complete(_RefreshResult.authFailed);
      return _RefreshResult.authFailed;
    } catch (e) {
      if (kDebugMode) debugPrint('❌ [AuthInterceptor] Token refresh failed: $e');
      _refreshCompleter!.complete(_RefreshResult.networkError);
      return _RefreshResult.networkError;
    } finally {
      _refreshCompleter = null;
    }
  }
}

enum _RefreshResult { refreshed, networkError, authFailed }
