import 'dart:async';
import 'dart:convert';
import '../services/request_trace.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../services/realtime_service.dart';
import '../services/resident_auth_service.dart';
import '../services/secure_storage_service.dart';
import '../services/server_manager.dart';
import '../services/event_service.dart';
import '../utils/constants.dart';
import '../utils/qr_invite_link.dart';

part 'auth_providers.g.dart';

enum AuthStatus {
  initial,
  authenticated,
  unauthenticated,
}

class AuthState {
  final AuthStatus status;
  final String? errorMessage;
  final bool isLoading;

  AuthState({
    required this.status,
    this.errorMessage,
    this.isLoading = false,
  });

  AuthState copyWith({
    AuthStatus? status,
    String? errorMessage,
    bool clearError = false,
    bool? isLoading,
  }) {
    return AuthState(
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

@Riverpod(keepAlive: true)
class Auth extends _$Auth {
  StreamSubscription? _eventSubscription;

  @override
  AuthState build() {
    final eventService = ref.watch(eventServiceProvider);
    _eventSubscription?.cancel();
    _eventSubscription = eventService.events.listen((event) {
      if (event == AppEvent.logout) {
        ref.read(realtimeServiceProvider).disconnect();
        state = AuthState(status: AuthStatus.unauthenticated);
      }
    });
    ref.onDispose(() => _eventSubscription?.cancel());
    
    _checkAuth();
    return AuthState(status: AuthStatus.initial, isLoading: true);
  }

  Future<void> _checkAuth() async {
    final storage = ref.read(secureStorageServiceProvider);
    final token = await storage.getAccessToken();
    final refreshToken = await storage.getRefreshToken();
    if (token == null && (refreshToken == null || refreshToken.isEmpty)) {
      state = state.copyWith(status: AuthStatus.unauthenticated, isLoading: false);
      return;
    }

    // Проверяем, отсутствует ли access token или он уже истёк
    bool tokenExpired = token == null;
    if (token != null) {
      try {
        final parts = token.split('.');
        if (parts.length == 3) {
          String payload = parts[1];
          switch (payload.length % 4) {
            case 2: payload += '=='; break;
            case 3: payload += '='; break;
          }
          final decoded = utf8.decode(base64Url.decode(payload));
          final json = jsonDecode(decoded) as Map<String, dynamic>;
          final exp = json['exp'] as int?;
          if (exp != null) {
            final expiresAt = DateTime.fromMillisecondsSinceEpoch(exp * 1000, isUtc: true);
            tokenExpired = DateTime.now().toUtc().isAfter(expiresAt);
          }
        }
      } catch (_) {}
    }

    if (tokenExpired) {
      if (kDebugMode) debugPrint('⚠️ [Auth] Access token missing/expired — trying refresh...');
      final serverState =
          ref.read(serverStateProvider).value ?? ref.read(serverManagerProvider).state;
      final activeBaseUrl = serverState.currentBaseUrl;
      if (refreshToken != null && refreshToken.isNotEmpty) {
        try {
          final dio = Dio(BaseOptions(
            baseUrl: activeBaseUrl,
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 15),
          ));
          final response = await dio.post(
            AppConstants.refresh,
            data: {'refresh_token': refreshToken},
          );
          if (response.statusCode == 200 && response.data is Map) {
            final dataMap = response.data as Map;
            final newAccess = dataMap['access_token']?.toString();
            final newRefresh = dataMap['refresh_token']?.toString();
            if (newAccess != null && newAccess.isNotEmpty) {
              await storage.saveAccessToken(newAccess);
              if (newRefresh != null && newRefresh.isNotEmpty) {
                await storage.saveRefreshToken(newRefresh);
              }
              state = state.copyWith(status: AuthStatus.authenticated, isLoading: false);
              return;
            }
          }
        } on DioException catch (e) {
          final code = e.response?.statusCode;
          // Временная ошибка сети / 5xx — сохраняем сессию только если есть сохранённый токен
          if ((code == null || code >= 500) &&
              ((token != null && token.isNotEmpty) || refreshToken.isNotEmpty)) {
            state = state.copyWith(status: AuthStatus.authenticated, isLoading: false);
            return;
          }
        } catch (_) {
          if ((token != null && token.isNotEmpty) || refreshToken.isNotEmpty) {
            state = state.copyWith(status: AuthStatus.authenticated, isLoading: false);
            return;
          }
        }
      }

      // Refresh-токен истёк — если включён «Запомнить вход», пробуем тихий автовход!
      final remember = await storage.getRememberMe();
      if (remember) {
        final savedUser = await storage.getSavedUsername();
        final savedPass = await storage.getSavedPassword();
        if (savedUser != null &&
            savedUser.isNotEmpty &&
            savedPass != null &&
            savedPass.isNotEmpty) {
          try {
            final authService = ref.read(residentAuthServiceProvider);
            await authService.login(savedUser, savedPass);
            if (kDebugMode) debugPrint('✅ [Auth] Silent auto-login succeeded at startup');
            state = state.copyWith(status: AuthStatus.authenticated, isLoading: false);
            return;
          } on DioException catch (e) {
            final code = e.response?.statusCode;
            final stillHasToken = (await storage.getAccessToken())?.isNotEmpty == true ||
                (await storage.getRefreshToken())?.isNotEmpty == true;
            if ((code == null || code >= 500) && stillHasToken) {
              state = state.copyWith(status: AuthStatus.authenticated, isLoading: false);
              return;
            }
          } catch (_) {}
        }
      }

      // Refresh и автовход не помогли — очищаем токены и переходим на экран входа
      if (kDebugMode) debugPrint('❌ [Auth] Token expired and refresh failed — forcing login');
      await storage.clearAuthData();
      state = state.copyWith(status: AuthStatus.unauthenticated, isLoading: false);
      return;
    }

    // Токен есть и не истёк
    state = state.copyWith(status: AuthStatus.authenticated, isLoading: false);
  }

  Future<void> login(
    String username,
    String password, {
    bool rememberMe = true,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final authService = ref.read(residentAuthServiceProvider);
      final storage = ref.read(secureStorageServiceProvider);
      await authService.login(username, password);
      await storage.saveRememberedCredentials(
        username: username,
        password: password,
        rememberMe: rememberMe,
      );
      ref.read(qrInviteTokenProvider.notifier).clear();
      ref.read(loginNoticeProvider.notifier).clear();
      state = state.copyWith(
        status: AuthStatus.authenticated,
        isLoading: false,
        clearError: true,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('🔥 [AuthProvider] Caught error: $e, type: ${e.runtimeType}');
      String errorMessage = 'Произошла непредвиденная ошибка: $e';
      
      if (e is DioException) {
        if (e.type == DioExceptionType.connectionTimeout || 
            e.type == DioExceptionType.receiveTimeout ||
            e.type == DioExceptionType.connectionError) {
          errorMessage = 'Ошибка сети. Проверьте подключение к интернету.';
        } else if (e.response != null) {
          final statusCode = e.response!.statusCode;
          final rawData = e.response?.data;
          String? detail;
          if (rawData is Map) {
            final rawDetail = rawData['detail'];
            if (rawDetail is String && rawDetail.trim().isNotEmpty) {
              detail = rawDetail.trim();
            } else if (rawDetail is List && rawDetail.isNotEmpty) {
              final first = rawDetail.first;
              if (first is Map && first['msg'] != null) {
                detail = first['msg'].toString();
              }
            }
          }
          if (statusCode == 401) {
            errorMessage = detail ?? 'Неверный логин или пароль.';
          } else if (statusCode == 403) {
            errorMessage = detail ?? 'Доступ запрещён.';
          } else if (statusCode == 400) {
            errorMessage = detail ?? 'Неверный запрос.';
          } else if (statusCode == 429) {
            errorMessage = detail ?? 'Слишком много попыток входа. Попробуйте позже.';
          } else if (statusCode != null && statusCode >= 500) {
            errorMessage = serverErrorWithReference(e) ?? 'Ошибка сервера. Попробуйте позже.';
          } else {
            errorMessage = detail ?? 'Ошибка: ${e.response?.statusMessage}';
          }
        }
      }

      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        isLoading: false,
        errorMessage: errorMessage,
      );
    }
  }

  Future<void> logout() async {
    final authService = ref.read(residentAuthServiceProvider);
    ref.read(realtimeServiceProvider).disconnect();
    await authService.logout();
    ref.read(qrInviteTokenProvider.notifier).clear();
    state = AuthState(status: AuthStatus.unauthenticated);
  }
}
