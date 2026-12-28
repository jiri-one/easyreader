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
    decoration: style == null
        ? null
        : TextDecoration.combine([
            if (style.underline) TextDecoration.underline,
            if (style.strikethrough) TextDecoration.lineThrough,
          ]),
  );
}

class Widths {
  Widths(this.style);
  final PageStyle style;
  final _tables = <Face, Advances>{};

  Advances table(InlineStyle run, {bool small = false}) {
    final font = face(style, run, small: small);
    final known = _tables[font];
    if (known != null) return known;
    if (_tables.length == 6) _tables.remove(_tables.keys.first);
    return _tables[font] = Advances(font);
  }

  int get bytes => _tables.values.fold(0, (n, table) => n + table.bytes);
}

class Advances {
  Advances(Face font) : _ink = ink(font);

  final TextStyle _ink;
  final _ids = Uint8List(0x2100);
  final _chars = <String>['', 'ff'];
  final _widths = Float32List(256 * 256);
  final _words = <String, double>{};

  int get bytes => _widths.lengthInBytes + _ids.lengthInBytes;

  int _id(int code) {
    if (code >= _ids.length ||
        code < 32 ||
        code == 0x85 ||
        code == 0x2028 ||
        code == 0x2029 ||
        code == 0x200b) {
      return 0;
    }
    final id = _ids[code];
    if (id > 0) return id;
    if (_chars.length == 256) return 0;
    final next = _chars.length;
    _chars.add(String.fromCharCode(code));
    return _ids[code] = next;
  }

  int _preceding(String text, int start, int i) {
    if (i == start) return 0;
    final previous = text.codeUnitAt(i - 1);
    // The advance of i in Literata's ffi ligature differs from that in fi.
    if (previous == 102 && i > start + 1 && text.codeUnitAt(i - 2) == 102) {
      return 1;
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

    add(_id(45));
    final limit = math.min(end, i + 1024);
    for (; i < limit && pending.length < 96; i++) {
      final code = text.codeUnitAt(i);
      final id = _id(code);
      if (id == 0) continue;
      final left = _preceding(text, start, i);
      add(id);
      if (left != 0) {
        add(left);
        add(left * 256 + id);
      }
    }

    final words = StringBuffer();
    for (final key in pending) {
      if (words.isNotEmpty) words.write('\n');
      words.write(_chars[key >> 8]);
      words.write(_chars[key & 255]);
      // SkParagraph omits trailing spaces from line metrics.
      words.write('\u2060');
    }
    final p = _layout(words.toString());
    final lines = p.computeLineMetrics();
    p.dispose();
    for (var j = 0; j < pending.length; j++) {
      final key = pending[j];
      final left = key >> 8;
      _widths[key] = lines[j].width - _widths[left];
    }
  }

  double get hyphen => advance('-', 0, 0, 1);

  double whole(String word) {
    final value = _words[word];
    if (value != null) return value;
    final p = _layout('$word\u2060');
    final width = p.longestLine;
    p.dispose();
    if (_words.length == 128) _words.clear();
    return _words[word] = width;
  }

  Paragraph _layout(String text) =>
      (ParagraphBuilder(ParagraphStyle())
            ..pushStyle(_ink)
            ..addText(text))
          .build()
        ..layout(const ParagraphConstraints(width: double.infinity));
}
