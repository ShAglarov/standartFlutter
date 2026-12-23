import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'utils/app_theme.dart';
import 'utils/image_cache_budget.dart';
import 'utils/platform_info.dart';
import 'providers/theme_provider.dart';
import 'utils/constants.dart';
import 'screens/resident_home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/register_screen.dart';
import 'providers/auth_providers.dart';
import 'services/secure_storage_service.dart';
import 'services/server_manager.dart';
import 'utils/qr_invite_link.dart';

final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureImageCache(PaintingBinding.instance.imageCache);
  // SECURITY: в release проверка TLS обязательна, на Web — no-op.
  AppPlatform.initGlobalHttpOverrides();

  await AppPlatform.initMacOsWindow();

  // ============================================================
  // Инициализация ServerManager
  // ============================================================
  final serverManager = ServerManagerNotifier(
    read: (key) => SecureStorageService.readRaw('sm_$key'),
    write: (key, value) => SecureStorageService.writeRaw('sm_$key', value),
    onServerSwitch: () async {
      await SecureStorageService.deleteRaw(AppConstants.accessTokenKey);
      await SecureStorageService.deleteRaw(AppConstants.refreshTokenKey);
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
    ref.listen<AuthState>(authProvider, (prev, next) {
      if (prev?.status == AuthStatus.authenticated &&
          next.status != AuthStatus.authenticated) {
        ref.read(residentProfileProvider.notifier).set(null);
        ref.invalidate(residentDebtProvider);
        ref.invalidate(residentIncidentsProvider);
      }
    });
    final (status, loading) = ref.watch(
      authProvider.select((state) => (state.status, state.isLoading)),
    );
    final themeMode = ref.watch(themeModeProvider);
    final inviteToken = ref.watch(qrInviteTokenProvider);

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
      home: _getHome(status, loading, inviteToken),
    );
  }

  Widget _getHome(AuthStatus status, bool loading, String? inviteToken) {
    if (loading && status == AuthStatus.initial) {
      return Scaffold(
        backgroundColor: AppTheme.effectiveDarkBackground,
        body: const Center(
          child: CircularProgressIndicator(color: AppTheme.primaryBlue),
        ),
      );
    }

    if (status == AuthStatus.authenticated) {
      // Через шлюз: при долге сначала красный экран, затем «Мой дом».
      return const ResidentGateScreen();
    }

    if (inviteToken != null && inviteToken.isNotEmpty) {
      return RegisterScreen(
        key: ValueKey('qr_register_$inviteToken'),
        inviteToken: inviteToken,
      );
    }

    return const LoginScreen();
  }
}
