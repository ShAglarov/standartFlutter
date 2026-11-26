import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'utils/app_theme.dart';
import 'utils/platform_info.dart';
import 'providers/theme_provider.dart';
import 'utils/constants.dart';
import 'screens/resident_home_screen.dart';
import 'screens/login_screen.dart';
import 'providers/auth_providers.dart';
import 'services/secure_storage_service.dart';
import 'services/server_manager.dart';

final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // SECURITY: в release проверка TLS обязательна, на Web — no-op.
  AppPlatform.initGlobalHttpOverrides();

  await AppPlatform.initMacOsWindow();

  // ============================================================
  // Инициализация ServerManager
  // ============================================================
  const storage = appSecureStorage;

  final serverManager = ServerManagerNotifier(
    read: (key) => storage.read(key: 'sm_$key'),
    write: (key, value) => storage.write(key: 'sm_$key', value: value),
    onServerSwitch: () async {
      await storage.delete(key: AppConstants.accessTokenKey);
      await storage.delete(key: AppConstants.refreshTokenKey);
      debugPrint('🖥️ [Main] Токены очищены при смене сервера');
    },
  );
  await serverManager.init();

  // Устанавливаем текущие URL в AppConstants
  _syncConstants(serverManager.state);

  serverManager.addListener(() {
    _syncConstants(serverManager.state);
  });

  runApp(
    ProviderScope(
      overrides: [
        serverManagerProvider.overrideWith((_) => serverManager),
      ],
      child: const MyApp(),
    ),
  );
}

/// Синхронизация AppConstants с текущим активным сервером
void _syncConstants(ServerManagerState state) {
  AppConstants.baseUrl = state.currentBaseUrl;
  AppConstants.wsBaseUrl = state.currentWsBaseUrl;
  debugPrint('🖥️ [Main] baseUrl = ${AppConstants.baseUrl}');
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'Кабинет жильца',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      scaffoldMessengerKey: scaffoldMessengerKey,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('ru'),
        Locale('en'),
      ],
      locale: const Locale('ru'),
      home: _getHome(authState),
    );
  }

  Widget _getHome(AuthState authState) {
    if (authState.isLoading && authState.status == AuthStatus.initial) {
      return Scaffold(
        backgroundColor: AppTheme.effectiveDarkBackground,
        body: const Center(
          child: CircularProgressIndicator(color: AppTheme.primaryBlue),
        ),
      );
    }

    if (authState.status == AuthStatus.authenticated) {
      // Через шлюз: при долге сначала красный экран, затем «Мой дом».
      return const ResidentGateScreen();
    }

    return const LoginScreen();
  }
}
