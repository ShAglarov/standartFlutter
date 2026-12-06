import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Контроллер пароля, устойчивый к багу iOS Chrome (`CriOS`) / WebKit в Flutter Web.
///
/// В Flutter Web поле с `obscureText: true` создаёт скрытый `<input type="password">`
/// за пределами экрана (`translate(-9999px, -9999px)`). В Chrome на iOS (iPhone 16/17,
/// iOS 18/26) менеджер паролей и защита WebKit перехватывают фокус у off-screen
/// `<input type="password">`, из-за чего экранная клавиатура не открывается.
///
/// Решение для Web (`maskInTextSpan == true`):
/// - `TextFormField` использует `obscureText: false` (обычный `<input type="text">`
///   с отключёнными автозаполнением/автокоррекцией/подсказками — клавиатура на iOS
///   открывается стабильно);
/// - символы пароля маскируются точками `•` прямо при отрисовке Canvas в `buildTextSpan`,
///   а реальное значение хранится в `text` без изменений;
/// - переключение «глазка» вызывает только `notifyListeners()` без `setState()` формы
///   и без пересоздания DOM `<input>`, поэтому клавиатура не закрывается.
///
/// На нативных платформах (`!kIsWeb`) контроллер ничего не подменяет и работает
/// в паре со стандартным нативным `obscureText`.
class WebSafePasswordController extends TextEditingController {
  WebSafePasswordController({
    super.text,
    bool obscured = true,
    this.maskInTextSpan = kIsWeb,
  }) : _obscured = obscured;

  final bool maskInTextSpan;
  bool _obscured;

  bool get obscured => _obscured;

  set obscured(bool value) {
    if (_obscured == value) return;
    _obscured = value;
    notifyListeners();
  }

  void toggleObscured() {
    obscured = !_obscured;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (!maskInTextSpan || !_obscured || value.text.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    // Длина строки из `•` (UTF-16 length = 1) строго совпадает с `value.text.length`,
    // поэтому позиция курсора и выделение всегда остаются валидными.
    return TextSpan(
      style: style,
      text: '•' * value.text.length,
    );
  }
}
