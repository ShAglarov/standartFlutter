import 'package:flutter_test/flutter_test.dart';
import 'package:teploservice_flutter/services/secure_storage_service.dart';
import 'package:teploservice_flutter/services/server_manager.dart';

void main() {
  group('Web compatibility & same-origin isolation', () {
    test('Web default baseUrl uses same-origin when hosted on production domain',
        () {
      final url = ServerManagerNotifier.defaultBaseUrlForPlatform(
        isWebOverride: true,
        baseUriOverride: Uri.parse('https://standart.teploservis05.ru/jkh/'),
      );
      expect(url, 'https://standart.teploservis05.ru/api/v1');

      final wsUrl = ServerManagerNotifier.defaultWsBaseUrlForPlatform(
        isWebOverride: true,
        baseUriOverride: Uri.parse('https://standart.teploservis05.ru/jkh/'),
      );
      expect(wsUrl, 'wss://standart.teploservis05.ru/api/v1/sync/ws');
    });

    test('Web default baseUrl falls back to standart prod on localhost', () {
      final url = ServerManagerNotifier.defaultBaseUrlForPlatform(
        isWebOverride: true,
        baseUriOverride: Uri.parse('http://localhost:8080/jkh/'),
      );
      expect(url, 'https://standart.teploservis05.ru/api/v1');
    });

    test('Native default baseUrl stays api.teploservis05.ru', () {
      final url = ServerManagerNotifier.defaultBaseUrlForPlatform(
        isWebOverride: false,
      );
      expect(url, 'https://api.teploservis05.ru/api/v1');
    });

    test('Web secure storage is isolated from staff app default keys', () {
      expect(
        appSecureStorage.webOptions.publicKey,
        isNot('FlutterSecureStorage'),
      );
      expect(appSecureStorage.webOptions.publicKey, 'StandartJkhStorage');
      expect(
        appSecureStorage.webOptions.dbName,
        'StandartJkhEncryptedStorage',
      );
    });
  });
}
