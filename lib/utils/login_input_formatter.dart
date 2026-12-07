import 'package:flutter/services.dart';
import 'russian_email_validator.dart';
import 'russian_phone_formatter.dart';

/// Тип вводимого идентификатора в поле входа («Email или телефон»).
enum LoginInputKind {
  empty,
  phone,
  emailOrUsername,
}

/// Популярные российские почтовые домены для быстрой подстановки в 1 тап.
/// При этом пользователь всегда может ввести свой корпоративный или иной домен вручную.
const List<String> popularLoginEmailDomains = <String>[
  'mail.ru',
  'yandex.ru',
  'bk.ru',
  'inbox.ru',
  'list.ru',
  'rambler.ru',
  'vk.ru',
  'ya.ru',
];

/// Домены, перед которыми точка без `@` (например `ivanov.mail.ru`) почти наверняка
/// является опечаткой вместо `@` (`ivanov@mail.ru`). Короткий `ya.ru` исключён,
/// чтобы не срабатывать на обычные слова.
const List<String> _dotTypoDomains = <String>[
  'mail.ru',
  'yandex.ru',
  'bk.ru',
  'inbox.ru',
  'list.ru',
  'rambler.ru',
  'vk.ru',
];

/// Длинные однозначные домены, которые при слитном вводе (`ivanovmail.ru`)
/// предлагаем исправить в 1 тап (`ivanov@mail.ru`).
const List<String> _concatTypoDomains = <String>[
  'mail.ru',
  'yandex.ru',
  'inbox.ru',
  'list.ru',
  'rambler.ru',
];

final RegExp _phoneCharsOnlyRe = RegExp(r'^[\d+\s()\-]+$');
final RegExp _hasDigitRe = RegExp(r'\d');
final RegExp _localPartCharsRe = RegExp(r'^[a-zA-Z0-9а-яА-ЯёЁ._%+\-]+$');
final RegExp _spaceBeforeDomainRe = RegExp(
  r'^([a-zA-Z0-9а-яА-ЯёЁ._%+\-]+)\s+([a-zA-Z0-9а-яА-ЯёЁ.\-]+\.[a-zA-Zа-яА-ЯёЁ]{2,24})$',
);
final RegExp _basicLoginEmailRe = RegExp(
  r'^[a-zA-Z0-9а-яА-ЯёЁ._%+\-]+@'
  r'(?:[a-zA-Z0-9а-яА-ЯёЁ](?:[a-zA-Z0-9а-яА-ЯёЁ\-]{0,61}[a-zA-Z0-9а-яА-ЯёЁ])?\.)+'
  r'(?:[a-zA-Zа-яА-ЯёЁ]{2,24}|xn--[a-zA-Z0-9\-]{2,59})$',
);

/// Вариант быстрой подстановки домена почты.
class EmailDomainSuggestion {
  /// Текст на чипе (например `@mail.ru` или `ivanov@mail.ru` при опечатке).
  final String label;

  /// Итоговое значение, подставляемое в поле ввода.
  final String completedEmail;

  const EmailDomainSuggestion({
    required this.label,
    required this.completedEmail,
  });
}

/// Определяет, вводит ли пользователь номер телефона или email/логин.
///
/// Телефоном считается ввод, содержащий только цифры и телефонные разделители
/// (`+`, пробелы, `(`, `)`, `-`), при наличии хотя бы одной цифры или одиночного `+`.
/// Любая буква, `@`, точка или `_` немедленно переключает поле в режим email/логина.
LoginInputKind detectLoginInputKind(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return LoginInputKind.empty;
  if (_phoneCharsOnlyRe.hasMatch(trimmed) &&
      (trimmed == '+' || _hasDigitRe.hasMatch(trimmed))) {
    return LoginInputKind.phone;
  }
  return LoginInputKind.emailOrUsername;
}

/// Форматирует начальное (например сохранённое) значение логина для отображения.
String formatLoginInitialValue(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (detectLoginInputKind(trimmed) == LoginInputKind.phone) {
    return formatRussianPhone(trimmed);
  }
  return trimmed;
}

