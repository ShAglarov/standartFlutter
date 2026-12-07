import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teploservice_flutter/screens/login_screen.dart';
import 'package:teploservice_flutter/services/secure_storage_service.dart';
import 'package:teploservice_flutter/services/server_manager.dart';
import 'package:teploservice_flutter/utils/login_input_formatter.dart';

class _MemStorage extends SecureStorageService {
  final Map<String, String> _mem = {};
  bool _remember = true;

  @override
  Future<void> saveRememberedCredentials({
    required String username,
    required String password,
    required bool rememberMe,
  }) async {
    _remember = rememberMe;
    if (rememberMe) {
      _mem['u'] = username;
      _mem['p'] = password;
    } else {
      _mem.clear();
    }
  }

  @override
  Future<bool> getRememberMe() async => _remember;

  @override
  Future<String?> getSavedUsername() async => _mem['u'];

  @override
  Future<String?> getSavedPassword() async => _mem['p'];
}

Future<(ServerManagerNotifier, ServerManagerState)> _buildServer() async {
  final mem = <String, String>{};
  final mgr = ServerManagerNotifier(
    read: (k) async => mem[k],
    write: (k, v) async => mem[k] = v,
    onServerSwitch: () async {},
  );
  await mgr.init();
  final state = ServerManagerState(
    servers: [
      ServerEntry(
        id: 'default',
        name: 'Standart',
        url: 'https://standart.teploservis05.ru',
      ),
    ],
    activeServerId: 'default',
  );
  return (mgr, state);
}

