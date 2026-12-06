import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teploservice_flutter/screens/login_screen.dart';
import 'package:teploservice_flutter/screens/register_screen.dart';
import 'package:teploservice_flutter/services/resident_auth_service.dart';
import 'package:teploservice_flutter/services/secure_storage_service.dart';
import 'package:teploservice_flutter/services/server_manager.dart';
import 'package:teploservice_flutter/utils/qr_invite_link.dart';
import 'package:teploservice_flutter/utils/russian_email_validator.dart';
import 'package:teploservice_flutter/utils/russian_phone_formatter.dart';
import 'package:teploservice_flutter/utils/web_safe_password_controller.dart';

class _InMemorySecureStorage extends SecureStorageService {
  final Map<String, String> _mem = {};
  bool _remember = true;

  @override
  Future<void> saveAccessToken(String token) async => _mem['access'] = token;

  @override
  Future<String?> getAccessToken() async => _mem['access'];

  @override
  Future<void> saveRefreshToken(String token) async => _mem['refresh'] = token;

  @override
  Future<String?> getRefreshToken() async => _mem['refresh'];

  @override
  Future<void> deleteAccessToken() async => _mem.remove('access');

  @override
  Future<void> deleteRefreshToken() async => _mem.remove('refresh');

  @override
  Future<void> clearAuthData() async {
    _mem.remove('access');
    _mem.remove('refresh');
  }

  @override
  Future<void> saveRememberedCredentials({
    required String username,
    required String password,
    required bool rememberMe,
  }) async {
    _remember = rememberMe;
    if (rememberMe) {
      _mem['saved_user'] = username.trim();
      _mem['saved_pass'] = password;
    } else {
      _mem.remove('saved_user');
      _mem.remove('saved_pass');
    }
  }

  @override
  Future<bool> getRememberMe() async => _remember;

  @override
  Future<String?> getSavedUsername() async => _mem['saved_user'];

  @override
  Future<String?> getSavedPassword() async => _mem['saved_pass'];

  @override
  Future<void> clearSavedCredentials() async {
    _mem.remove('saved_user');
    _mem.remove('saved_pass');
  }
}

class _FakeResidentAuthService extends ResidentAuthService {
  final Future<ResidentInviteInfo> Function(String token) _inviteHandler;
  Map<String, dynamic>? lastRegistrationPayload;

  _FakeResidentAuthService(
    SecureStorageService storage, {
    Future<ResidentInviteInfo> Function(String token)? inviteHandler,
  })  : _inviteHandler = inviteHandler ?? _defaultAvailableInvite,
        super(Dio(), storage);

  static Future<ResidentInviteInfo> _defaultAvailableInvite(
    String token,
  ) async =>
      const ResidentInviteInfo(
        valid: true,
        organizationName: 'ООО «УК-18»',
        organizationCity: 'г. Махачкала',
        address: 'ул. Гамидова, д. 18',
        apartment: '12',
        accountNumber: 'LS-1812',
        alreadyRegistered: false,
        hasPendingRequest: false,
        canRegister: true,
        status: 'available',
      );

  @override
  Future<ResidentInviteInfo> lookupInvite(String qrInviteToken) =>
      _inviteHandler(qrInviteToken);

  @override
  Future<Map<String, dynamic>> registerResident({
    required String qrInviteToken,
    required String fullName,
    required String email,
    required String phoneNumber,
    required String password,
  }) async {
    lastRegistrationPayload = {
      'qr_invite_token': qrInviteToken,
      'full_name': fullName,
      'email': email,
      'phone_number': phoneNumber,
      'password': password,
    };
    return {
      'id': 501,
      'email': email,
      'phone_number': phoneNumber,
      'organization_name': 'ООО «УК-18»',
      'address': 'ул. Гамидова, д. 18',
      'apartment': '12',
      'account_number': 'LS-1812',
      'approval_status': 'PENDING',
      'message': 'Заявка отправлена администратору УК на подтверждение.',
    };
  }
}