/// Нормализует введённый логин перед отправкой на `/residents/login`.
String normalizeLoginForSubmit(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';

  // Исправляем пробел вместо `@` перед доменом (`ivanov mail.ru` -> `ivanov@mail.ru`).
  final spaceFixed = _fixSpaceBeforeDomain(trimmed);
  if (spaceFixed != null) {
    return spaceFixed.toLowerCase();
  }

  if (detectLoginInputKind(trimmed) == LoginInputKind.phone) {
    return formatRussianPhone(trimmed);
  }
  if (trimmed.contains('@')) {
    return trimmed.toLowerCase();
  }
  return trimmed;
}

/// Валидация поля входа («Email или телефон»).
///
/// Разрешает:
/// - полный российский номер телефона (`+7 (XXX) XXX-XX-XX`, `8988...`, `988...`);
/// - любой синтаксически корректный email (включая корпоративные и доменные почты);
/// - буквенно-цифровой логин (username) без `@` для обратной совместимости.
String? validateLoginIdentifier(String? value) {
  final raw = (value ?? '').trim();
  if (raw.isEmpty) {
    return 'Введите email или номер телефона';
  }

  if (detectLoginInputKind(raw) == LoginInputKind.phone) {
    return validateRussianPhone(raw);
  }

  if (raw.contains('@')) {
    if (raw.contains(' ') ||
        raw.length > 254 ||
        raw.contains('..') ||
        !_basicLoginEmailRe.hasMatch(raw)) {
      return 'Введите корректный email (например, ivanov@mail.ru)';
    }
  }

  return null;
}

String? _fixSpaceBeforeDomain(String text) {
  if (text.contains('@')) return null;
  final match = _spaceBeforeDomainRe.firstMatch(text);
  if (match == null) return null;
  final local = match.group(1)!;
  final domain = match.group(2)!.toLowerCase();
  final isKnownDomain = popularLoginEmailDomains.contains(domain) ||
      RussianEmailValidator.allowedRussianDomains.contains(domain);
  if (!isKnownDomain) return null;
  return '$local@$domain';
}

/// Формирует список быстрых подсказок почтовых доменов для текущего текста поля.
///
/// - При пустом поле или вводе телефона (когда [allowPhoneMode] == true) возвращает `[]`.
/// - При вводе имени до `@` (`ivanov`) предлагает `@mail.ru`, `@yandex.ru` и др.
/// - При вводе после `@` (`ivanov@ya`) фильтрует домены по префиксу (`@yandex.ru`, `@ya.ru`).
/// - При полном совпадении (`ivanov@mail.ru`) или вводе собственного домена (`ivanov@corp.ru`)
///   подсказки автоматически скрываются, не мешая вводу доменной почты.
List<EmailDomainSuggestion> suggestEmailCompletions(
  String rawInput, {
  bool allowPhoneMode = true,
  List<String> domains = popularLoginEmailDomains,
}) {
  final trimmed = rawInput.trim();
  if (trimmed.isEmpty) return const [];
  if (allowPhoneMode && detectLoginInputKind(trimmed) == LoginInputKind.phone) {
    return const [];
  }
  if (trimmed.contains(' ')) return const [];

  final atIdx = trimmed.indexOf('@');
  if (atIdx >= 0) {
    final local = trimmed.substring(0, atIdx);
    final domainPart = trimmed.substring(atIdx + 1);
    if (local.isEmpty || domainPart.contains('@')) return const [];

    final domainLower = domainPart.toLowerCase();
    // Если домен уже совпадает целиком — подсказки больше не нужны.
    if (domains.contains(domainLower)) return const [];

    final matches = domains
        .where((d) => d.startsWith(domainLower))
        .map(
          (d) => EmailDomainSuggestion(
            label: '@$d',
            completedEmail: '$local@$d',
          ),
        )
        .toList(growable: false);
    return matches;
  }

  // Без `@`: проверяем, не написал ли пользователь `ivanov.mail.ru` (точка вместо `@`)
  // или `ivanovmail.ru` (слитно без `@`).
  final lower = trimmed.toLowerCase();
  for (final d in _dotTypoDomains) {
    final suffix = '.$d';
    if (lower.endsWith(suffix) && trimmed.length > suffix.length) {
      final prefix = trimmed.substring(0, trimmed.length - suffix.length);
      if (_localPartCharsRe.hasMatch(prefix) &&
          !prefix.startsWith('.') &&
          !prefix.endsWith('.')) {
        return <EmailDomainSuggestion>[
          EmailDomainSuggestion(
            label: '$prefix@$d',
            completedEmail: '$prefix@$d',
          ),
        ];
      }
    }
  }
  for (final d in _concatTypoDomains) {
    if (lower.endsWith(d) && trimmed.length > d.length) {
      final prefix = trimmed.substring(0, trimmed.length - d.length);
      if (_localPartCharsRe.hasMatch(prefix) &&
          !prefix.startsWith('.') &&
          !prefix.endsWith('.')) {
        return <EmailDomainSuggestion>[
          EmailDomainSuggestion(
            label: '$prefix@$d',
            completedEmail: '$prefix@$d',
          ),
          ...domains
              .where((other) => other != d)
              .map(
                (other) => EmailDomainSuggestion(
                  label: '@$other',
                  completedEmail: '$trimmed@$other',
                ),
              ),
        ];
      }
    }
  }

  if (!_localPartCharsRe.hasMatch(trimmed) ||
      trimmed.startsWith('.') ||
      trimmed.endsWith('.')) {
    return const [];
  }

  return domains
      .map(
        (d) => EmailDomainSuggestion(
          label: '@$d',
          completedEmail: '$trimmed@$d',
        ),
      )
      .toList(growable: false);
}

