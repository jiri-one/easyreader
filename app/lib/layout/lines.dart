part of 'page.dart';

bool _dash(int c) => c == 45 || c == 0x2010 || c >= 0x2012 && c <= 0x2015;
bool _cjk(int c) =>
    c >= 0x3040 && c <= 0x9fff ||
    c >= 0xac00 && c <= 0xd7af ||
    c >= 0xf900 && c <= 0xfaff;
const _nbsp = 0xa0;
bool _space(int c) => c == 32 || c == _nbsp;
bool _gap(int c) => _space(c) || c == 0x200b || c == 9;
bool _newLine(int c) => c == 10 || c == 13 || c == 0x2028 || c == 0x2029;

const _closing = ',.!?;:%)]}»”’…、。！？：；，」』）】';
const _opening = '([{«„“‘「『（【';
const _quotes = '"\'«»„“”‚‘’「」『』';
const _shortWords = 'ksvzouaiKSVZOUAI';

bool _asciiLetter(int c) => (c | 32) >= 97 && (c | 32) <= 122;

class _Span {
  _Span(TextBlock block, this.start, int limit) {
    final runs = block.runs;
    var low = 0;
    var high = runs.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (runs[mid].end <= start) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    style = low < runs.length ? runs[low].style : const InlineStyle();
    end = low < runs.length ? min(runs[low].end, limit) : limit;
    text = block.text;
    if (style.smallCaps) {
      small = text[start].toUpperCase() != text[start];
      var i = start + 1;
      while (i < end &&
          i < start + 256 &&
          (text[i].toUpperCase() != text[i]) == small) {
        i++;
      }
      end = i;
      if (small) {
        base = start;
        final part = text.substring(start, end);
        final caps = part.replaceAll('ß', 'ẞ').toUpperCase();
        text = caps.length == part.length ? caps : part;
      }
    }
  }

  final int start;
  late int end;
  late InlineStyle style;
  late String text;
  int base = 0;
  bool small = false;

  String slice(int i, int j) => text.substring(i - base, j - base);
  double advance(Advances table, int i) =>
      table.advance(text, start - base, i - base, end - base);
}

class _Line {
  _Line(this.block, this.start, this.left, this.available, this.height);

  final TextBlock block;
  final int start;
  final double left;
  final double available;
  double height;
  int end = 0;
  int next = 0;
  double width = 0;
  bool hyphen = false;
  int gaps = 0;

  bool endsGap(int i) {
    final text = block.text;
    if (i == start || i + 1 >= end || !_space(text.codeUnitAt(i))) return false;
    if (_space(text.codeUnitAt(i + 1))) return false;
    while (i > start && _space(text.codeUnitAt(i - 1))) {
      i--;
    }
    return i > start;
  }

  void finish(int end, int next, double width, int gaps, double height) {
    stop(end, next, width, width > available ? gaps : 0, height);
  }

  void stop(
    int end,
    int next,
    double width,
    int gaps,
    double height, {
    bool hyphen = false,
  }) {
    this.end = end;
    this.next = next >= block.text.length ? block.length : next;
    this.width = width;
    this.gaps = gaps;
    this.height = height;
    this.hyphen = hyphen;
  }
}

class _Flow {
  _Flow(this.paginator, this.block, int languages)
    : style = paginator.style,
      widths = paginator._widths {
    final key = block.language == null
        ? paginator._mainLanguage
        : patternLanguage(block.language);
    hyphenator = block.style.preformatted || languages & _bit(key) == 0
        ? null
        : paginator._patterns[key];
    keepShort = key == 'cs' || key == 'sk';
    final em = style.fontSize;
    final align =
        block.style.align ??
        (style.justify ? BlockAlign.justify : BlockAlign.start);
    _spread = block.style.preformatted ? 0 : widths.gap - widths.space;
    _shrink = align == BlockAlign.justify && !block.style.preformatted
        ? widths.gap / 8
        : null;
    final marker = block.style.marker;
    final reserve = marker == null
        ? 0.0
        : widths.table(const InlineStyle()).whole(marker) + em * 0.35;
    left = max(reserve, block.style.left * em);
    right = min(style.size.width, style.size.width - block.style.right * em);
    if (right - left < em) {
      left = 0;
      right = style.size.width;
    }
  }

