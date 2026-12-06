import 'package:flutter/services.dart';

final RegExp _nonDigitRe = RegExp(r'\D+');

/// Извлекает и нормализует цифры российского номера телефона (формат `7XXXXXXXXXX`, до 11 цифр):
/// - ведущая `8` автоматически заменяется на `7` (`89884533556` -> `79884533556`);
/// - ввод без кода страны (например, `9884533556`) автоматически дополняется префиксом `7`.
String extractRussianPhoneDigits(String raw) {
  final rawDigits = raw.replaceAll(_nonDigitRe, '');
  if (rawDigits.isEmpty) return '';

  String normalized;
  if (rawDigits.startsWith('8')) {
    normalized = '7${rawDigits.substring(1)}';
  } else if (rawDigits.startsWith('7')) {
    normalized = rawDigits;
  } else {
    normalized = '7$rawDigits';
  }

  return normalized.length > 11 ? normalized.substring(0, 11) : normalized;
}

/// Форматирует российский номер телефона по маске `+7 (XXX) XXX-XX-XX`
/// без висящих разделителей в конце (чтобы Backspace работал предсказуемо).
String formatRussianPhone(String raw) {
  final digits = extractRussianPhoneDigits(raw);
  if (digits.isEmpty) return '';

  final buf = StringBuffer('+7');
  final rest = digits.substring(1);
  if (rest.isEmpty) return buf.toString();

  final codeLen = rest.length < 3 ? rest.length : 3;
  buf.write(' (${rest.substring(0, codeLen)}');
  if (rest.length <= 3) return buf.toString();

  final p1End = rest.length < 6 ? rest.length : 6;
  buf.write(') ${rest.substring(3, p1End)}');
  if (rest.length <= 6) return buf.toString();

  final p2End = rest.length < 8 ? rest.length : 8;
  buf.write('-${rest.substring(6, p2End)}');
  if (rest.length <= 8) return buf.toString();

  buf.write('-${rest.substring(8)}');
  return buf.toString();
}

/// Валидация российского номера телефона (обязательно 10 цифр после `+7`).
String? validateRussianPhone(String? value) {
  final raw = (value ?? '').trim();
  if (raw.isEmpty) return 'Укажите номер телефона';
  final digits = extractRussianPhoneDigits(raw);
  if (digits.length != 11 || !digits.startsWith('7')) {
    return 'Введите 10 цифр номера после +7 (например, +7 (988) 453-35-56)';
  }
  return null;
}

/// Форматтер ввода российского номера телефона:
/// - `89884533556` -> `+7 (988) 453-35-56`
/// - `9884533556` -> `+7 (988) 453-35-56`
/// - `+79884533556` -> `+7 (988) 453-35-56`
/// - корректно обрабатывает вставку из буфера, ввод с клавиатуры и Backspace (в т.ч. на Web).
class RussianPhoneInputFormatter extends TextInputFormatter {
  const RussianPhoneInputFormatter();

  static int _countDigits(String text) =>
      text.replaceAll(_nonDigitRe, '').length;

  static int _offsetAfterNthDigit(String formatted, int n) {
    if (n <= 0 || formatted.isEmpty) return 0;
    var seen = 0;
    for (var i = 0; i < formatted.length; i++) {
      final code = formatted.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        seen++;
        if (seen == n) {
          return i + 1;
        }
      }
    }
    return formatted.length;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final oldRawDigits = oldValue.text.replaceAll(_nonDigitRe, '');
    var newRawDigits = newValue.text.replaceAll(_nonDigitRe, '');

    final isDeleting = newValue.text.length < oldValue.text.length;

    // Если осталось только "+7" и пользователь нажал Backspace — полностью очищаем поле
    if (isDeleting && newRawDigits.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
        composing: TextRange.empty,
      );
    }

    // Сколько цифр стояло до курсора в новом значении
    final rawExtent = newValue.selection.extentOffset;
    final clampedExtent = rawExtent < 0
        ? newValue.text.length
        : rawExtent.clamp(0, newValue.text.length);
    var digitsBeforeCursor =
        _countDigits(newValue.text.substring(0, clampedExtent));

    // Если пользователь нажал Backspace прямо на разделителе (`)`, `-`, пробел, `(`),
    // удаляем цифру слева от разделителя, чтобы Backspace никогда не "застревал".
    if (isDeleting &&
        newRawDigits == oldRawDigits &&
        newValue.selection.isCollapsed &&
        digitsBeforeCursor > 0) {
      if (newRawDigits.length == 1) {
        return const TextEditingValue(
          text: '',
          selection: TextSelection.collapsed(offset: 0),
          composing: TextRange.empty,
        );
      }
      if (digitsBeforeCursor > 1 && digitsBeforeCursor <= newRawDigits.length) {
        newRawDigits = newRawDigits.substring(0, digitsBeforeCursor - 1) +
            newRawDigits.substring(digitsBeforeCursor);
        digitsBeforeCursor -= 1;
      }
    }

    if (newRawDigits.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
        composing: TextRange.empty,
      );
    }

    final prependedSeven =
        !newRawDigits.startsWith('7') && !newRawDigits.startsWith('8');
    final normalizedDigits = extractRussianPhoneDigits(newRawDigits);
    final formatted = formatRussianPhone(normalizedDigits);

    if (prependedSeven) {
      digitsBeforeCursor += 1;
    }
    if (digitsBeforeCursor > normalizedDigits.length) {
      digitsBeforeCursor = normalizedDigits.length;
    }

    final targetOffset = rawExtent < 0
        ? formatted.length
        : _offsetAfterNthDigit(formatted, digitsBeforeCursor);

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: targetOffset),
      composing: TextRange.empty,
    );
  }
}
