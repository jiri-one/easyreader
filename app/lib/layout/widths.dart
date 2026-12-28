import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../epub/model.dart';
import 'page_style.dart';

typedef Face = ({
  String family,
  double size,
  FontWeight weight,
  FontStyle slant,
});

Face face(PageStyle page, InlineStyle style, {bool small = false}) {
  final upright = page.italic == style.italic;
  return (
    family: style.monospace ? 'monospace' : page.family,
    size:
        page.fontSize *
        style.scale *
        (small ? 0.8 : 1) *
        (style.shift == TextShift.none ? 1 : 0.7),
    weight: FontWeight(style.bold ? math.max(page.weight, 700) : page.weight),
    slant: upright ? FontStyle.normal : FontStyle.italic,
  );
}

TextStyle ink(Face font, {double spacing = 0, InlineStyle? style}) {
  return TextStyle(
    color: const Color(0xff000000),
    fontFamily: font.family,
    fontSize: font.size,
    fontWeight: font.weight,
    fontStyle: font.slant,
    wordSpacing: spacing,
    decoration: style == null || !style.underline && !style.strikethrough
        ? null
        : TextDecoration.combine([
            if (style.underline) TextDecoration.underline,
            if (style.strikethrough) TextDecoration.lineThrough,
          ]),
  );
}

class Widths {
  Widths(this.style) : _base = face(style, const InlineStyle());
  final PageStyle style;
  final Face _base;
  final _tables = <Face, Advances>{};
  late final _plain = _table(_base);
  late final space = _plain.advance(' ', 0, 0, 1);
  late final gap = space * style.wordSpacing;

  // Tells apart two fonts that share a family name.
  late final fingerprint = _plain.whole(
    'Příliš žluťoučký kůň. The quick brown fox, 0123456789',
  );

  Advances table(InlineStyle run, {bool small = false}) {
    if (!small && run == const InlineStyle()) return _plain;
    return _table(face(style, run, small: small));
  }

  Advances _table(Face font) {
    final known = _tables[font];
    if (known != null) return known;
    if (_tables.length == 32) {
      _tables.remove(_tables.keys.firstWhere((f) => f != _base));
    }
    return _tables[font] = Advances(font);
  }

  int get bytes => _tables.values.fold(0, (n, table) => n + table.bytes);
}

class Advances {
  Advances(Face font) : _ink = ink(font), _columns = (160 / font.size).floor();

  static const _ligatures = ['', 'ff', 'fi', 'ft', 'fl', 'fí', 'Th'];

  final TextStyle _ink;
  final int _columns;
  // An open hash table: the preceding glyph is the high half of a key.
  var _keys = Uint32List(512);
  var _widths = Float32List(512);
  int _count = 0;
  final _words = <String, double>{};

  int get bytes => _keys.lengthInBytes + _widths.lengthInBytes;

  static int _id(int code) => switch (code) {
    < 32 || >= 0x2100 || 0x85 || 0x200b || 0x2028 || 0x2029 => 0,
    0xa0 => 32,
    _ => code,
  };

  static String _glyph(int id) =>
      id < _ligatures.length ? _ligatures[id] : String.fromCharCode(id);

  int _slot(int key) {
    final mask = _keys.length - 1;
    var i = (key * 0x9e3779b1 >> 15) & mask;
    while (_keys[i] != key && _keys[i] != 0) {
      i = (i + 1) & mask;
    }
    return i;
  }

  void _resize(int length) {
    final keys = _keys;
    final widths = _widths;
    _keys = Uint32List(length);
    _widths = Float32List(length);
    for (var i = 0; i < keys.length; i++) {
      if (keys[i] == 0) continue;
      final slot = _slot(keys[i]);
      _keys[slot] = keys[i];
      _widths[slot] = widths[i];
    }
  }

  int _preceding(String text, int start, int i) {
    if (i == start) return 0;
    final previous = text.codeUnitAt(i - 1);
    // Kerning after a ligature depends on the entire glyph.
    if (i > start + 1) {
      final before = text.codeUnitAt(i - 2);
      if (before == 102) {
        return switch (previous) {
          102 => 1,
          105 => 2,
          116 => 3,
          108 => 4,
          237 => 5,
          _ => _id(previous),
        };
      }
      if (before == 84 && previous == 104) return 6;
    }
    return _id(previous);
  }

  double advance(String text, int start, int i, int end) {
    final code = text.codeUnitAt(i);
    final id = _id(code);
    if (id == 0) return whole(text.substring(i, i + 1));
    final key = _preceding(text, start, i) << 16 | id;
    final slot = _slot(key);
    if (_keys[slot] == key) return _widths[slot];
    _fill(text, start, i, end);
    return _widths[_slot(key)];
  }

  void _fill(String text, int start, int i, int end) {
    if (_count > 20000) {
      _keys = Uint32List(512);
      _widths = Float32List(512);
      _count = 0;
    }
    final pending = <int>[];
    void add(int key) {
      if (_keys[_slot(key)] == key) return;
      if (++_count * 2 > _keys.length) _resize(_keys.length * 2);
      _keys[_slot(key)] = key;
      pending.add(key);
    }

    const hyphen = 45;
    add(hyphen);
    final limit = math.min(end, i + 1024);
    for (; i < limit && pending.length < 48; i++) {
      final code = text.codeUnitAt(i);
      final id = _id(code);
      if (id == 0) continue;
      final left = _preceding(text, start, i);
      add(id);
      add(id << 16 | hyphen);
      if (left != 0) {
        add(left);
        add(left << 16 | id);
      }
    }

    final builder = ParagraphBuilder(ParagraphStyle())..pushStyle(_ink);
    final group = StringBuffer();
    var columns = 0;
    for (final key in pending) {
      final word = _glyph(key >> 16) + _glyph(key & 0xffff);
      if (columns > 0 && columns + word.length > _columns) {
        // Skia loses fractional advances once the pen passes 256 logical pixels.
        builder
          ..addText(group.toString())
          ..addPlaceholder(0, 0, PlaceholderAlignment.middle);
        group.clear();
        columns = 0;
      }
      if (key != pending.first) group.write('\n');
      group
        ..write(word)
        ..write('\u2060');
      columns += word.length;
    }
    builder.addText(group.toString());
    final p = builder.build()
      ..layout(const ParagraphConstraints(width: double.infinity));
    final lines = p.computeLineMetrics();
    p.dispose();
    for (var j = 0; j < pending.length; j++) {
      final key = pending[j];
      final left = key >> 16;
      _widths[_slot(key)] =
          lines[j].width - (left == 0 ? 0 : _widths[_slot(left)]);
    }
  }

  double hyphenAfter(int previous) {
    final pair = _slot(_id(previous) << 16 | 45);
    return _widths[_keys[pair] == 0 ? _slot(45) : pair];
  }

  double whole(String word) {
    final value = _words[word];
    if (value != null) return value;
    final p =
        (ParagraphBuilder(ParagraphStyle())
              ..pushStyle(_ink)
              ..addText('$word\u2060'))
            .build()
          ..layout(const ParagraphConstraints(width: double.infinity));
    final width = p.longestLine;
    p.dispose();
    if (word.length > 64) return width;
    if (_words.length == 128) _words.clear();
    return _words[word] = width;
  }
}