void main() {
  group('SmartLoginInputFormatter', () {
    const formatter = SmartLoginInputFormatter();

    TextEditingValue applyEdit(
      TextEditingValue oldVal,
      String newText, {
      int? cursor,
    }) {
      return formatter.formatEditUpdate(
        oldVal,
        TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(offset: cursor ?? newText.length),
        ),
      );
    }

    test('formats 8988..., 988..., 7988..., +7988... into +7 (XXX) XXX-XX-XX', () {
      // Посимвольный ввод начиная с 8: 8988 -> +7 (988, полный -> +7 (988) 453-35-56
      var val = TextEditingValue.empty;
      for (final ch in '8988'.split('')) {
        val = applyEdit(val, '${val.text}$ch');
      }
      expect(val.text, '+7 (988');
      for (final ch in '4533556'.split('')) {
        val = applyEdit(val, '${val.text}$ch');
      }
      expect(val.text, '+7 (988) 453-35-56');

      // Посимвольный ввод начиная с 9: 988 -> +7 (988, полный -> +7 (988) 453-35-56
      val = TextEditingValue.empty;
      for (final ch in '988'.split('')) {
        val = applyEdit(val, '${val.text}$ch');
      }
      expect(val.text, '+7 (988');
      for (final ch in '4533556'.split('')) {
        val = applyEdit(val, '${val.text}$ch');
      }
      expect(val.text, '+7 (988) 453-35-56');

      // Вставка целиком из буфера
      expect(
        applyEdit(TextEditingValue.empty, '89884533556').text,
        '+7 (988) 453-35-56',
      );
      expect(
        applyEdit(TextEditingValue.empty, '9884533556').text,
        '+7 (988) 453-35-56',
      );
      expect(
        applyEdit(TextEditingValue.empty, '+79884533556').text,
        '+7 (988) 453-35-56',
      );
      expect(
        applyEdit(TextEditingValue.empty, '79884533556').text,
        '+7 (988) 453-35-56',
      );

      // Одиночный '+' разрешён, затем '+7988...' форматируется корректно
      val = applyEdit(TextEditingValue.empty, '+');
      expect(val.text, '+');
      val = applyEdit(val, '+7');
      expect(val.text, '+7');
      for (final ch in '9884533556'.split('')) {
        val = applyEdit(val, '${val.text}$ch');
      }
      expect(val.text, '+7 (988) 453-35-56');

      // Backspace до пустого поля без застревания
      var steps = 0;
      while (val.text.isNotEmpty && steps < 30) {
        val = applyEdit(val, val.text.substring(0, val.text.length - 1));
        steps++;
      }
      expect(val.text, '');
      expect(steps, lessThan(20));
    });

    test('fixes space before known email domain and allows custom domain emails freely', () {
      expect(
        applyEdit(TextEditingValue.empty, 'ivanov mail.ru').text,
        'ivanov@mail.ru',
      );
      expect(
        applyEdit(TextEditingValue.empty, 'ivanov yandex.ru').text,
        'ivanov@yandex.ru',
      );
      expect(
        applyEdit(TextEditingValue.empty, 'director@teploservis05.ru').text,
        'director@teploservis05.ru',
      );
      expect(
        applyEdit(TextEditingValue.empty, 'user@corp.company.local').text,
        'user@corp.company.local',
      );
      expect(
        applyEdit(TextEditingValue.empty, '7988@my-domain.ru').text,
        '7988@my-domain.ru',
      );

      // Переход из телефонной маски при добавлении '@' снимает скобки и '+'
      final phoneVal = applyEdit(TextEditingValue.empty, '7988');
      expect(phoneVal.text, '+7 (988');
      final switched = applyEdit(phoneVal, '${phoneVal.text}@');
      expect(switched.text, '7988@');
    });
  });

  group('suggestEmailCompletions & validateLoginIdentifier', () {
    test('suggests popular domains before and after @, hides on exact match or custom domain', () {
      expect(suggestEmailCompletions(''), isEmpty);
      expect(suggestEmailCompletions('+7 (988) 453-35-56'), isEmpty);
      expect(suggestEmailCompletions('8988'), isEmpty);

      final forLocal = suggestEmailCompletions('ivanov');
      expect(forLocal.map((s) => s.label), containsAll(['@mail.ru', '@yandex.ru', '@bk.ru']));
      expect(forLocal.first.completedEmail, 'ivanov@mail.ru');

      final afterAt = suggestEmailCompletions('ivanov@');
      expect(afterAt.length, popularLoginEmailDomains.length);

      final filteredYa = suggestEmailCompletions('ivanov@ya');
      expect(
        filteredYa.map((s) => s.completedEmail).toList(),
        ['ivanov@yandex.ru', 'ivanov@ya.ru'],
      );

      final filteredMail = suggestEmailCompletions('ivanov@ma');
      expect(filteredMail.map((s) => s.completedEmail).toList(), ['ivanov@mail.ru']);

      // Полностью введённый популярный или свой корпоративный домен -> подсказки скрыты
      expect(suggestEmailCompletions('ivanov@mail.ru'), isEmpty);
      expect(suggestEmailCompletions('ivanov@teploservis05.ru'), isEmpty);
      expect(suggestEmailCompletions('ivanov@mycorp'), isEmpty);

      // Опечатки без '@' (точка или слитно) -> предлагает исправленный email первым
      expect(
        suggestEmailCompletions('ivanov.mail.ru').first.completedEmail,
        'ivanov@mail.ru',
      );
      expect(
        suggestEmailCompletions('ivanovmail.ru').first.completedEmail,
        'ivanov@mail.ru',
      );
    });

    test('validates phone, standard email, custom domain email, and legacy username', () {
      expect(validateLoginIdentifier(''), isNotNull);
      expect(validateLoginIdentifier('+7 (988) 453-35-56'), isNull);
      expect(validateLoginIdentifier('89884533556'), isNull);
      expect(validateLoginIdentifier('9884533556'), isNull);
      expect(validateLoginIdentifier('+7 (988) 45'), isNotNull);
      expect(validateLoginIdentifier('ivanov@mail.ru'), isNull);
      expect(validateLoginIdentifier('director@teploservis05.ru'), isNull);
      expect(validateLoginIdentifier('info@ук-дом.рф'), isNull);
      expect(validateLoginIdentifier('ivanov@'), isNotNull);
      expect(validateLoginIdentifier('ivanov@nodot'), isNotNull);
      expect(validateLoginIdentifier('legacy_user_12'), isNull);
    });
  });

  testWidgets(
      'LoginScreen formats phone (8988/988 -> +7), completes email via domain chips, and allows custom domain',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = _MemStorage();
    await storage.saveRememberedCredentials(
      username: '89884533556',
      password: 'SecretPassword1',
      rememberMe: true,
    );
    final (serverManager, serverState) = await _buildServer();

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

    final usernameFinder = find.byKey(const Key('login_username_field'));
    TextFormField usernameField() => tester.widget<TextFormField>(usernameFinder);

    // Сохранённый телефон 89884533556 сразу отформатирован в +7 (988) 453-35-56
    expect(usernameField().controller?.text, '+7 (988) 453-35-56');
    expect(find.byKey(const Key('login_email_domain_chips')), findsNothing);

    // Вводим 9884533556 без кода страны -> +7 (988) 453-35-56
    await tester.enterText(usernameFinder, '9884533556');
    await tester.pump();
    expect(usernameField().controller?.text, '+7 (988) 453-35-56');
    expect(find.byKey(const Key('login_email_domain_chips')), findsNothing);

    // Вводим 8988 -> +7 (988
    await tester.enterText(usernameFinder, '8988');
    await tester.pump();
    expect(usernameField().controller?.text, '+7 (988');
    expect(find.byKey(const Key('login_email_domain_chips')), findsNothing);

    // Вводим имя почты 'ivanov' -> появляются чипы @mail.ru, @yandex.ru и т.д.
    await tester.enterText(usernameFinder, 'ivanov');
    await tester.pump();
    expect(find.byKey(const Key('login_email_domain_chips')), findsOneWidget);
    expect(find.byKey(const Key('email_domain_chip_@mail.ru')), findsOneWidget);
    expect(find.byKey(const Key('email_domain_chip_@yandex.ru')), findsOneWidget);

    // Тапаем @yandex.ru -> подставляется ivanov@yandex.ru, чипы скрываются
    await tester.tap(find.byKey(const Key('email_domain_chip_@yandex.ru')));
    await tester.pump();
    expect(usernameField().controller?.text, 'ivanov@yandex.ru');
    expect(find.byKey(const Key('login_email_domain_chips')), findsNothing);

    // Вводим свою корпоративную / доменную почту -> не ломается, чипы скрыты
    await tester.enterText(usernameFinder, 'director@teploservis05.ru');
    await tester.pump();
    expect(usernameField().controller?.text, 'director@teploservis05.ru');
    expect(find.byKey(const Key('login_email_domain_chips')), findsNothing);
  });
}
