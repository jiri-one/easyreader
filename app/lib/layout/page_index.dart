part of 'page.dart';

class _Starts {
  _Starts(int file) : beginnings = {BookPosition(file, 0)};

  // Every file counts as a chapter until it is read.
  Set<BookPosition> beginnings;
  Uint32List offsets = Uint32List(4);
  int pages = 1;
  int? languages;
  int? length;
  bool complete = false;

  int get last => offsets[pages - 1];
  bool needs(int offset) => !complete && last < offset;

  void record(int start, int end, int length) {
    if (complete || start != last) return;
    this.length = length;
    if (end == length) {
      complete = true;
      return;
    }
    assert(end > start);
    if (pages == offsets.length) {
      offsets = Uint32List(2 * pages)..setAll(0, offsets);
    }
    offsets[pages++] = end;
  }

  int indexOf(int offset) {
    var lo = 0;
    var hi = pages;
    while (lo + 1 < hi) {
      final mid = (lo + hi) >> 1;
      if (offsets[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  int at(int offset) => offsets[indexOf(offset)];
}

class PageIndex extends ChangeNotifier {
  PageIndex(this._paginator, {Uint8List? saved}) {
    if (saved != null) _restore(saved);
  }

  static const _version = 8;
  final Paginator _paginator;
  List<_Starts> get _chapters => _paginator._chapters;
  Book get _book => _paginator.book;
  bool _disposed = false;
  Future<void>? _building;

  bool get complete => _chapters.every((c) => c.complete);

  double get _pagesPerWeight {
    var pages = 0;
    var weight = 0.0;
    for (var i = 0; i < _chapters.length; i++) {
      final c = _chapters[i];
      if (c.complete) {
        pages += c.pages;
        weight += _book.chapterWeight(i);
      } else if (c.last > 0) {
        pages += c.pages - 1;
        weight += _book.chapterWeight(i) * c.last / c.length!;
      }
    }
    if (weight > 0) return pages / weight;
    final s = _paginator.style;
    return s.fontSize *
        s.fontSize *
        s.lineHeight *
        0.55 /
        max(1.0, s.size.width * s.size.height);
  }

  int _estimate(int index, double scale) {
    final c = _chapters[index];
    if (c.complete) return c.pages;
    return max(c.pages, (_book.chapterWeight(index) * scale).ceil());
  }

  int get count {
    final scale = complete ? 0.0 : _pagesPerWeight;
    var n = 0;
    for (var i = 0; i < _chapters.length; i++) {
      n += _estimate(i, scale);
    }
    return n;
  }

  int numberOf(BookPosition position) {
    final scale = complete ? 0.0 : _pagesPerWeight;
    var n = 1;
    for (var i = 0; i < position.chapter; i++) {
      n += _estimate(i, scale);
    }
    final c = _chapters[position.chapter];
    if (!c.needs(position.offset)) return n + c.indexOf(position.offset);
    final estimate = _estimate(position.chapter, scale);
    final length = max(1, c.length ?? _book.chapterWeight(position.chapter));
    final inside = (position.offset * estimate ~/ length).clamp(
      c.pages - 1,
      estimate - 1,
    );
    return n + inside;
  }

  ({int number, int count}) inChapter(PageLayout page) {
    // A chapter owns the page it begins on, even an empty one.
    final end = BookPosition(page.chapter, max(page.end, page.start + 1));
    var first = BookPosition.start;
    BookPosition? next;
    for (final at in _chapters.expand((c) => c.beginnings)) {
      if (at.compareTo(end) < 0) {
        if (at.compareTo(first) > 0) first = at;
      } else if (next == null || at.compareTo(next) < 0) {
        next = at;
      }
    }
    final before = numberOf(first) - 1;
    final last = next == null ? count : numberOf(next) - 1;
    final number = numberOf(BookPosition(page.chapter, page.start)) - before;
    return (number: number, count: max(number, last - before));
  }

  BookPosition? startOf(int number) {
    if (number < 1) return null;
    for (var i = 0; i < _chapters.length; i++) {
      final c = _chapters[i];
      if (number <= c.pages) return BookPosition(i, c.offsets[number - 1]);
      if (!c.complete) return null;
      number -= c.pages;
    }
    return null;
  }

  Future<void> build() => _building ??= _build();

  bool get _cancelled => _disposed || _paginator._disposed;

  Future<void> _build() async {
    if (_cancelled || complete) return;
    final notifications = Stopwatch()..start();
    final slice = _Slice();
    await slice.yieldNow();
    for (var i = 0; i < _chapters.length; i++) {
      if (_cancelled) return;
      final c = _chapters[i];
      if (c.complete) continue;
      final chapter = i == _paginator._current
          ? _paginator._content!
          : _paginator._read(i);
      await _paginator._prepare(c, chapter);
      if (_cancelled) return;
      await _paginator._count(c, chapter, 0x7fffffff, slice, () => _cancelled);
      if (_cancelled) return;
      if (notifications.elapsedMilliseconds > 200 && !complete) {
        notifyListeners();
        notifications.reset();
      }
      if (slice.expired) await slice.yieldNow();
    }
    if (!_cancelled) notifyListeners();
  }

  String get _key => jsonEncode([
    _book.id,
    _book.chapterCount,
    ..._paginator.style.values,
    _paginator._widths.fingerprint,
  ]);

  Uint8List save() {
    if (!complete) throw StateError('Page count unfinished');
    final key = _key.codeUnits;
    final beginnings = [for (final c in _chapters) ...c.beginnings];
    final data = Uint32List(
      3 + key.length + _chapters.length * 3 + count + beginnings.length * 2,
    );
    data[0] = _version;
    data[1] = key.length;
    data[2] = beginnings.length;
    data.setAll(3, key);
    var i = 3 + key.length;
    for (final c in _chapters) {
      data[i++] = c.languages!;
      data[i++] = c.length!;
      data[i++] = c.pages;
      data.setRange(i, i + c.pages, c.offsets);
      i += c.pages;
    }
    for (final at in beginnings) {
      data[i++] = at.chapter;
      data[i++] = at.offset;
    }
    return data.buffer.asUint8List();
  }

  void _restore(Uint8List saved) {
    if (saved.length % 4 != 0 || saved.length < 12) return;
    if (saved.offsetInBytes % 4 != 0) saved = Uint8List.fromList(saved);
    final data = Uint32List.sublistView(saved);
    final key = _key;
    if (data[0] != _version ||
        data[1] != key.length ||
        data.length < key.length + 3) {
      return;
    }
    for (var i = 0; i < key.length; i++) {
      if (data[3 + i] != key.codeUnitAt(i)) return;
    }
    final restored = <_Starts>[];
    var i = 3 + key.length;
    while (restored.length < _chapters.length) {
      if (i + 3 >= data.length) return;
      final languages = data[i++];
      final length = data[i++];
      final pages = data[i++];
      if (languages >= 1 << patternLanguages.length ||
          pages == 0 ||
          i + pages > data.length ||
          data[i] != 0) {
        return;
      }
      final offsets = Uint32List.sublistView(data, i, i + pages);
      for (var j = 1; j < pages; j++) {
        if (offsets[j] <= offsets[j - 1] || offsets[j] >= length) return;
      }
      restored.add(
        _Starts(restored.length)
          ..beginnings = {}
          ..languages = languages
          ..length = length
          ..pages = pages
          ..offsets = offsets
          ..complete = true,
      );
      i += pages;
    }
    if (data.length - i != 2 * data[2]) return;
    while (i < data.length) {
      final at = BookPosition(data[i++], data[i++]);
      if (at.chapter >= restored.length ||
          at.offset > restored[at.chapter].length!) {
        return;
      }
      restored[at.chapter].beginnings.add(at);
    }
    _chapters.setAll(0, restored);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
