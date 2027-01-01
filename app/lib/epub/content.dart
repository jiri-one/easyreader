import 'dart:math';
import 'dart:typed_data';

import 'css.dart';
import 'encoding.dart';
import 'format.dart';
import 'list_marker.dart';
import 'markup.dart';
import 'model.dart';
import 'package.dart';
import 'paragraph.dart';

final _styleTag = RegExp(r'<(?:link|style)\b', caseSensitive: false);

const _svgMetadata = {'defs', 'title', 'desc', 'metadata', 'style'};
const _noteTypes = {'footnote', 'endnote', 'note', 'rearnote'};
const _paragraphs = {'p', 'dt', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};

const _skip = {
  'head',
  'script',
  'style',
  'title',
  'noscript',
  'template',
  'form',
  'input',
  'select',
  'option',
  'textarea',
  'button',
  'audio',
  'video',
  'canvas',
  'iframe',
  'object',
  'embed',
  'rp',
};

class _Frame extends Element {
  _Frame(super.tag, super.attributes, super.parent);
  late final Format format;
  _Frame? lastChild;

  // Only for a block that can hold more paragraphs or is marked as a note.
  int? start;
  String? marker;
  List<(String, bool)>? anchors;
}

class ChapterReader {
  ChapterReader(this.book, this.path, this._sheets);

  final EpubPackage book;
  final String path;
  final Map<String, StyleSheet> _sheets;
  final _css = Cascade();
  final _formatter = Formatter();
  final _blocks = <Block>[];
  final _anchors = <String, int>{};
  final _parts = <String, Part>{};
  final _frames = <_Frame>[];
  final _lists = <ListMarker>[];
  late final _rows = <int>[];
  late var _paragraph = Paragraph(_anchors);
  var _remainingLinks = 0;
  var _hasRawText = false;
  var _skipDepth = 0;
  var _cells = -1;
  var _top = 0.0;
  var _break = false;
  var _blank = 0;
  String? _marker;
  var _svg = false;
  var _svgSkip = 0;
  InlineImage? _svgImage;

  // Counts dropped empty lines too: saved positions rely on it.
  var _offset = 0;
  Format get _current => _frames.isEmpty ? const Format() : _frames.last.format;

  Chapter read() {
    final bytes = book.zip.read(path);
    final text = decodeIfMarked(bytes);
    if (text != null) return _read(text);
    // Markup offsets stay in bytes until we decode the text.
    return _read(String.fromCharCodes(bytes), bytes);
  }

  Chapter _read(String source, [Uint8List? bytes]) {
    final end = source.indexOf('</head>');
    if (end >= 0 || _styleTag.hasMatch(source)) {
      final limit = end < 0 ? source.length : end;
      _loadStyles(
        bytes == null
            ? source.substring(0, limit)
            : decodeUtf8Span(bytes, 0, limit),
      );
    }
    final result = _parse(source, bytes);
    if (result == null) {
      return ChapterReader(book, path, _sheets)._read(book.document(path));
    }
    // Styles below the head can also change the text above them.
    if (end >= 0 &&
        (_remainingLinks != 0 || _hasRawText) &&
        _styleTag.allMatches(source, end).isNotEmpty) {
      final full = bytes == null ? source : book.document(path);
      final reader = ChapterReader(book, path, _sheets);
      reader._loadStyles(full);
      return reader._parse(full, null)!;
    }
    return result;
  }

  Chapter? _parse(String source, Uint8List? bytes) {
    final complete = scanMarkup(
      source,
      html: true,
      open: _open,
      close: _close,
      text: _text,
      bytes: bytes,
      readText: bytes == null ? null : (_, start) => _readText(bytes, start),
    );
    if (!complete) return null;
    _flush();
    return Chapter(blocks: _blocks, anchors: _anchors, parts: _parts);
  }

  void _loadStyles(String head) {
    var style = false;
    scanMarkup(
      head,
      html: true,
      open: (tag, attrs) {
        style = tag == 'style';
        if (tag != 'link') return;
        _remainingLinks++;
        final href = attrs['href'];
        if (href == null ||
            (attrs['rel']?.toLowerCase() != 'stylesheet' &&
                attrs['type'] != 'text/css')) {
          return;
        }
        final sheet = book.zip.resolve(path, href);
        if (sheet == null) return;
        try {
          _css.sheets.add(
            _sheets.putIfAbsent(sheet, () => StyleSheet(book.document(sheet))),
          );
        } on Exception {
          return;
        }
      },
      text: (s) {
        if (style) _css.sheets.add(StyleSheet(s));
      },
      close: (tag) {
        if (tag == 'style') style = false;
      },
    );
  }

  void _anchor(Attributes attrs) {
    if (attrs.isEmpty) return;
    final id = attrs['id'] ?? attrs['xml:id'];
    final name = attrs['name'];
    if (id == null && name == null) return;
    final holder = _frames.lastIndexWhere((frame) => frame.start != null);
    final own = holder == _frames.length - 1;
    for (final anchor in [?id, ?name]) {
      final added = _paragraph.anchor(anchor, _offset);
      if (!added || _skipDepth > 0 || holder < 0) continue;
      (_frames[holder].anchors ??= []).add((anchor, own));
    }
  }