class _TestQrInviteNotifier extends QrInviteTokenNotifier {
  final String? _seed;
  _TestQrInviteNotifier(this._seed);

  @override
  String? build() => _seed;
}

Future<(ServerManagerNotifier, ServerManagerState)> _buildTestServerManager() async {
  final mgrMem = <String, String>{};
  final serverManager = ServerManagerNotifier(
    read: (k) async => mgrMem[k],
    write: (k, v) async => mgrMem[k] = v,
    onServerSwitch: () async {},
  );
  await serverManager.init();
  final serverState = ServerManagerState(
    servers: [
      ServerEntry(
        id: 'default',
        name: 'Standart',
        url: 'https://standart.teploservis05.ru',
      ),
    ],
    activeServerId: 'default',
  );
  return (serverManager, serverState);
}

void main() {
  group('extractQrInviteToken', () {
    test('extracts valid token from query or hash fragment and rejects invalid', () {
      expect(
        extractQrInviteToken(
          Uri.parse('https://standart.teploservis05.ru/jkh/?r=k9P2mX7vQ4wL8nRt'),
        ),
        'k9P2mX7vQ4wL8nRt',
      );
      expect(
        extractQrInviteToken(
          Uri.parse('https://standart.teploservis05.ru/jkh/#/?r=AbCd_1234-EfGh56'),
        ),
        'AbCd_1234-EfGh56',
      );
      expect(
        extractQrInviteToken(Uri.parse('https://standart.teploservis05.ru/jkh/')),
        isNull,
      );
      expect(
        extractQrInviteToken(
          Uri.parse('https://standart.teploservis05.ru/jkh/?r=short'),
        ),
        isNull,
      );
      expect(
        extractQrInviteToken(
          Uri.parse('https://standart.teploservis05.ru/jkh/?r=<script>alert(1)</script>'),
        ),
        isNull,
      );
    });
  });

  group('RussianEmailValidator backend parity', () {
    test('accepts Russian providers, Cyrillic .рф and punycode .xn--p1ai', () {
      for (final email in const [
        'ivan@mail.ru',
        'petr@yandex.ru',
        'olga@ya.ru',
        'user@bk.ru',
        'user@list.ru',
        'user@inbox.ru',
        'user@rambler.ru',
        'user@vk.com',
        'user@vk.ru',
        'resident@домжкх.рф',
        'дом@ук.рф',
        'user@xn--80ajghb3a.xn--p1ai',
        'UPPER@MAIL.RU',
      ]) {
        expect(
          RussianEmailValidator.validate(email),
          isNull,
          reason: '$email should be accepted',
        );
      }
    });

    test('blocks foreign providers, .ru foreign aliases, sibmail.com and malformed emails', () {
      for (final email in const [
        'u@gmail.com',
        'u@gmail.ru',
        'u@sub.gmail.com',
        'u@hotmail.com',
        'u@hotmail.ru',
        'u@outlook.com',
        'u@outlook.ru',
        'u@icloud.com',
        'u@icloud.ru',
        'u@yahoo.com',
        'u@yahoo.ru',
        'u@proton.me',
        'u@proton.ru',
        'u@protonmail.com',
        'u@yandex.com',
        'u@sibmail.com',
        'u@ukr.net',
        'u@company.de',
        '.dot@mail.ru',
        'a..b@mail.ru',
        'a@-mail.ru',
        '',
      ]) {
        expect(
          RussianEmailValidator.validate(email),
          isNotNull,
          reason: '$email should be blocked',
        );
      }
    });
  });

  group('WebSafePasswordController', () {
    testWidgets('masks password with bullets on Web while keeping real text and toggling without losing text',
        (tester) async {
      final ctrl = WebSafePasswordController(
        text: 'MySecret123',
        obscured: true,
        maskInTextSpan: true,
      );
      addTearDown(ctrl.dispose);

      var notified = 0;
      ctrl.addListener(() => notified++);

      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final maskedSpan = ctrl.buildTextSpan(
        context: ctx,
        style: const TextStyle(fontSize: 16),
        withComposing: false,
      );
      expect(maskedSpan.toPlainText(), '•••••••••••');
      expect(maskedSpan.toPlainText().length, ctrl.text.length);
      expect(ctrl.text, 'MySecret123');

      ctrl.toggleObscured();
      expect(ctrl.obscured, isFalse);
      expect(notified, 1);

      final revealedSpan = ctrl.buildTextSpan(
        context: ctx,
        style: const TextStyle(fontSize: 16),
        withComposing: false,
      );
      expect(revealedSpan.toPlainText(), 'MySecret123');

      ctrl.toggleObscured();
      expect(ctrl.obscured, isTrue);
      expect(notified, 2);

      // На нативных платформах (maskInTextSpan: false) buildTextSpan отдаёт исходный текст,
      // т.к. скрытие выполняет нативный obscureText
      final nativeCtrl = WebSafePasswordController(
        text: 'NativePass1',
        obscured: true,
        maskInTextSpan: false,
      );
      addTearDown(nativeCtrl.dispose);
      final nativeSpan = nativeCtrl.buildTextSpan(
        context: ctx,
        style: const TextStyle(fontSize: 16),
        withComposing: false,
      );
      expect(nativeSpan.toPlainText(), 'NativePass1');
    });
  });

  group('RussianPhoneInputFormatter', () {
    const formatter = RussianPhoneInputFormatter();

    TextEditingValue applyEdit(TextEditingValue oldVal, String newText, {int? cursor}) {
      return formatter.formatEditUpdate(
        oldVal,
        TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(offset: cursor ?? newText.length),
        ),
      );
    }

    test('converts leading 8 and 10-digit input into +7 (XXX) XXX-XX-XX', () {
      expect(formatRussianPhone('89884533556'), '+7 (988) 453-35-56');
      expect(formatRussianPhone('9884533556'), '+7 (988) 453-35-56');
      expect(formatRussianPhone('+79884533556'), '+7 (988) 453-35-56');
      expect(formatRussianPhone('79884533556'), '+7 (988) 453-35-56');
      expect(formatRussianPhone('8 (988) 453-35-56'), '+7 (988) 453-35-56');
      expect(formatRussianPhone('+7 (872) 200-00-00'), '+7 (872) 200-00-00');

      expect(validateRussianPhone('+7 (988) 453-35-56'), isNull);
      expect(validateRussianPhone('89884533556'), isNull);
      expect(validateRussianPhone('9884533556'), isNull);
      expect(validateRussianPhone('98845'), isNotNull);
      expect(validateRussianPhone(''), isNotNull);
    });

    test('formats character-by-character starting with 8 or 9 and backspaces cleanly to empty', () {
      // Начинаем с 8: 8 -> +7, далее 9884533556 -> +7 (988) 453-35-56
      var val = TextEditingValue.empty;
      for (final ch in '89884533556'.split('')) {
        val = applyEdit(val, '${val.text}$ch');
      }
      expect(val.text, '+7 (988) 453-35-56');
      expect(val.selection.baseOffset, val.text.length);

      // Начинаем сразу с 9: 9 -> +7 (9, далее 884533556 -> +7 (988) 453-35-56
      val = TextEditingValue.empty;
      val = applyEdit(val, '9');
      expect(val.text, '+7 (9');
      expect(val.selection.baseOffset, 5);
      for (final ch in '884533556'.split('')) {
        val = applyEdit(val, '${val.text}$ch');
      }
      expect(val.text, '+7 (988) 453-35-56');

      // Backspace до самого пустого поля без застревания на +7 или разделителях
      var safety = 0;
      while (val.text.isNotEmpty && safety < 30) {
        val = applyEdit(val, val.text.substring(0, val.text.length - 1));
        safety++;
      }
      expect(val.text, '');
      expect(safety, lessThan(20));
    });
  });

  testWidgets('RegisterScreen shows read-only QR account data, blocks foreign email and submits only QR token + personal fields',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = _InMemorySecureStorage();
    final fakeAuth = _FakeResidentAuthService(storage);
    const qrToken = 'k9P2mX7vQ4wL8nRt';

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageServiceProvider.overrideWithValue(storage),
          residentAuthServiceProvider.overrideWithValue(fakeAuth),
          qrInviteTokenProvider.overrideWith(() => _TestQrInviteNotifier(qrToken)),
        ],
        child: const MaterialApp(
          home: RegisterScreen(inviteToken: qrToken),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Видим read-only карточку с привязанными УК/домом/кв/ЛС и отсутствие открытых пикеров
    expect(find.byKey(const Key('register_readonly_account_card')), findsOneWidget);
    expect(find.textContaining('ООО «УК-18»', findRichText: true), findsOneWidget);
    expect(find.textContaining('ул. Гамидова, д. 18', findRichText: true), findsOneWidget);
    expect(find.textContaining('LS-1812', findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('register_org_dropdown')), findsNothing);
    expect(find.byKey(const Key('register_house_picker')), findsNothing);
    expect(find.byKey(const Key('register_apartment_field')), findsNothing);
    // Подсказка про вход по телефону или Email и разъяснение формата номера телефона
    expect(find.byKey(const Key('register_login_credentials_note')), findsOneWidget);
    expect(
      find.textContaining('код +7 подставится автоматически'),
      findsOneWidget,
    );

    // Вводим зарубежную почту — кнопка отправки синхронно блокируется
    await tester.enterText(
      find.byKey(const Key('register_email_field')),
      'resident@gmail.com',
    );
    await tester.pump();

    final blockedBtn = tester.widget<FilledButton>(
      find.byKey(const Key('register_submit_btn')),
    );
    expect(blockedBtn.onPressed, isNull);
    expect(find.text('Укажите российскую почту'), findsOneWidget);
    expect(find.byKey(const Key('register_email_inline_error')), findsOneWidget);

    // Меняем на российскую почту — кнопка сразу разблокируется
    await tester.enterText(
      find.byKey(const Key('register_email_field')),
      'Resident@Mail.RU',
    );
    await tester.pump();

    final enabledBtn = tester.widget<FilledButton>(
      find.byKey(const Key('register_submit_btn')),
    );
    expect(enabledBtn.onPressed, isNotNull);

    await tester.enterText(
      find.byKey(const Key('register_fullname_field')),
      'Иванов Иван Иванович',
    );
    // Проверяем автоформат телефона: 89884533556 -> +7 (988) 453-35-56
    await tester.enterText(
      find.byKey(const Key('register_phone_field')),
      '89884533556',
    );
    await tester.pump();
    final phoneFieldAfter8 = tester.widget<TextFormField>(
      find.byKey(const Key('register_phone_field')),
    );
    expect(phoneFieldAfter8.controller?.text, '+7 (988) 453-35-56');

    // Проверяем автоформат телефона без 8: 9884533556 -> +7 (988) 453-35-56
    await tester.enterText(
      find.byKey(const Key('register_phone_field')),
      '9884533556',
    );
    await tester.pump();
    expect(phoneFieldAfter8.controller?.text, '+7 (988) 453-35-56');

    await tester.enterText(
      find.byKey(const Key('register_password_field')),
      'MySecret123',
    );
    await tester.enterText(
      find.byKey(const Key('register_confirm_password_field')),
      'MySecret123',
    );
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('register_submit_btn')));
    await tester.tap(find.byKey(const Key('register_submit_btn')));
    await tester.pumpAndSettle();

    expect(fakeAuth.lastRegistrationPayload, isNotNull);
    expect(fakeAuth.lastRegistrationPayload!['qr_invite_token'], qrToken);
    expect(fakeAuth.lastRegistrationPayload!['email'], 'resident@mail.ru');
    expect(fakeAuth.lastRegistrationPayload!['phone_number'], '+7 (988) 453-35-56');
    expect(fakeAuth.lastRegistrationPayload!.containsKey('organization_id'), isFalse);
    expect(fakeAuth.lastRegistrationPayload!.containsKey('apartment'), isFalse);
    expect(fakeAuth.lastRegistrationPayload!.containsKey('account_number'), isFalse);

    expect(await storage.getSavedUsername(), 'resident@mail.ru');
    expect(await storage.getSavedPassword(), 'MySecret123');
    expect(await storage.getRememberMe(), isTrue);

    expect(find.byKey(const Key('register_check_and_login_btn')), findsOneWidget);
    expect(find.byKey(const Key('register_done_return_login_btn')), findsOneWidget);
    expect(
      find.textContaining('resident@mail.ru или +7 (988) 453-35-56'),
      findsOneWidget,
    );
  });

  testWidgets('Already-registered QR invite blocks registration and redirects to LoginScreen with notice',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = _InMemorySecureStorage();
    final (serverManager, serverState) = await _buildTestServerManager();
    const qrToken = 'AlreadyReg123456';

    final fakeAuth = _FakeResidentAuthService(
      storage,
      inviteHandler: (_) async => const ResidentInviteInfo(
        valid: true,
        organizationName: 'ООО «УК-18»',
        address: 'ул. Гамидова, д. 18',
        apartment: '12',
        accountNumber: 'LS-1812',
        alreadyRegistered: true,
        hasPendingRequest: false,
        canRegister: false,
        status: 'already_registered',
        message: 'Эта квартира уже зарегистрирована в личном кабинете. Войдите по электронной почте и паролю.',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageServiceProvider.overrideWithValue(storage),
          residentAuthServiceProvider.overrideWithValue(fakeAuth),
          serverManagerProvider.overrideWithValue(serverManager),
          serverStateProvider.overrideWith((_) => Stream.value(serverState)),
          qrInviteTokenProvider.overrideWith(() => _TestQrInviteNotifier(qrToken)),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              final tok = ref.watch(qrInviteTokenProvider);
              if (tok != null && tok.isNotEmpty) {
                return RegisterScreen(inviteToken: tok);
              }
              return const LoginScreen();
            },
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Регистрация заблокирована -> автоматически открылся LoginScreen с уведомлением
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byKey(const Key('register_submit_btn')), findsNothing);
    expect(find.byKey(const Key('login_notice_banner')), findsOneWidget);
    expect(
      find.textContaining('Эта квартира уже зарегистрирована'),
      findsOneWidget,
    );
  });

  testWidgets('Pending QR invite and invalid 404 QR invite block form and offer return to login',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = _InMemorySecureStorage();

    // 1) Pending approval
    final pendingAuth = _FakeResidentAuthService(
      storage,
      inviteHandler: (_) async => const ResidentInviteInfo(
        valid: true,
        organizationName: 'ООО «УК-18»',
        address: 'ул. Гамидова, д. 18',
        apartment: '12',
        accountNumber: 'LS-1812',
        alreadyRegistered: false,
        hasPendingRequest: true,
        canRegister: false,
        status: 'pending_approval',
        message: 'Заявка на регистрацию для этой квартиры уже отправлена.',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageServiceProvider.overrideWithValue(storage),
          residentAuthServiceProvider.overrideWithValue(pendingAuth),
        ],
        child: const MaterialApp(
          home: RegisterScreen(inviteToken: 'PendingTok123456'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('register_pending_exists_card')), findsOneWidget);
    expect(find.byKey(const Key('register_submit_btn')), findsNothing);
    expect(find.byKey(const Key('register_go_to_login_btn')), findsOneWidget);

    // 2) Invalid 404 token
    final invalidAuth = _FakeResidentAuthService(
      storage,
      inviteHandler: (_) async => throw DioException(
        requestOptions: RequestOptions(path: '/residents/invite/InvalidToken9999'),
        response: Response(
          requestOptions: RequestOptions(path: '/residents/invite/InvalidToken9999'),
          statusCode: 404,
          data: {'detail': 'Ссылка приглашения недействительна или устарела'},
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageServiceProvider.overrideWithValue(storage),
          residentAuthServiceProvider.overrideWithValue(invalidAuth),
        ],
        child: const MaterialApp(
          home: RegisterScreen(inviteToken: 'InvalidToken9999'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('register_invite_error_card')), findsOneWidget);
    expect(find.byKey(const Key('register_submit_btn')), findsNothing);
    expect(find.byKey(const Key('register_go_to_login_btn')), findsOneWidget);
  });

  testWidgets('LoginScreen hides open registration, shows QR hint, prefills and clears remembered credentials',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = _InMemorySecureStorage();
    await storage.saveRememberedCredentials(
      username: 'saved_user@mail.ru',
      password: 'SavedPassword1',
      rememberMe: true,
    );
    final (serverManager, serverState) = await _buildTestServerManager();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageServiceProvider.overrideWithValue(storage),
          serverManagerProvider.overrideWithValue(serverManager),
          serverStateProvider.overrideWith((_) => Stream.value(serverState)),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Заголовок «Кабинет жильца» есть, поле входа принимает Email или телефон,
    // а выбор сервера и URL сервера полностью скрыты
    expect(find.text('Кабинет жильца'), findsOneWidget);
    expect(find.text('Email или телефон'), findsOneWidget);
    expect(find.byIcon(Icons.dns_rounded), findsNothing);
    expect(find.textContaining('standart.teploservis05.ru'), findsNothing);
    expect(find.text('Сервер не выбран'), findsNothing);

    // Кнопки открытой регистрации НЕТ, вместо неё подсказка про QR-код с квитанции/чека
    expect(find.byKey(const Key('login_open_register_btn')), findsNothing);
    expect(find.byKey(const Key('login_qr_register_hint')), findsOneWidget);
    expect(
      find.textContaining('отсканируйте QR-код «Кабинет жильца»'),
      findsOneWidget,
    );

    // Подсказка про восстановление логина/пароля в офисе УК и диалог при нажатии
    expect(find.byKey(const Key('login_forgot_credentials_hint')), findsOneWidget);
    expect(find.text('Забыли логин или пароль?'), findsOneWidget);
    expect(
      find.textContaining('обратитесь в офис вашей управляющей компании'),
      findsOneWidget,
    );

    await tester.ensureVisible(
      find.byKey(const Key('login_forgot_credentials_hint')),
    );
    await tester.tap(find.byKey(const Key('login_forgot_credentials_hint')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(
      find.byKey(const Key('login_forgot_credentials_dialog')),
      findsOneWidget,
    );
    expect(find.text('Восстановление доступа'), findsOneWidget);
    expect(find.textContaining('паспорт и квитанцию'), findsOneWidget);

    await tester.tap(find.text('Понятно'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.byKey(const Key('login_forgot_credentials_dialog')),
      findsNothing,
    );

    final userField = tester.widget<TextFormField>(
      find.byKey(const Key('login_username_field')),
    );
    final passField = tester.widget<TextFormField>(
      find.byKey(const Key('login_password_field')),
    );
    expect(userField.controller?.text, 'saved_user@mail.ru');
    expect(passField.controller?.text, 'SavedPassword1');
    expect(find.byType(AutofillGroup), findsOneWidget);

    // Выключаем тумблер «Запомнить вход» -> сохранённые учётные данные очищаются
    await tester.tap(find.byKey(const Key('login_remember_me_switch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(await storage.getRememberMe(), isFalse);
    expect(await storage.getSavedUsername(), isNull);
    expect(await storage.getSavedPassword(), isNull);
  });
}
