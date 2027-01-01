part of 'page.dart';

const _black = Color(0xff000000);
const _white = Color(0xffffffff);
final _word = RegExp(
  r"[\p{L}\p{M}\p{N}\u2060]+(?:['’‐‑-][\p{L}\p{M}\p{N}\u2060]+)*",
  unicode: true,
);
final _wordPart = RegExp(r"[\p{L}\p{M}\p{N}\u2060'’‐‑-]", unicode: true);
final _noteNumber = RegExp(r'^[\[(]?\p{N}+[\])]?$', unicode: true);
final _invisible = RegExp('[\u200b\u2060\ufffc]');
final _rtl = RegExp(r'^[^\p{L}]*[\u0590-\u08ff]', unicode: true);
// Space between letters would tear joined scripts and widen a row of blanks.
final _untracked = RegExp('[\u0600-\u1cff]|\u200b{2}');

// The mark of a note must not become a part of the word before it.
String _withoutNotes(
  TextBlock block,
  int start,
  int end, {
  bool unlinked = false,
}) {
  var text = block.text.substring(start, end);
  var from = 0;
  LinkTarget? before;
  for (final TextRun(end: to, :style) in block.runs) {
    final i = max(from, start);
    final j = min(to, end);
    final link = style.link;
    final raised = style.shift == TextShift.superscript;
    if (i < j &&
        (style.note ||
            raised && link != null ||
            (raised && unlinked ||
                    link != null &&
                        link != before &&
                        _attached(block.text, from)) &&
                _noteNumber.hasMatch(block.text.substring(from, to)))) {
      text = text.replaceRange(i - start, j - start, '\ufffc' * (j - i));
    }
    from = to;
    before = link;
  }
  return text;
}

bool _attached(String text, int i) =>
    i > 0 &&
    text[i - 1].trim().isNotEmpty &&
    !'$_opening\u200b'.contains(text[i - 1]);

class _Picture {
  _Picture(this.path, this.rect);

  final String path;
  final Rect rect;
  Image? image;
  bool disposed = false;

  Future<void> decode(Book book) async {
    if (rect.isEmpty) return;
    Codec? codec;
    try {
      final bytes = book.resource(path);
      if (bytes == null) return;
      final scale = PlatformDispatcher.instance.views.first.devicePixelRatio;
      codec = await instantiateImageCodec(
        bytes,
        targetWidth: max(1, (rect.width * scale).round()),
        targetHeight: max(1, (rect.height * scale).round()),
        allowUpscaling: false,
      );
      if (disposed) return;
      final frame = await codec.getNextFrame();
      if (disposed) {
        frame.image.dispose();
      } else {
        image = frame.image;
      }
    } on Exception {
      // A damaged illustration shouldn't make the text unreadable.
    } finally {
      codec?.dispose();
    }
  }

  void dispose() {
    disposed = true;
    image?.dispose();
  }
}

class _Item {
  _Item(this.top, this.line, this.rect, this.block);

  final double top;
  final _Line? line;
  final Rect? rect;
  final Block block;
  Paragraph? _paragraph;
  late Offset _origin;
  int _prefix = 0;
  List<(Rect, double)>? _shifts;
  late final _words = _wordBoxes();

