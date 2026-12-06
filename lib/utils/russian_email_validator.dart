/// Строгий валидатор российской электронной почты для регистрации жильцов.
///
/// Полностью синхронизирован с серверным `validate_russian_email` в
/// `teploservice-backend/app/utils/validators.py`:
/// - разрешены ТОЛЬКО российские почтовые провайдеры и домены `.ru`, `.рф`, `.su`, `.рус`;
/// - зарубежные сервисы (`gmail.com`, `hotmail.*`, `outlook.*`, `icloud.com`,
///   `yahoo.*`, `proton.me`, `live.*`, `yandex.com` и др.) жёстко блокируются.
class RussianEmailValidator {
  RussianEmailValidator._();

  static final RegExp _basicEmailRe = RegExp(
    r'^[a-zA-Z0-9а-яА-ЯёЁ._%+\-]+@'
    r'(?:[a-zA-Z0-9а-яА-ЯёЁ](?:[a-zA-Z0-9а-яА-ЯёЁ\-]{0,61}[a-zA-Z0-9а-яА-ЯёЁ])?\.)+'
    r'(?:[a-zA-Zа-яА-ЯёЁ]{2,24}|xn--[a-zA-Z0-9\-]{2,59})$',
  );

  /// Известные российские почтовые провайдеры.
  static const Set<String> allowedRussianDomains = {
    // Mail.ru / VK
    'mail.ru',
    'inbox.ru',
    'list.ru',
    'bk.ru',
    'internet.ru',
    'xmail.ru',
    'vk.com',
    'vk.ru',
    'xmail.vk.com',
    // Яндекс (строго российские домены — yandex.com запрещён)
    'yandex.ru',
    'ya.ru',
    'narod.ru',
    // Рамблер
    'rambler.ru',
    'lenta.ru',
    'autorambler.ru',
    'myrambler.ru',
    'ro.ru',
    // Прочие российские провайдеры
    'pochta.ru',
    'ngs.ru',
    'e1.ru',
    'km.ru',
    'qip.ru',
    'sber.ru',
    'gazprom.ru',
    'rostel.ru',
    'rt.ru',
    'mts.ru',
    'beeline.ru',
    'megafon.ru',
    'tele2.ru',
  };

  /// Зарубежные почтовые домены, жёстко запрещённые даже при наличии `.ru`-версии.
  static const Set<String> blockedForeignDomains = {
    'gmail.com',
    'gmail.ru',
    'googlemail.com',
    'googlemail.ru',
    'hotmail.com',
    'hotmail.ru',
    'hotmail.co.uk',
    'hotmail.fr',
    'hotmail.de',
    'outlook.com',
    'outlook.ru',
    'live.com',
    'live.ru',
    'msn.com',
    'msn.ru',
    'icloud.com',
    'icloud.ru',
    'me.com',
    'mac.com',
    'yahoo.com',
    'yahoo.ru',
    'ymail.com',
    'rocketmail.com',
    'proton.me',
    'proton.ru',
    'protonmail.com',
    'protonmail.ru',
    'protonmail.ch',
    'pm.me',
    'aol.com',
    'aol.ru',
    'zoho.com',
    'zoho.ru',
    'zohomail.com',
    'gmx.com',
    'gmx.de',
    'gmx.net',
    'gmx.ru',
    'mail.com',
    'tutanota.com',
    'tuta.io',
    'tuta.com',
    'fastmail.com',
    'yandex.com',
    'ukr.net',
    'i.ua',
    'meta.ua',
    'qq.com',
    '163.com',
    '126.com',
    'sina.com',
    'naver.com',
    'hey.com',
    'rediffmail.com',
    'web.de',
    'orange.fr',
    'libero.it',
  };

  /// Базовые имена зарубежных провайдеров (блокируются на любых TLD, напр. `hotmail.it`).
  static const Set<String> _blockedForeignBrands = {
    'gmail',
    'googlemail',
    'hotmail',
    'outlook',
    'icloud',
    'yahoo',
    'ymail',
    'proton',
    'protonmail',
    'tutanota',
    'fastmail',
    'zohomail',
    'aol',
    'msn',
  };

  static const Set<String> _allowedRussianTlds = {
    'ru',
    'рф',
    'su',
    'рус',
    'xn--p1ai',
    'xn--p1acf',
  };

  static String normalize(String? raw) => (raw ?? '').trim().toLowerCase();

  static bool isRussianEmail(String? raw) => validate(raw) == null;

  /// Возвращает `null`, если почта валидна и принадлежит российскому провайдеру,
  /// иначе — понятный текст ошибки на русском.
  static String? validate(String? value) {
    final cleaned = normalize(value);
    if (cleaned.isEmpty) {
      return 'Укажите электронную почту российского провайдера';
    }
    if (cleaned.length > 254 || !_basicEmailRe.hasMatch(cleaned)) {
      return 'Некорректный формат электронной почты';
    }
    final atIdx = cleaned.lastIndexOf('@');
    if (atIdx <= 0 || atIdx >= cleaned.length - 1) {
      return 'Некорректный формат электронной почты';
    }
    final local = cleaned.substring(0, atIdx);
    final domain = cleaned.substring(atIdx + 1);

    if (local.length > 64 ||
        local.startsWith('.') ||
        local.endsWith('.') ||
        local.contains('..')) {
      return 'Некорректное имя почтового ящика';
    }
    if (domain.startsWith('.') ||
        domain.endsWith('.') ||
        domain.contains('..') ||
        !domain.contains('.')) {
      return 'Некорректный домен электронной почты';
    }

    final parts = domain.split('.');
    final baseDomain = parts.length >= 2
        ? '${parts[parts.length - 2]}.${parts.last}'
        : domain;
    final tld = parts.last;
    final hasBlockedBrandInLabels = parts.length >= 2 &&
        parts.take(parts.length - 1).any(_blockedForeignBrands.contains);

    if (blockedForeignDomains.contains(domain) ||
        blockedForeignDomains.contains(baseDomain) ||
        hasBlockedBrandInLabels) {
      return 'Зарубежная почта ($domain) запрещена. '
          'Используйте российский сервис: mail.ru, yandex.ru, bk.ru, list.ru, inbox.ru, rambler.ru, vk.ru и др.';
    }

    if (allowedRussianDomains.contains(domain) ||
        allowedRussianDomains.contains(baseDomain)) {
      return null;
    }

    if (_allowedRussianTlds.contains(tld)) {
      return null;
    }

    return 'Разрешена регистрация только с российской почтой (.ru, .рф, mail.ru, yandex.ru, rambler.ru, vk.ru и др.). '
        'Домен «$domain» не поддерживается.';
  }
}
