import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teploservice_flutter/main.dart';
import 'package:teploservice_flutter/providers/auth_providers.dart';
import 'package:teploservice_flutter/screens/login_screen.dart';
import 'package:teploservice_flutter/services/secure_storage_service.dart';
import 'package:teploservice_flutter/services/server_manager.dart';

class _SmokeStorage extends SecureStorageService {
  @override
  Future<String?> getAccessToken() async => null;

  @override
  Future<String?> getRefreshToken() async => null;

  @override
  Future<bool> getRememberMe() async => false;

  @override
  Future<String?> getSavedUsername() async => null;

  @override
  Future<String?> getSavedPassword() async => null;
}

void main() {
  testWidgets('MyApp boots inside ProviderScope and displays LoginScreen',
      (WidgetTester tester) async {
    final mem = <String, String>{};
    final serverManager = ServerManagerNotifier(
      read: (k) async => mem[k],
      write: (k, v) async => mem[k] = v,
      onServerSwitch: () async {},
    );
    await serverManager.init();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          serverManagerProvider.overrideWithValue(serverManager),
          secureStorageServiceProvider.overrideWithValue(_SmokeStorage()),
          authProvider.overrideWithValue(
            AuthState(status: AuthStatus.unauthenticated, isLoading: false),
          ),
        ],
        child: const MyApp(),
      ),
    );
    await tester.pump();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Кабинет жильца'), findsOneWidget);
  });
}