  void layout(Paginator paginator, PageLayout page) {
    final row = line;
    if (row == null) {
      if (block case ImageBlock(:final image, :final link)) {
        page._pictures.add(_Picture(image.path, rect!));
        if (link != null) {
          page._links.add((rect!, (target: link, offset: block.start)));
        }
      }
      return;
    }
    final style = paginator.style;
    final b = row.block;
    final text = b.text.substring(row.start, row.end);
    final rtl = _rtl.hasMatch(text);
    final marker = row.start == 0 ? b.style.marker : null;
    final prefix = marker == null ? '' : '$marker\u2004';
    _prefix = prefix.length;
    final images = <InlineImage>[];
    final styled = <_Span>[];
    var tracking = 0.0;

    Paragraph build(double spacing, {bool exact = false}) {
      final builder = ParagraphBuilder(rtl ? paginator._rtl : paginator._ltr);
      if (marker != null) {
        builder
          ..pushStyle(ink(face(style, const InlineStyle())))
          ..addText(prefix)
          ..pop();
      }
      images.clear();
      styled.clear();
      for (var i = row.start; i < row.end;) {
        final span = _Span(b, i, row.end);
        if (span.style.link != null || span.style.shift != TextShift.none) {
          styled.add(span);
        }
        final font = face(style, span.style, small: span.small);
        builder.pushStyle(
          ink(
            font,
            spacing: exact ? 0 : spacing,
            tracking: tracking,
            style: span.style,
          ),
        );
        void add(int from, int to) {
          if (from == to) return;
          final part = from == row.start && to == row.end && !span.small
              ? text
              : span.slice(from, to);
          builder.addText(
            b.style.preformatted
                ? part.replaceAll('\t', '\u2003')
                : part.replaceAll('\u00a0', ' '),
          );
        }

        void addSpaced(int from, int to) {
          for (var j = from; exact && j < to; j++) {
            if (!row.endsGap(j)) continue;
            add(from, j);
            builder
              ..pushStyle(TextStyle(letterSpacing: spacing + tracking))
              ..addText(' ')
              ..pop();
            from = j + 1;
          }
          add(from, to);
        }

        var at = i;
        if (b.images.isNotEmpty) {
          for (var j = i; j < span.end; j++) {
            final image = b.images[j];
            if (image == null) continue;
            addSpaced(at, j);
            final size = paginator._imageSize(image, row.available);
            builder.addPlaceholder(
              size.width,
              size.height,
              PlaceholderAlignment.middle,
            );
            images.add(image);
            at = j + 1;
          }
        }
        addSpaced(at, span.end);
        if (span.end == row.end && row.hyphen) builder.addText('-');
        builder.pop();
        i = span.end;
      }
      return builder.build()
        ..layout(const ParagraphConstraints(width: double.infinity));
    }

    final widths = paginator._widths;
    var spacing = b.style.preformatted ? 0.0 : widths.gap - widths.space;
    final slack = row.available - row.width;
    final letters = text.length + (row.hyphen ? 1 : 0);
    final loose = _untracked.hasMatch(text) ? 0.0 : style.fontSize * 0.02;
    final most = widths.gap / 2 * row.gaps + loose * letters;
    // Wider gaps look like two spaces, so a line that needs them stays ragged.
    final justified = row.gaps > 0 && slack <= most;
    if (justified) {
      tracking = loose * max(0.0, slack) / most;
      spacing += (slack - tracking * letters) / row.gaps;
    }
    var p = build(spacing);
    final prefixWidth = _prefix == 0
        ? 0.0
        : p
              .getBoxesForRange(0, _prefix)
              .fold(0.0, (sum, box) => sum + box.right - box.left);
    final width = justified ? row.available : row.width;
    if (spacing != 0 && (p.longestLine - prefixWidth - width).abs() > 0.5) {
      // Word spacing skips a gap where no line may end, like the one in "Why ?".
      p.dispose();
      p = build(spacing, exact: true);
    }
    _paragraph = p;
    final free = row.available - p.longestLine + prefixWidth;
    final dx = switch (b.style.align) {
      BlockAlign.center => free / 2,
      BlockAlign.end => rtl ? 0.0 : free,
      _ => rtl ? free : 0.0,
    };
    _origin = Offset(
      row.left - prefixWidth + dx,
      top + (row.height - p.height) / 2,
    );
    if (images.isNotEmpty) {
      final boxes = p.getBoxesForPlaceholders();
      for (var i = 0; i < boxes.length; i++) {
        page._pictures.add(
          _Picture(images[i].path, boxes[i].toRect().shift(_origin)),
        );
      }
    }
    for (final span in styled) {
      final box = bounds(
        TextRange(start: block.start + span.start, end: block.start + span.end),
      );
      if (box == null) continue;
      if (span.style.link case final link?) {
        page._links.add((
          box,
          (target: link, offset: block.start + span.start),
        ));
      }
      if (span.style.shift != TextShift.none) {
        final dy = span.style.shift == TextShift.superscript ? -0.37 : 0.17;
        (_shifts ??= []).add((box, style.fontSize * span.style.scale * dy));
      }
    }
  }

