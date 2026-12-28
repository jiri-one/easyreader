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

  Advances table(InlineStyle run, {bool small = false}) {
    if (!small && run == const InlineStyle()) return _plain;
    return _table(face(style, run, small: small));
  }

  Advances _table(Face font) {
    final known = _tables[font];
    if (known != null) return known;
    if (_tables.length == 6) {
      _tables.remove(_tables.keys.firstWhere((f) => f != _base));
    }
    return _tables[font] = Advances(font);
  }

  int get bytes => _tables.values.fold(0, (n, table) => n + table.bytes);
}

class Advances {
  Advances(Face font) : _ink = ink(font), _columns = (160 / font.size).floor();

  final TextStyle _ink;
  final int _columns;
  final _ids = Uint8List(0x2100);
  final _chars = <String>['', 'ff', 'fi', 'ft', 'fl', 'fí', 'Th'];
  final _widths = Float32List(256 * 256);
  final _words = <String, double>{};

  int get bytes => _widths.lengthInBytes + _ids.lengthInBytes;

  int _id(int code) {
    if (code >= _ids.length) return 0;
    final id = _ids[code];
    if (id > 0) return id;
    if (code < 32 ||
        code == 0x85 ||
        code == 0x2028 ||
        code == 0x2029 ||
        code == 0x200b) {
      return 0;
    }
    if (_chars.length == 256) return 0;
    final next = _chars.length;
    _chars.add(String.fromCharCode(code));
    return _ids[code] = next;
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
    final left = _preceding(text, start, i);
    final index = left * 256 + id;
    final value = _widths[index];
    if (value != 0) return value;
    _fill(text, start, i, end);
    return _widths[index];
  }

  void _fill(String text, int start, int i, int end) {
    final pending = <int>[];
    void add(int key) {
      if (_widths[key] != 0) return;
      _widths[key] = double.nan;
      pending.add(key);
    }

    final hyphen = _id(45);
    add(hyphen);
    final limit = math.min(end, i + 1024);
    for (; i < limit && pending.length < 48; i++) {
      final code = text.codeUnitAt(i);
      final id = _id(code);
      if (id == 0) continue;
      final left = _preceding(text, start, i);
      add(id);
      add(id * 256 + hyphen);
      if (left != 0) {
        add(left);
        add(left * 256 + id);
      }
    }

    final builder = ParagraphBuilder(ParagraphStyle())..pushStyle(_ink);
    final group = StringBuffer();
    var columns = 0;
    for (final key in pending) {
      final word = _chars[key >> 8] + _chars[key & 255];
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
      final left = key >> 8;
      _widths[key] = lines[j].width - _widths[left];
    }
  }

  double hyphenAfter(int previous) {
    final hyphen = _id(45);
    final pair = _widths[_id(previous) * 256 + hyphen];
    return pair == 0 ? _widths[hyphen] : pair;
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
