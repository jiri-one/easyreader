import 'dart:typed_data';

import 'encoding.dart';
import 'model.dart';

bool _space(int c) => c == 32 || c == 9 || c == 10 || c == 12 || c == 13;

const _nbsp = 0xa0;
bool _odd(int c) => c == _nbsp || c == 9 || c >= 0x2000 && c <= 0x2005;
bool _blank(int c) => c == 32 || _odd(c);

/// Saved positions need the length of the text, so extra blanks lose only
/// their width.
String _spaced(String text) {
  final n = text.length;
  var i = 0;
  while (i < n && !_odd(text.codeUnitAt(i))) {
    i++;
  }
  if (i == n) return text;
  final codes = Uint16List.fromList(text.codeUnits);
  // Some books have a non-breaking space between all words.
  final binds =
      codes.where((c) => c == _nbsp).length <=
      codes.where((c) => c == 32).length;
  for (; i < n; i++) {
    if (!_blank(codes[i])) continue;
    var start = i;
    while (start > 0 && _blank(codes[start - 1])) {
      start--;
    }
    while (i + 1 < n && _blank(codes[i + 1])) {
      i++;
    }
    final indents = start == 0 || codes[start - 1] == 10;
    if (indents || start == i && codes[i] == _nbsp && binds) continue;
    codes.fillRange(start, i, 0x200b);
    codes[i] = 32;
  }
  return String.fromCharCodes(codes);
}

class Paragraph {
  Paragraph(this._anchors);

  final Map<String, int> _anchors;
  List<String>? _afterSpace;
  final _text = StringBuffer();
  final _runs = <TextRun>[];
  Map<int, InlineImage>? _images;
  InlineStyle? _current;
  InlineStyle? _pending;
  var _atStart = true;

  // Read only after the last text.
  late final _source = _text.toString();
  late final _visible = _source.trimRight();

  bool get isEmpty => _text.isEmpty;
  bool get isBlank => _visible.isEmpty;
  bool get _isImage => _text.length == 1 && _images != null;

  /// Includes the empty lines, which are not a part of the block.
  int get length => _isImage ? 1 : _text.length + 1;

  int get blankLines {
    if (_source.length == _visible.length) return isBlank ? 1 : 0;
    final rest = _source.substring(_visible.length);
    return '\n'.allMatches(rest).length +
        (rest.endsWith('\n') ? 0 : 1) -
        (isBlank ? 0 : 1);
  }

  /// Only the first of equal anchors counts.
  bool anchor(String name, int offset) {
    if (name.isEmpty || _anchors.containsKey(name)) return false;
    _anchors[name] = offset + _text.length;
    if (_pending != null) (_afterSpace ??= []).add(name);
    return true;
  }

  void _use(InlineStyle style) {
    if (_current == style) return;
    if (_current != null) _runs.add(TextRun(_text.length, _current!));
    _current = style;
  }

  void _flushSpace() {
    if (_pending == null) return;
    _use(_pending!);
    _text.write(' ');
    if (_afterSpace != null) {
      for (final name in _afterSpace!) {
        _anchors[name] = _anchors[name]! + 1;
      }
      _afterSpace = null;
    }
    _pending = null;
  }

  void space(InlineStyle style) {
    if (!_atStart) _pending ??= style;
  }

  int writeUtf8(Uint8List bytes, int from, InlineStyle style) {
    var i = from;
    final n = bytes.length;
    while (i < n && _space(bytes[i])) {
      i++;
    }
    if (i > from) space(style);
    // The scanner keeps a separate copy of the markup.
    var end = from;
    while (i < n) {
      final c = bytes[i++];
      if (c == 60 || c == 38 || c == 0xc2 && i < n && bytes[i] == 0xad) {
        i--;
        break;
      }
      if (c <= 32 && _space(c)) {
        while (i < n && _space(bytes[i])) {
          i++;
        }
        bytes[end++] = 32;
      } else {
        bytes[end++] = c;
      }
    }
    final trailing = end > from && bytes[end - 1] == 32;
    if (trailing) end--;
    if (end > from) {
      _flushSpace();
      _use(style);
      _atStart = false;
      _text.write(decodeUtf8Span(bytes, from, end));
    }
    if (trailing) space(style);
    return i;
  }

  void text(String source, InlineStyle style, {bool pre = false}) {
    if (source.contains('\u00ad')) source = source.replaceAll('\u00ad', '');
    if (source.isEmpty) return;
    if (pre) {
      _flushSpace();
      _use(style);
      _text.write(source.replaceAll('\r\n', '\n').replaceAll('\r', '\n'));
      _atStart = source.endsWith('\n') || source.endsWith('\r');
      return;
    }
    var i = 0;
    final n = source.length;
    while (i < n && _space(source.codeUnitAt(i))) {
      i++;
    }
    if (i > 0) space(style);
    if (i == n) return;
    _flushSpace();
    _use(style);
    _atStart = false;
    var start = i;
    while (i < n) {
      final c = source.codeUnitAt(i++);
      if (c > 32 || !_space(c)) continue;
      if (c == 32 && i < n) {
        final next = source.codeUnitAt(i);
        if (!_space(next)) continue;
      }
      _text.write(source.substring(start, i - 1));
      while (i < n && _space(source.codeUnitAt(i))) {
        i++;
      }
      if (i == n) {
        _pending = style;
        return;
      }
      _text.write(' ');
      start = i;
    }
    _text.write(source.substring(start));
  }

  void separator(String value, InlineStyle style) {
    _afterSpace = null;
    _pending = null;
    _use(style);
    _text.write(value);
    _atStart = true;
  }

  void image(InlineImage image, InlineStyle style) {
    _flushSpace();
    _use(style);
    (_images ??= {})[_text.length] = image;
    _text.write('\ufffc');
    _atStart = false;
  }

  Block finish(int offset, BlockStyle style, String? language) {
    if (_isImage) {
      return ImageBlock(offset, style, _images![0]!, link: _current!.link);
    }
    final end = _visible.length;
    var last = _current!;
    while (_runs.isNotEmpty && _runs.last.end >= end) {
      last = _runs.removeLast().style;
    }
    _runs.add(TextRun(end, last));
    return TextBlock(
      offset,
      style,
      text: style.preformatted ? _visible : _spaced(_visible),
      runs: _runs,
      images: _images ?? const {},
      language: language,
    );
  }
}