  Rect? bounds(TextRange range) {
    final row = line;
    if (row == null ||
        range.end <= block.start + row.start ||
        range.start >= block.start + row.end) {
      return null;
    }
    final start =
        max(row.start, range.start - block.start) - row.start + _prefix;
    final last = min(row.end, range.end - block.start);
    final end =
        last - row.start + _prefix + (row.hyphen && last == row.end ? 1 : 0);
    final boxes = _paragraph!.getBoxesForRange(start, end);
    if (boxes.isEmpty) return null;
    var left = boxes.first.left;
    var right = boxes.first.right;
    for (final box in boxes) {
      left = min(left, box.left);
      right = max(right, box.right);
    }
    return Rect.fromLTRB(
      left + _origin.dx,
      top,
      right + _origin.dx,
      top + row.height,
    );
  }

  List<(Rect, TextRange)> _wordBoxes() {
    final row = line!;
    final text = row.block.text;
    var start = row.start;
    var end = row.end;
    while (start > 0 &&
        row.start - start < 256 &&
        _wordPart.hasMatch(text[start - 1])) {
      start--;
    }
    while (end < text.length &&
        end - row.end < 256 &&
        _wordPart.hasMatch(text[end])) {
      end++;
    }
    final result = <(Rect, TextRange)>[];
    final words = _withoutNotes(row.block, start, end, unlinked: true);
    for (final match in _word.allMatches(words)) {
      final range = TextRange(
        start: block.start + start + match.start,
        end: block.start + start + match.end,
      );
      final box = bounds(range);
      if (box != null) result.add((box, range));
    }
    return result;
  }

  void paint(Canvas canvas) {
    final p = _paragraph;
    if (p == null) {
      if (block is RuleBlock) canvas.drawRect(rect!, Paint()..color = _black);
      return;
    }
    final shifts = _shifts;
    if (shifts == null) {
      canvas.drawParagraph(p, _origin);
      return;
    }
    // Flutter has no baseline shift for a span within one paragraph.
    canvas.save();
    for (final (box, _) in shifts) {
      canvas.clipRect(box, clipOp: ClipOp.difference, doAntiAlias: false);
    }
    canvas.drawParagraph(p, _origin);
    canvas.restore();
    for (final (box, dy) in shifts) {
      canvas.save();
      canvas.clipRect(box, doAntiAlias: false);
      canvas.drawParagraph(p, _origin.translate(0, dy));
      canvas.restore();
    }
  }
}

class PageLayout {
  PageLayout._(
    this.chapter,
    this.start,
    this._content,
    this._language,
    this._size,
  );
  final int chapter;
  final int start;
  late final int end;
  final Chapter _content;
  final String? _language;
  final Size _size;
  final _items = <_Item>[];
  final _pictures = <_Picture>[];
  final _links = <(Rect, PageLink)>[];
  late final Future<void>? images;

  void _finish(Paginator paginator, int end) {
    this.end = end;
    for (final item in _items) {
      item.layout(paginator, this);
    }
    images = _pictures.isEmpty
        ? null
        : Future.wait(_pictures.map((entry) => entry.decode(paginator.book)))
              .then((_) {});
  }

