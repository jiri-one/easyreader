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
    if (_source.length == _visible.length) return isBlank ? 1 : 0;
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
    plain(source, 0, style);
  }

  int plain(String source, int from, InlineStyle style, {bool markup = false}) {
    var i = from;
    final n = source.length;
    while (i < n && _space(source.codeUnitAt(i))) {
      i++;
    }
    if (i > from) space(style);
    if (i == n || markup && _special(source.codeUnitAt(i))) return i;
    _flushSpace();
    _use(style);
    _atStart = false;
    var start = i;
    while (i < n) {
      final c = source.codeUnitAt(i++);
      if (c > 60 && c != 0xad) continue;
      if (markup && _special(c)) {
        i--;
        break;
      }
      if (!_space(c)) continue;
      if (c == 32 && i < n) {
        final next = source.codeUnitAt(i);
        if (!_space(next) && (!markup || !_special(next))) continue;
      }
      _text.write(source.substring(start, i - 1));
      while (i < n && _space(source.codeUnitAt(i))) {
        i++;
      }
      if (i == n || markup && _special(source.codeUnitAt(i))) {
        _pending = style;
        return i;
      }
      _text.write(' ');
      start = i;
    }
    _text.write(source.substring(start, i));
    return i;
  }

  bool _special(int code) => code == 60 || code == 38 || code == 0xad;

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
      text: _visible,
      runs: _runs,
      images: _images ?? const {},
      language: language,
    );
  }
}
