import 'model.dart';

bool _space(int c) => c == 32 || c == 9 || c == 10 || c == 12 || c == 13;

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
    final rest = _source.substring(_visible.length);
    return '\n'.allMatches(rest).length +
        (rest.endsWith('\n') ? 0 : 1) -
        (isBlank ? 0 : 1);
  }

  void anchor(String? name, int offset) {
    if (name == null || name.isEmpty || _anchors.containsKey(name)) return;
    _anchors[name] = offset + _text.length;
    if (_pending != null) (_afterSpace ??= []).add(name);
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
    _runs.add(TextRun(_text.length, _current!));
    final last = _runs.indexWhere((run) => run.end >= end);
    _runs
      ..length = last + 1
      ..[last] = TextRun(end, _runs[last].style);
    return TextBlock(
      offset,
      style,
      text: _visible,
      runs: _runs,
      images: _images ?? const {},
      language: language,
    );
  }
}
