/// Фиксированная десятичная арифметика на `BigInt` (масштаб 10⁷) для показаний
/// приборов учёта в кабинете жильца (`/jkh`). Без `double` и без IO-импортов.
library;

enum MeterDeltaErrorCode {
  negativeValue,
  decreased,
}

class MeterDeltaError implements Exception {
  final MeterDeltaErrorCode code;
  final String message;

  const MeterDeltaError(this.code, this.message);

  @override
  String toString() => 'MeterDeltaError(${code.name}): $message';
}

class MeterNumber implements Comparable<MeterNumber> {
  static const int scale = 7;
  static final BigInt scaleFactor = BigInt.from(10000000);
  static final BigInt _halfFactor = BigInt.from(5000000);

  static final MeterNumber zero = MeterNumber._(BigInt.zero);
  static final MeterNumber one = MeterNumber._(scaleFactor);

  final BigInt scaled;

  const MeterNumber._(this.scaled);

  bool get isZero => scaled == BigInt.zero;
  bool get isNegative => scaled.isNegative;
  bool get isPositive => scaled > BigInt.zero;

  static MeterNumber? tryParse(
    String? raw, {
    int maxInt = 15,
    int maxFrac = scale,
  }) {
    if (raw == null) return null;
    try {
      return parse(raw, maxInt: maxInt, maxFrac: maxFrac);
    } on FormatException {
      return null;
    }
  }

  static MeterNumber parse(
    String raw, {
    int maxInt = 15,
    int maxFrac = scale,
  }) {
    var s = raw
        .trim()
        .replaceAll('\u00A0', '')
        .replaceAll('\u202F', '')
        .replaceAll(' ', '')
        .replaceAll(',', '.');

    if (s.isEmpty) {
      throw const FormatException('Пустое значение');
    }

    var negative = false;
    if (s.startsWith('-')) {
      negative = true;
      s = s.substring(1);
    } else if (s.startsWith('+')) {
      s = s.substring(1);
    }

    if (s.isEmpty) {
      throw FormatException('Некорректное число: "$raw"');
    }

    final parts = s.split('.');
    if (parts.length > 2) {
      throw FormatException('Несколько разделителей: "$raw"');
    }

    final rawInt = parts[0];
    final rawFrac = parts.length == 2 ? parts[1] : '';
    if (rawInt.isEmpty && rawFrac.isEmpty) {
      throw FormatException('Некорректное число: "$raw"');
    }

    final digitRe = RegExp(r'^\d*$');
    if (!digitRe.hasMatch(rawInt) || !digitRe.hasMatch(rawFrac)) {
      throw FormatException('Недопустимые символы: "$raw"');
    }

    final normInt = rawInt.replaceFirst(RegExp(r'^0+'), '');
    final intDigits = normInt.isEmpty ? 1 : normInt.length;
    if (intDigits > maxInt) {
      throw FormatException('Целая часть превышает $maxInt разрядов');
    }

    if (rawFrac.length > maxFrac) {
      final significant = rawFrac.replaceFirst(RegExp(r'0+$'), '');
      if (significant.length > maxFrac) {
        throw FormatException('Дробная часть превышает $maxFrac знаков');
      }
    }

    final paddedFrac = rawFrac.length >= scale
        ? rawFrac.substring(0, scale)
        : rawFrac.padRight(scale, '0');

    final intVal = BigInt.parse(normInt.isEmpty ? '0' : normInt);
    final fracVal = BigInt.parse(paddedFrac);
    var total = intVal * scaleFactor + fracVal;
    if (negative && total != BigInt.zero) {
      total = -total;
    }
    return MeterNumber._(total);
  }

  MeterNumber operator +(MeterNumber other) =>
      MeterNumber._(scaled + other.scaled);

  MeterNumber operator -(MeterNumber other) =>
      MeterNumber._(scaled - other.scaled);

  MeterNumber multiply(MeterNumber other) {
    final prod = scaled * other.scaled;
    if (prod == BigInt.zero) return zero;
    final neg = prod.isNegative;
    final absProd = prod.abs();
    final q = absProd ~/ scaleFactor;
    final r = absProd % scaleFactor;
    final rounded = r >= _halfFactor ? q + BigInt.one : q;
    return MeterNumber._(neg ? -rounded : rounded);
  }

  @override
  int compareTo(MeterNumber other) => scaled.compareTo(other.scaled);

  bool operator <(MeterNumber other) => scaled < other.scaled;
  bool operator <=(MeterNumber other) => scaled <= other.scaled;
  bool operator >(MeterNumber other) => scaled > other.scaled;
  bool operator >=(MeterNumber other) => scaled >= other.scaled;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MeterNumber && scaled == other.scaled);

  @override
  int get hashCode => scaled.hashCode;

  String format({bool comma = false, int maxFrac = scale}) {
    var value = scaled;
    if (maxFrac < scale) {
      final cutFactor = BigInt.from(10).pow(scale - maxFrac);
      final halfCut = cutFactor ~/ BigInt.two;
      final neg = value.isNegative;
      final absVal = value.abs();
      final q = absVal ~/ cutFactor;
      final r = absVal % cutFactor;
      final rounded = r >= halfCut ? q + BigInt.one : q;
      value = (neg ? -rounded : rounded) * cutFactor;
    }

    final neg = value.isNegative;
    final absVal = value.abs();
    final intPart = (absVal ~/ scaleFactor).toString();
    var fracPart = (absVal % scaleFactor).toString().padLeft(scale, '0');
    var end = maxFrac;
    while (end > 0 && fracPart[end - 1] == '0') {
      end--;
    }
    fracPart = fracPart.substring(0, end);
    final sign = neg && absVal != BigInt.zero ? '-' : '';
    if (fracPart.isEmpty) return '$sign$intPart';
    return '$sign$intPart${comma ? ',' : '.'}$fracPart';
  }

  String toApiString() => format(comma: false);
  String toDisplayString() => format(comma: true);

  @override
  String toString() => toApiString();

  /// Расчёт расхода (Δ) для жильца: строго без уменьшения и без rollover.
  static MeterNumber? computeResidentDelta({
    MeterNumber? previous,
    required MeterNumber current,
    MeterNumber? coeff,
    bool volumeMode = false,
  }) {
    if (current.isNegative) {
      throw const MeterDeltaError(
        MeterDeltaErrorCode.negativeValue,
        'Показание не может быть отрицательным',
      );
    }
    final k = coeff ?? MeterNumber.one;
    if (volumeMode) return current;
    if (previous == null) return null;
    if (current < previous) {
      throw MeterDeltaError(
        MeterDeltaErrorCode.decreased,
        'Показание (${current.toDisplayString()}) не может быть меньше предыдущего (${previous.toDisplayString()})',
      );
    }
    return (current - previous).multiply(k);
  }
}