  final Paginator paginator;
  final TextBlock block;
  final PageStyle style;
  final Widths widths;
  late final Hyphenator? hyphenator;
  late final bool keepShort;
  late double left;
  late double right;
  late final double _spread;
  late final double? _shrink;

  bool _keep(int i, int start) {
    final text = block.text;
    if (!_asciiLetter(text.codeUnitAt(i - 1)) &&
            _opening.contains(text[i - 1]) ||
        !_asciiLetter(text.codeUnitAt(i + 1)) &&
            _closing.contains(text[i + 1])) {
      return true;
    }
    if (!keepShort) return false;
    if (i > start + 1 && _asciiLetter(text.codeUnitAt(i - 2))) return false;
    if (!_shortWords.contains(text[i - 1])) return false;
    return i == start + 1 ||
        _gap(text.codeUnitAt(i - 2)) ||
        _opening.contains(text[i - 2]);
  }

  _Line line(int start) {
    final text = block.text;
    final n = text.length;
    final em = style.fontSize;
    final indent = start == 0 ? block.style.indent * em : 0.0;
    final x = clampDouble(left + indent, 0, max(0, right - em));
    var limit = right - x;
    final normalHeight = em * style.lineHeight;
    var height = normalHeight;
    final result = _Line(block, start, x, limit, height);
    var used = 0.0;
    var gaps = 0;
    var inked = false;
    var pending = false;
    var word = start;
    var beforeWord = 0.0;
    var i = start;
    var span = _Span(block, i, n);
    var table = widths.table(span.style, small: span.small);
    var previous = 0;
    var beforeLast = 0.0;
    var last = start;

    while (i < n) {
      final c = text.codeUnitAt(i);
      if (_newLine(c)) {
        result.finish(i, i + 1, used, gaps, height);
        return result;
      }
      if (i == span.end) {
        span = _Span(block, i, n);
        table = widths.table(span.style, small: span.small);
      }
      final blank = _gap(c);
      final space = blank && c != _nbsp;
      if (space && !block.style.preformatted) {
        if (i + 1 == n || _newLine(text.codeUnitAt(i + 1))) {
          result.finish(i, i + 2, used, gaps, height);
          return result;
        }
        if (i > start && !_keep(i, start)) {
          if (previous == 32 && c == 32 && result.next == i) {
            result.next = i + 1;
          } else {
            result.stop(i, i + 1, used, gaps, height);
          }
        }
      } else if (i > start &&
          (_dash(previous) ||
              previous == 0xfffc ||
              c == 0xfffc ||
              _cjk(previous) ||
              _cjk(c)) &&
          !_closing.contains(text[i]) &&
          !_opening.contains(text[i - 1]) &&
          !blank &&
          !_gap(previous)) {
        result.stop(i, i, used, gaps, height);
        word = i;
      }
      if (_space(c)) {
        pending = inked;
      } else {
        inked = true;
        if (pending) {
          pending = false;
          used += _spread;
          if (_shrink != null) {
            gaps++;
            limit += _shrink;
          }
        }
      }
      if (i == word) beforeWord = used;

      var end = i + 1;
      var h = i == span.start
          ? max(height, normalHeight * span.style.scale)
          : height;
      double w;
      if (c == 0xfffc) {
        final image = block.images[i];
        final size = image == null
            ? Size.zero
            : paginator._imageSize(image, result.available);
        w = size.width;
        h = max(h, size.height);
      } else if (c == 0x200b) {
        w = 0;
      } else if (c == 9) {
        w = table.whole('\u2003');
      } else {
        if ((i == word || i == span.start) && !blank && !_cjk(c)) {
          final (until, complex) = _wordEnd(text, i, span.end);
          if (complex) {
            end = until;
          } else {
            while (i + 1 < until) {
              final advance = span.advance(table, i);
              if (used + advance > limit + 0.001) break;
              last = i++;
              beforeLast = used;
              used += advance;
              height = h;
            }
            end = i + 1;
          }
        }
        w = end > i + 1
            ? table.whole(span.slice(i, end))
            : span.advance(table, i);
      }
      if (used + w > limit + 0.001) {
        if (hyphenator != null &&
            !space &&
            word >= span.start &&
            i >= word + 2 &&
            _divide(result, span, table, word, i, beforeWord, gaps, h, limit)) {
          return result;
        }
        if (result.next > 0) return result;
        if (i == start) {
          if (end > i + 1) {
            final part = _fitCluster(table, span.slice(i, end), limit);
            end = i + part.length;
            w = table.whole(part);
          }
          result.stop(end, end, w, 0, h);
        } else if (last > start &&
            (_closing.contains(text[i]) || _opening.contains(text[last]))) {
          result.stop(last, last, beforeLast, 0, height);
        } else {
          result.finish(i, i, used, gaps, height);
        }
        return result;
      }
      last = i;
      beforeLast = used;
      used += w;
      height = h;
      previous = text.codeUnitAt(i);
      i = end;
      if (blank) word = i;
      if (space && block.style.preformatted) {
        result.stop(i, i, used, 0, height);
      }
    }
    result.finish(n, n, used, gaps, height);
    return result;
  }

