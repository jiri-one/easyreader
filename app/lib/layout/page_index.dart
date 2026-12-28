part of 'page.dart';

class _Starts {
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

  static const _version = 2;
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
          : _book.chapter(i);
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

  String get _key {
    final style = _paginator.style;
    return jsonEncode([
      _book.id,
      _book.chapterCount,
      style.family,
      style.fontSize,
      style.weight,
      style.italic,
      style.lineHeight,
      style.size.width,
      style.size.height,
      style.justify,
      style.hyphenate,
    ]);
  }

  Uint8List save() {
    if (!complete) throw StateError('Page count unfinished');
    final key = _key.codeUnits;
    final data = Uint32List(2 + key.length + _chapters.length * 3 + count);
    data[0] = _version;
    data[1] = key.length;
    data.setAll(2, key);
    var i = 2 + key.length;
    for (final c in _chapters) {
      data[i++] = c.languages!;
      data[i++] = c.length!;
      data[i++] = c.pages;
      data.setRange(i, i + c.pages, c.offsets);
      i += c.pages;
    }
    return data.buffer.asUint8List();
  }

  void _restore(Uint8List saved) {
    if (saved.length % 4 != 0 || saved.length < 8) return;
    if (saved.offsetInBytes % 4 != 0) saved = Uint8List.fromList(saved);
    final data = Uint32List.sublistView(saved);
    final key = _key;
    if (data[0] != _version ||
        data[1] != key.length ||
        data.length < key.length + 2) {
      return;
    }
    for (var i = 0; i < key.length; i++) {
      if (data[2 + i] != key.codeUnitAt(i)) return;
    }
    final restored = <_Starts>[];
    var i = 2 + key.length;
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
        _Starts()
          ..languages = languages
          ..length = length
          ..pages = pages
          ..offsets = offsets
          ..complete = true,
      );
      i += pages;
    }
    if (i == data.length) _chapters.setAll(0, restored);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
