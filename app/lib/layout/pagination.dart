part of 'page.dart';

int _blockAt(List<Block> blocks, int offset) {
  var lo = 0;
  var hi = blocks.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (blocks[mid].end <= offset) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

class _Pass {
  _Pass(this.paginator, this.content, _Starts starts, this.offset, [this.page])
    : languages = starts.languages ??= paginator._loaded,
      index = _blockAt(content.blocks, offset);

  final Paginator paginator;
  final Chapter content;
  final PageLayout? page;
  final int languages;
  int index;
  int offset;
  bool done = false;
  double _y = 0;
  double _bottom = 0;
  _Flow? _flow;
  int? _keepAt;
  int _keepItems = 0;

  void step() {
    if (index >= content.blocks.length) {
      done = true;
      return;
    }
    final block = content.blocks[index];
    final b = block.style;
    final style = paginator.style;
    final em = style.fontSize;
    final area = style.size;
    final first = offset == block.start;
    if (first && _y > 0) {
      if (b.breakBefore) {
        done = true;
        return;
      }
      if (b.keepWithNext && _keepAt == null) {
        _keepAt = offset;
        _keepItems = page?._items.length ?? 0;
      }
      _y +=
          (max(0.0, max(_bottom, b.top)) + min(0.0, min(_bottom, b.top))) * em;
    }

    var next = block.end;
    var top = _y;
    var height = em * style.lineHeight;
    final left = (b.left * em).clamp(0.0, max(0.0, area.width - em)).toDouble();
    final width = (area.width - left - b.right * em)
        .clamp(0.0, area.width - left)
        .toDouble();
    Rect? rect;
    _Line? line;
    switch (block) {
      case TextBlock():
        final flow = _flow ??= _Flow(paginator, block, languages);
        line = flow.line(offset - block.start);
        next = block.start + line.next;
        height = line.height;
      case ImageBlock():
        final cover = content.blocks.length == 1;
        final size = paginator._imageSize(
          block.image,
          cover ? area.width : width,
          cover: cover,
        );
        height = size.height;
        if (cover) top = (area.height - height) / 2;
        final x = cover
            ? (area.width - size.width) / 2
            : left + (width - size.width) / 2;
        rect = Offset(x, top) & size;
      case RuleBlock():
        rect = Rect.fromLTWH(left, top + height / 2, width, 1);
    }
    if (_y > 0 && top + height > area.height + 0.001) {
      if (_keepAt != null) {
        offset = _keepAt!;
        if (page != null) page!._items.length = _keepItems;
      }
      done = true;
      return;
    }
    if (!b.keepWithNext) _keepAt = null;
    if (page != null) {
      page!._items.add(_Item(top, line, rect, block));
    }
    offset = next;
    _y = top + height;
    if (next == block.end) {
      index++;
      _flow = null;
      _bottom = b.bottom;
    }
    done = index == content.blocks.length;
  }
}