  void paint(
    Canvas canvas, {
    TextRange selection = TextRange.empty,
    Offset origin = Offset.zero,
  }) {
    canvas.save();
    // Slanted letters reach a little into the margins.
    canvas.clipRect(
      Rect.fromLTRB(-origin.dx, 0, _size.width + origin.dx, _size.height),
    );
    canvas.drawColor(_white, BlendMode.src);
    for (final item in _items) {
      item.paint(canvas);
    }
    for (final entry in _pictures) {
      final image = entry.image;
      if (image != null) {
        final src = Rect.fromLTWH(
          0,
          0,
          image.width.toDouble(),
          image.height.toDouble(),
        );
        canvas.drawImageRect(
          image,
          src,
          entry.rect,
          Paint()..filterQuality = FilterQuality.low,
        );
      }
    }
    if (selection.isValid && !selection.isCollapsed) {
      // Fractional edges can leave a diagonal seam in the inverted area.
      final scale = PlatformDispatcher.instance.views.first.devicePixelRatio;
      double snap(double edge, double offset) =>
          ((edge + offset) * scale).round() / scale - offset;
      final invert = Paint()
        ..color = _white
        ..blendMode = BlendMode.difference
        ..isAntiAlias = false;
      for (final rect in boxes(selection)) {
        canvas.drawRect(
          Rect.fromLTRB(
            snap(rect.left, origin.dx),
            snap(rect.top, origin.dy),
            snap(rect.right, origin.dx),
            snap(rect.bottom, origin.dy),
          ),
          invert,
        );
      }
    }
    canvas.restore();
  }

  TextRange? wordAt(Offset point, {double slop = 0}) {
    TextRange? best;
    var distance = slop * slop;
    for (final item in _items) {
      if (item.line == null) continue;
      final top = item.top;
      final bottom = top + item.line!.height;
      if (point.dy < top - slop || point.dy > bottom + slop) continue;
      for (final (rect, word) in item._words) {
        if (rect.contains(point)) return word;
        if (slop == 0) continue;
        final delta = _distance(rect, point);
        if (delta <= distance) {
          distance = delta;
          best = word;
        }
      }
    }
    return best;
  }

  /// Adds the quotes and punctuation that the translator needs to see.
  TextRange withPunctuation(TextRange range) {
    final blocks = _content.blocks;
    var TextRange(:start, :end) = range;
    if (blocks[_content.blockAt(start)] case final TextBlock block) {
      bool opens(String c) => _quotes.contains(c) || '([{（【'.contains(c);
      while (start > block.start &&
          opens(block.text[start - block.start - 1])) {
        start--;
      }
    }
    if (blocks[_content.blockAt(end - 1)] case final TextBlock block) {
      bool closes(String c) => _quotes.contains(c) || _closing.contains(c);
      final text = _withoutNotes(block, 0, block.text.length);
      for (var i = end - block.start; i < text.length; i++) {
        if (closes(text[i])) {
          end = block.start + i + 1;
        } else if (text[i] != '\ufffc') {
          break;
        }
      }
    }
    return TextRange(start: start, end: end);
  }

  PageLink? linkAt(Offset point, {double slop = 0}) {
    PageLink? best;
    var distance = slop * slop;
    for (final (rect, link) in _links) {
      final delta = _distance(rect, point);
      if (delta <= distance) {
        distance = delta;
        best = link;
      }
    }
    return best;
  }

  double _distance(Rect box, Offset p) {
    final dx = p.dx - clampDouble(p.dx, box.left, box.right);
    final dy = p.dy - clampDouble(p.dy, box.top, box.bottom);
    return dx * dx + dy * dy;
  }

  List<Rect> boxes(TextRange range) => [
    for (final item in _items) ?item.bounds(range),
  ];

  String text(TextRange range) {
    final blocks = _content.blocks;
    final out = StringBuffer();
    for (var i = _content.blockAt(range.start); i < blocks.length; i++) {
      final b = blocks[i];
      if (b.start >= range.end) break;
      if (b is TextBlock) {
        final start = max(0, range.start - b.start);
        final end = min(b.text.length, range.end - b.start);
        if (start < end) out.write(_withoutNotes(b, start, end));
      }
      if (range.end >= b.end && i + 1 < blocks.length) out.writeln();
    }
    return out.toString().replaceAll(_invisible, '');
  }

  String? languageAt(int offset) {
    final blocks = _content.blocks;
    final i = _content.blockAt(offset);
    if (i < blocks.length) {
      if (blocks[i] case TextBlock(:final language)) {
        return language ?? _language;
      }
    }
    return _language;
  }

  void dispose() {
    for (final item in _items) {
      item._paragraph?.dispose();
    }
    for (final picture in _pictures) {
      picture.dispose();
    }
    _items.clear();
    _pictures.clear();
    _links.clear();
  }
}