/// Умный форматтер для объединённого поля «Email или телефон»:
/// - телефон (`8988...`, `988...`, `7988...`, `+7988...`) на лету форматируется
///   в `+7 (XXX) XXX-XX-XX` с корректным Backspace и курсором;
/// - пробел перед известным почтовым доменом (`ivanov mail.ru`, `ivanov yandex.ru`)
///   автоматически исправляется на `@` (`ivanov@mail.ru`, `ivanov@yandex.ru`);
/// - при переходе от цифр с телефонной маской к email (`+7 (988` + `@` или буква)
///   аккуратно снимает декоративную маску, не мешая вводить email с цифр или свой домен.
class SmartLoginInputFormatter extends TextInputFormatter {
  const SmartLoginInputFormatter();

  static const _phoneFormatter = RussianPhoneInputFormatter();
  static final RegExp _phoneMaskDecorRe = RegExp(r'[+\s()\-]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final newText = newValue.text;
    if (newText.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
        composing: TextRange.empty,
      );
    }

    final isDeleting = newText.length < oldValue.text.length;

    // Одиночный '+' разрешаем ввести вручную перед '7988...'
    if (newText == '+' && !isDeleting) {
      return const TextEditingValue(
        text: '+',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange.empty,
      );
    }

    // Режим телефона: цифры и телефонные разделители без букв/@/точек
    if (detectLoginInputKind(newText) == LoginInputKind.phone) {
      return _phoneFormatter.formatEditUpdate(oldValue, newValue);
    }

    // Если поле только что было в телефонной маске (`+7 (988`), а пользователь
    // добавил букву или `@` (например начал вводить email `7988@domen.ru`),
    // снимаем декоративные символы маски `+ ( ) - ` из старой части.
    if (detectLoginInputKind(oldValue.text) == LoginInputKind.phone &&
        oldValue.text.startsWith('+7') &&
        newText.startsWith('+7')) {
      final cleaned = newText.replaceAll(_phoneMaskDecorRe, '');
      if (cleaned.isNotEmpty) {
        return TextEditingValue(
          text: cleaned,
          selection: TextSelection.collapsed(offset: cleaned.length),
          composing: TextRange.empty,
        );
      }
    }

    // Пробел перед известным почтовым доменом (`ivanov mail.ru` -> `ivanov@mail.ru`)
    final spaceFixed = _fixSpaceBeforeDomain(newText.trim());
    if (spaceFixed != null) {
      return TextEditingValue(
        text: spaceFixed,
        selection: TextSelection.collapsed(offset: spaceFixed.length),
        composing: TextRange.empty,
      );
    }

    return newValue;
  }
}
