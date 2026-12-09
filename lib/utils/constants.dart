import '../services/server_manager.dart';

class AppConstants {
  // ============================================================
  // Dynamic server URLs — обновляются при смене сервера
  // ============================================================
  
  /// Текущий baseUrl. По умолчанию дефолтный продакшн-сервер (на Web — same-origin).
  /// Обновляется из ServerManager при инициализации и смене сервера.
  static String baseUrl = ServerManagerNotifier.defaultBaseUrlForPlatform();
  static String wsBaseUrl = ServerManagerNotifier.defaultWsBaseUrlForPlatform();
  
  // Auth Endpoints (ensure they start with a slash)
  static const String login = '/auth/login';
  static const String register = '/auth/register';
  static const String refresh = '/auth/refresh';
  static const String heartbeat = '/auth/heartbeat';
  static const String logout = '/auth/logout';
  static const String currentUser = '/users/me';
  
  // Resident Endpoints
  static const String residentLogin = '/residents/login';
  static const String residentInvite = '/residents/invite';
  static const String residentRegister = '/residents/register';
  static const String residentMe = '/residents/me';
  static const String residentIncidents = '/residents/me/incidents';
  static const String residentManagementCompany = '/residents/me/management-company';
  static const String residentAccount = '/residents/me/account';
  static const String residentDebt = '/residents/me/debt';
  static const String residentReceipt = '/residents/me/receipt';
  static const String residentMeters = '/residents/me/meters';
  
  // Storage Keys
  static const String accessTokenKey = 'access_token';
  static const String refreshTokenKey = 'refresh_token';
  static const String userProfileKey = 'user_profile';
  static const String rememberMeKey = 'remember_me';
  static const String savedUsernameKey = 'saved_resident_username';
  static const String savedPasswordKey = 'saved_resident_password';
}