  void _open(String tag, Attributes attrs) {
    if (tag == 'link') _remainingLinks--;
    if (tag == 'style' || tag == 'script') _hasRawText = true;
    if (_skipDepth > 0) {
      _anchor(attrs);
      if (_svg && _svgSkip == 0) {
        if (_svgMetadata.contains(tag)) {
          _svgSkip = _skipDepth;
        } else if (tag == 'image' && _svgImage == null) {
          _svgImage = _image(attrs, const {});
        } else if (tag != 'g') {
          _svg = false;
        }
      }
      _skipDepth++;
      return;
    }
    final parent = _frames.lastOrNull;
    final cacheable =
        attrs.isEmpty || attrs.length == 1 && attrs.containsKey('class');
    var frame = cacheable ? parent?.lastChild : null;
    Map<String, String> css = const {};
    if (frame == null ||
        frame.tag != tag ||
        frame.attributes['class'] != attrs['class']) {
      frame = _Frame(tag, attrs, parent);
      css = _css.match(frame);
      final hidden =
          _skip.contains(tag) ||
          attrs.containsKey('hidden') ||
          css['display'] == 'none' ||
          css['visibility'] == 'hidden';
      final note = tag == 'aside' && hasType(attrs, _noteTypes);
      if (hidden && !note || tag == 'svg') {
        _svg = !hidden;
        _skipDepth = 1;
        _anchor(attrs);
        return;
      }
      final href = tag == 'a' ? attrs['href'] ?? attrs['xlink:href'] : null;
      final link = href == null ? null : book.target(path, href.trim());
      frame.format = _formatter.resolve(frame, _current, css, link);
      if (cacheable) parent?.lastChild = frame;
    }
    final format = frame.format;
    if (format.isBlock) {
      if (_cells < 0) {
        _flush();
        _top = max(_top, format.block.top);
        _break |= format.block.breakBefore;
      } else {
        _paragraph.space(_current.inline);
      }
    }
    _frames.add(frame);
    final holds =
        format.isBlock &&
        _cells < 0 &&
        (!_paragraphs.contains(tag) || hasType(attrs, _noteTypes));
    frame.start = holds ? _offset : null;
    if (tag == 'td' || tag == 'th') {
      if (_cells > 0) _paragraph.separator(' | ', const InlineStyle());
      if (_cells >= 0) _cells++;
    }
    _anchor(attrs);
    switch (tag) {
      case 'ol' || 'ul':
        _lists.add(ListMarker(tag, attrs));
      case 'li':
        _marker = _lists.lastOrNull?.next(attrs) ?? '•';
      case 'tr':
        _rows.add(_cells);
        _cells = 0;
      case 'hr':
        if (_cells < 0) _blocks.add(RuleBlock(_offset++, _takeStyle()));
      case 'br':
        _paragraph.separator('\n', format.inline);
      case 'img' || 'image':
        final image = _image(attrs, css);
        if (image != null) {
          _paragraph.image(image, format.inline);
        } else if (attrs['alt'] != null) {
          _text(attrs['alt']!);
        }
      case 'rt':
        _text(' [');
    }
    frame.marker = _marker;
  }

  InlineImage? _image(Attributes attrs, Map<String, String> css) {
    final href = attrs['src'] ?? attrs['xlink:href'] ?? attrs['href'];
    if (href == null || href.isEmpty || href.startsWith('#')) return null;
    final file = book.zip.resolve(path, href.trim());
    if (file == null) return null;
    return InlineImage(
      file,
      width: imageDimension(css['width'] ?? attrs['width']),
      height: imageDimension(css['height'] ?? attrs['height']),
    );
  }

  void _close(String tag) {
    if (_skipDepth > 0) {
      if (--_skipDepth == 0) {
        if (_svg && _svgImage != null) {
          _paragraph.image(_svgImage!, _current.inline);
        }
        _svg = false;
        _svgImage = null;
      } else if (_skipDepth == _svgSkip) {
        _svgSkip = 0;
      }
      return;
    }
    if (tag == 'rt') _text(']');
    if (tag == 'tr') _cells = _rows.removeLast();
    if (_current.isBlock) {
      if (_cells < 0) {
        final empty = _paragraph.isEmpty;
        _flush();
        if (empty && tag != 'hr') _top = max(_top, _current.block.bottom);
        _break |= _current.breakAfter;
      } else {
        _paragraph.space(_current.inline);
      }
    }
    if (tag == 'ol' || tag == 'ul') _lists.removeLast();
    if (tag == 'li') _marker = null;
    final frame = _frames.removeLast();
    for (final (anchor, own) in frame.anchors ?? const <(String, bool)>[]) {
      _parts[anchor] = (
        start: frame.start!,
        end: _offset,
        own: own,
        marker: frame.marker,
      );
    }
    frame.anchors = null;
  }

  int _readText(Uint8List source, int start) {
    if (_skipDepth > 0 || _current.block.preformatted) return start;
    return _paragraph.writeUtf8(source, start, _current.inline);
  }

  void _text(String text) {
    if (_skipDepth > 0) return;
    final format = _current;
    _paragraph.text(text, format.inline, pre: format.block.preformatted);
  }

  BlockStyle _takeStyle() {
    final base = _current.block;
    final style =
        _top == base.top &&
            _break == base.breakBefore &&
            _marker == null &&
            _blank == 0
        ? base
        : BlockStyle(
            align: base.align,
            indent: base.indent,
            left: base.left,
            right: base.right,
            top: _top,
            bottom: base.bottom,
            blank: _blank,
            marker: _marker,
            breakBefore: _break,
            keepWithNext: base.keepWithNext,
            preformatted: base.preformatted,
          );
    _top = 0;
    _marker = null;
    _break = false;
    _blank = 0;
    return style;
  }

  void _flush() {
    if (_paragraph.isEmpty) return;
    if (!_paragraph.isBlank) {
      final language = _current.language;
      _blocks.add(
        _paragraph.finish(
          _offset,
          _takeStyle(),
          language == book.language ? null : language,
        ),
      );
    }
    _blank += _paragraph.blankLines;
    _offset += _paragraph.length;
    _paragraph = Paragraph(_anchors);
  }
}