  bool _divide(
    _Line line,
    _Span span,
    Advances table,
    int start,
    int overflow,
    double width,
    int gaps,
    double height,
    double limit,
  ) {
    final text = block.text;
    if (overflow - start > 64) return false;
    var end = overflow;
    while (end < span.end && end - start <= 64) {
      final c = text.codeUnitAt(end);
      if (_gap(c) || _dash(c) || _newLine(c) || c == 0xfffc) break;
      end++;
    }
    var first = start;
    while (first < end && _opening.contains(text[first])) {
      first++;
    }
    while (end > first && _closing.contains(text[end - 1])) {
      end--;
    }
    if (end - first < 5 || end - first > 64) return false;
    final points = hyphenator!.breaks(text.substring(first, end));
    if (points.isEmpty) return false;
    var i = start;
    var found = false;
    for (final p in points) {
      final cut = first + p;
      if (cut > overflow) break;
      while (i < cut) {
        width += span.advance(table, i++);
      }
      final total = width + table.hyphenAfter(text.codeUnitAt(cut - 1));
      if (total > limit + 0.001) break;
      line.stop(cut, cut, total, gaps, height, hyphen: true);
      found = true;
    }
    return found;
  }
}

(int, bool) _wordEnd(String text, int start, int end) {
  var complex = false;
  var i = start;
  final limit = min(start + 256, end);
  while (i < limit) {
    final c = text.codeUnitAt(i);
    if (_asciiLetter(c)) {
      i++;
      continue;
    }
    if (_gap(c) || _newLine(c) || _dash(c) || _cjk(c) || c == 0xfffc) break;
    if (c >= 0x300 && c < 0x370 ||
        c >= 0x590 && c < 0x1e00 ||
        c >= 0x20d0 ||
        c == 0x200d) {
      complex = true;
    }
    i++;
  }
  if (!complex) return (i, false);
  if (i < end && text.codeUnitAt(i) & 0xfc00 == 0xdc00) i++;
  return (i, true);
}

String _fitCluster(Advances table, String text, double limit) {
  final clusters = Characters(text).toList();
  var low = 1;
  var high = clusters.length;
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    if (table.whole(clusters.take(mid).join()) <= limit) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return clusters.take(low).join();
}
