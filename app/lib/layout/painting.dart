part of 'page.dart';

const _black = Color(0xff000000);
const _white = Color(0xffffffff);
final _word = RegExp(
  r"[\p{L}\p{M}\p{N}]+(?:['’‐‑-][\p{L}\p{M}\p{N}]+)*",
  unicode: true,
);
final _wordPart = RegExp(r"[\p{L}\p{M}\p{N}'’‐‑-]", unicode: true);
final _rtl = RegExp(r'^[^\p{L}]*[\u0590-\u08ff]', unicode: true);

class _Picture {
  _Picture(this.path, this.rect);

  final String path;
  final Rect rect;
  Image? image;
  bool disposed = false;

  Future<void> decode(Book book) async {
    Codec? codec;
    try {
      final bytes = book.resource(path);
      if (bytes == null || rect.isEmpty) return;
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
  final _shifts = <(Rect, double)>[];
  final _links = <(Rect, LinkTarget)>[];
  late final _words = _wordBoxes();

  void layout(PageStyle style, Paginator paginator, List<_Picture> pictures) {
    final row = line;
    if (row == null) {
      if (block case ImageBlock(:final image)) {
        pictures.add(_Picture(image.path, rect!));
      }
      return;
    }
    final b = row.block;
    final text = b.text.substring(row.start, row.end);
    final rtl = _rtl.hasMatch(text);
    final alignment =
        b.style.align ??
        (style.justify ? BlockAlign.justify : BlockAlign.start);
    var spacing = 0.0;
    if (row.gaps > 0 &&
        alignment == BlockAlign.justify &&
        !b.style.preformatted) {
      final extra = (row.available - row.width) / row.gaps;
      if (extra - 0.001 <=
          max(style.fontSize * 0.2, style.fontSize - paginator._widths.space)) {
        spacing = extra;
      }
    }
    final builder = ParagraphBuilder(rtl ? paginator._rtl : paginator._ltr);
    final marker = row.start == 0 ? b.style.marker : null;
    if (marker != null) {
      final prefix = '$marker\u2004';
      _prefix = prefix.length;
      builder
        ..pushStyle(ink(face(style, const InlineStyle())))
        ..addText(prefix)
        ..pop();
    }

    final images = <InlineImage>[];
    final styled = <_Span>[];
    for (var i = row.start; i < row.end;) {
      final span = _Span(b, i, row.end);
      if (span.style.link != null || span.style.shift != TextShift.none) {
        styled.add(span);
      }
      final font = face(style, span.style, small: span.small);
      builder.pushStyle(ink(font, spacing: spacing, style: span.style));
      var at = i;
      if (b.images.isNotEmpty) {
        for (var j = i; j < span.end; j++) {
          final image = b.images[j];
          if (image == null) continue;
          if (at < j) builder.addText(span.slice(at, j));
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
      if (at < span.end) {
        final part = at == row.start && span.end == row.end && !span.small
            ? text
            : span.slice(at, span.end);
        builder.addText(
          b.style.preformatted ? part.replaceAll('\t', '\u2003') : part,
        );
      }
      if (span.end == row.end && row.hyphen) builder.addText('-');
      builder.pop();
      i = span.end;
    }
    final p = _paragraph = builder.build()
      ..layout(const ParagraphConstraints(width: double.infinity));
    final prefixWidth = _prefix == 0
        ? 0.0
        : p.getBoxesForRange(0, _prefix).first.toRect().width;
    final free = row.available - p.longestLine + prefixWidth;
    final dx = switch (alignment) {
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
        pictures.add(
          _Picture(images[i].path, boxes[i].toRect().shift(_origin)),
        );
      }
    }
    for (final span in styled) {
      final box = bounds(
        TextRange(start: block.start + span.start, end: block.start + span.end),
      );
      if (box == null) continue;
      if (span.style.link case final link?) _links.add((box, link));
      if (span.style.shift != TextShift.none) {
        final dy = span.style.shift == TextShift.superscript ? -0.37 : 0.17;
        _shifts.add((box, style.fontSize * span.style.scale * dy));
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
    for (final match in _word.allMatches(text.substring(start, end))) {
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
    if (_shifts.isEmpty) {
      canvas.drawParagraph(p, _origin);
      return;
    }
    // Flutter has no baseline shift for a span within one paragraph.
    canvas.save();
    for (final (box, _) in _shifts) {
      canvas.clipRect(box, clipOp: ClipOp.difference, doAntiAlias: false);
    }
    canvas.drawParagraph(p, _origin);
    canvas.restore();
    for (final (box, dy) in _shifts) {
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
    this._style,
  );
  final int chapter;
  final int start;
  late final int end;
  final Chapter _content;
  final String? _language;
  final PageStyle _style;
  final _items = <_Item>[];
  final _pictures = <_Picture>[];
  late final Future<void>? images;

  void _finish(Paginator paginator, int end) {
    this.end = end;
    for (final item in _items) {
      item.layout(_style, paginator, _pictures);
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
    canvas.clipRect(Offset.zero & _style.size);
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

  LinkTarget? linkAt(Offset point, {double slop = 0}) {
    LinkTarget? best;
    var distance = slop * slop;
    for (final item in _items) {
      for (final (rect, target) in item._links) {
        final delta = _distance(rect, point);
        if (delta <= distance) {
          distance = delta;
          best = target;
        }
      }
    }
    return best;
  }

  double _distance(Rect box, Offset p) {
    final dx = p.dx - p.dx.clamp(box.left, box.right);
    final dy = p.dy - p.dy.clamp(box.top, box.bottom);
    return dx * dx + dy * dy;
  }

  List<Rect> boxes(TextRange range) => [
    for (final item in _items) ?item.bounds(range),
  ];

  String text(TextRange range) {
    final blocks = _content.blocks;
    final out = StringBuffer();
    for (var i = _blockAt(blocks, range.start); i < blocks.length; i++) {
      final b = blocks[i];
      if (b.start >= range.end) break;
      if (b is TextBlock) {
        final start = max(0, range.start - b.start);
        final end = min(b.text.length, range.end - b.start);
        if (start < end) out.write(b.text.substring(start, end));
      }
      if (range.end >= b.end && i + 1 < blocks.length) out.writeln();
    }
    return out.toString().replaceAll('\u200b', '').replaceAll('\ufffc', '');
  }

  String? languageAt(int offset) {
    final blocks = _content.blocks;
    final i = _blockAt(blocks, offset);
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
  }
}
