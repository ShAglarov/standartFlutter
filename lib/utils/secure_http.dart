import 'package:universal_io/universal_io.dart';

import 'package:flutter/foundation.dart';

/// Настройка TLS для HTTP/WebSocket клиентов (IO-платформы).
/// В release проверка сертификата обязательна; обход — только в debug.
class SecureHttp {
  SecureHttp._();

  static final List<String> trustedCertificateAuthorities = <String>[];

  static bool get allowInsecureCertificates => kDebugMode;

  static SecurityContext buildSecurityContext() {
    final context = SecurityContext.defaultContext;
    for (final pem in trustedCertificateAuthorities) {
      try {
        context.setTrustedCertificatesBytes(pem.codeUnits);
      } catch (e) {
        debugPrint('⚠️ [SecureHttp] Failed to add trusted CA: $e');
      }
    }
    return context;
  }

  static void applyTo(HttpClient client) {
    if (allowInsecureCertificates) {
      client.badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;
    }
  }
}

class SecureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client =
        super.createHttpClient(context ?? SecureHttp.buildSecurityContext());
    SecureHttp.applyTo(client);
    return client;
  }
}
