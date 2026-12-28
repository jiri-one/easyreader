import 'model.dart';

bool _space(int c) => c == 32 || c == 9 || c == 10 || c == 12 || c == 13;

class Paragraph {
  final _text = StringBuffer();
  final _runs = <TextRun>[];
  Map<int, InlineImage>? _images;
  InlineStyle? _current;
  InlineStyle? _pending;
  var _atStart = true;

  bool get isEmpty => _text.isEmpty;
  int get position => _text.length + (_pending == null ? 0 : 1);

  void _use(InlineStyle style) {
    if (_current == style) return;
    if (_current != null) _runs.add(TextRun(_text.length, _current!));
    _current = style;
  }

  void _flushSpace() {
    if (_pending == null) return;
    _use(_pending!);
    _text.write(' ');
    _pending = null;
  }

  void space(InlineStyle style) {
    if (!_atStart) _pending ??= style;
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
    while (i < source.length && _space(source.codeUnitAt(i))) {
      i++;
    }
    if (i > 0) space(style);
    if (i == source.length) return;
    _flushSpace();
    _use(style);
    _atStart = false;
    var start = i;
    while (i < source.length) {
      final c = source.codeUnitAt(i++);
      if (c > 32 || !_space(c)) continue;
      if (c == 32 && i < source.length && !_space(source.codeUnitAt(i))) {
        continue;
      }
      _text.write(source.substring(start, i - 1));
      while (i < source.length && _space(source.codeUnitAt(i))) {
        i++;
      }
      if (i == source.length) {
        _pending = style;
        return;
      }
      _text.write(' ');
      start = i;
    }
    _text.write(start == 0 ? source : source.substring(start));
  }

  void lineBreak(InlineStyle style) {
    _pending = null;
    _use(style);
    _text.write('\n');
    _atStart = true;
  }

  void cellSeparator() {
    _pending = null;
    _use(const InlineStyle());
    _text.write(' | ');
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
    if (_text.length == 1 && _images != null) {
      return ImageBlock(offset, style, _images![0]!);
    }
    _runs.add(TextRun(_text.length, _current!));
    return TextBlock(
      offset,
      style,
      text: _text.toString(),
      runs: _runs,
      images: _images ?? const {},
      language: language,
    );
  }
}
