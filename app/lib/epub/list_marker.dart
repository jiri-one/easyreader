import 'markup.dart';

class ListMarker {
  ListMarker(String tag, Attributes attributes)
    : _type = attributes['type'] ?? (tag == 'ol' ? '1' : 'disc'),
      _next = int.tryParse(attributes['start'] ?? '') ?? 1;

  final String _type;
  int _next;

  String next(Attributes attributes) {
    final value = int.tryParse(attributes['value'] ?? '') ?? _next;
    _next = value + 1;
    final type = attributes['type'] ?? _type;
    return switch (type) {
      'disc' => '•',
      'circle' => '◦',
      'square' => '▪',
      'a' || 'A' when value > 0 => '${_letters(value, type.codeUnitAt(0))}.',
      'i' || 'I' when value > 0 && value <= 3999 =>
        '${type == 'i' ? _roman(value).toLowerCase() : _roman(value)}.',
      _ => '$value.',
    };
  }

  String _letters(int value, int start) {
    var result = '';
    while (value > 0) {
      value--;
      result = String.fromCharCode(start + value % 26) + result;
      value ~/= 26;
    }
    return result;
  }

  String _roman(int value) {
    const digits = {
      1000: 'M',
      900: 'CM',
      500: 'D',
      400: 'CD',
      100: 'C',
      90: 'XC',
      50: 'L',
      40: 'XL',
      10: 'X',
      9: 'IX',
      5: 'V',
      4: 'IV',
      1: 'I',
    };
    final result = StringBuffer();
    for (final digit in digits.entries) {
      while (value >= digit.key) {
        value -= digit.key;
        result.write(digit.value);
      }
    }
    return result.toString();
  }
}
