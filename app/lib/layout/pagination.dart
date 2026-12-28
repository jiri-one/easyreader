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
      index = _blockAt(content.blocks, offset) {
    _enter();
  }

  final Paginator paginator;
  final Chapter content;
  final PageLayout? page;
  final int languages;
  int index;
  int offset;
  late bool done;
  double _y = 0;
  double _bottom = 0;
  _Flow? _flow;
  int? _keepAt;
  int _keepItems = 0;

  void _enter() {
    done = index == content.blocks.length;
    // Dropped empty lines leave a gap before the block.
    if (!done) offset = max(offset, content.blocks[index].start);
  }

  void step() {
    final block = content.blocks[index];
    final b = block.style;
    final style = paginator.style;
    final em = style.fontSize;
    final area = style.size;
    final lineHeight = em * style.lineHeight;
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
          (max(0.0, max(_bottom, b.top)) + min(0.0, min(_bottom, b.top))) * em +
          b.blank * lineHeight;
    }

    var next = block.end;
    var top = _y;
    var height = lineHeight;
    Rect? rect;
    _Line? line;
    if (block is TextBlock) {
      final flow = _flow ??= _Flow(paginator, block, languages);
      line = flow.line(offset - block.start);
      next = block.start + line.next;
      height = line.height;
      // The gap between two scenes must not get lost between two pages.
      if (first &&
          _y == 0 &&
          index > 0 &&
          b.blank > 0 &&
          !b.breakBefore &&
          !b.keepWithNext) {
        top = min(lineHeight, max(0, area.height - height));
      }
    } else {
      final cover = block is ImageBlock && content.blocks.length == 1;
      var left = 0.0;
      var width = area.width;
      if (!cover) {
        left = clampDouble(b.left * em, 0, max(0, width - em));
        width = clampDouble(width - left - b.right * em, 0, width - left);
      }
      if (block is ImageBlock) {
        final size = paginator._imageSize(block.image, width, cover: cover);
        height = size.height;
        if (cover) top = (area.height - height) / 2;
        if (page != null) {
          rect = Offset(left + (width - size.width) / 2, top) & size;
        }
      } else if (page != null) {
        rect = Rect.fromLTWH(left, top + height / 2, width, 1);
      }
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
    page?._items.add(_Item(top, line, rect, block));
    offset = next;
    _y = top + height;
    if (next == block.end) {
      index++;
      _flow = null;
      _bottom = b.bottom;
    }
    _enter();
  }
}
