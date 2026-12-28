import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../core/settings.dart';
import '../epub/model.dart';
import '../epub/epub.dart';
import '../layout/page.dart';
import '../layout/page_style.dart';
import '../library/book_store.dart';
import 'page_cache.dart';

enum ReaderFailure { protected, missing, broken }

class ReaderController extends ChangeNotifier {
  ReaderController({
    required this.path,
    required this.openBook,
    required this.settings,
    required this.store,
    required String dataDirectory,
    this.makePaginator = Paginator.new,
    this.makeIndex = PageIndex.new,
  }) : _cache = PageCache(dataDirectory);

  final String path;
  final FutureOr<Book> Function(String) openBook;
  final Settings settings;
  final BookStore store;
  final Paginator Function(Book, PageStyle) makePaginator;
  final PageIndex Function(Paginator, {Uint8List? saved}) makeIndex;
  final PageCache _cache;
  final _history = <BookPosition>[];
  late final Future<void> _opening = _open();
  Book? _book;
  Paginator? _paginator;
  PageIndex? _index;
  PageStyle? _style;
  PageLayout? _page;
  PageLayout? _next;
  ReaderFailure? _failure;
  BookPosition _position = BookPosition.start;
  BookRecord? _pendingSave;
  int _revision = 0;
  int _number = 1;
  int _count = 1;
  bool _exact = false;
  bool _ready = false;
  bool _disposed = false;
  bool _cleaned = false;
  bool _imagesReady = false;

  Book? get book => _book;
  PageLayout? get page => _page;
  bool get imagesReady => _imagesReady;
  PageIndex? get index => _index;
  ReaderFailure? get failure => _failure;
  BookPosition get position => _position;
  int get pageNumber => _number;
  int get pageCount => _count;
  bool get counted => _exact;
  double get progress => _exact ? _number / _count : min(.99, _number / _count);
  int get percent => min(_exact ? 100 : 99, 100 * _number ~/ _count);
  bool get canGoBack => _history.isNotEmpty;

  Future<void> _open() async {
    final book = await openBook(path);
    if (_disposed) {
      book.close();
      return;
    }
    _book = book;
    if (book.chapterCount == 0) throw const EpubException('Empty book');
    final byPath = store.byPath(path);
    final record = byPath?.id == book.id ? byPath : store.byId(book.id);
    final saved = record?.position;
    if (saved != null &&
        saved.chapter >= 0 &&
        saved.chapter < book.chapterCount &&
        saved.offset >= 0) {
      _position = saved;
    }
  }

  Future<void> layout(PageStyle style) async {
    if (_disposed || _style == style || _failure != null) return;
    final revision = ++_revision;
    _style = style;
    _ready = false;
    _releaseLayout();
    try {
      await _opening;
      if (_revision != revision) return;
      final book = _book!;
      final paginator = _paginator = makePaginator(book, style);
      final saved = _cache.read(book.id, style);
      try {
        _index = makeIndex(paginator, saved: saved);
      } on FormatException {
        _index = makeIndex(paginator);
      }
      final index = _index!;
      final cached = index.complete;
      final start = await paginator.pageStartAsync(_position);
      if (_revision != revision) return;
      _ready = true;
      final first = paginator.page(start);
      _show(first, _position.offset < first.end ? _position : start);
      _afterPaint(() {
        if (_index != index) return;
        if (!cached) unawaited(_countPages(index));
        if (!_cleaned) {
          _cleaned = true;
          unawaited(_cache.removeMissingBooks(store, book.id));
        }
      });
    } catch (error) {
      if (_revision == revision) _fail(error);
    }
  }

  Future<void> _countPages(PageIndex index) async {
    try {
      await index.build();
      if (_index != index || !index.complete) return;
      if (!_exact) {
        _numbers();
        _remember();
        notifyListeners();
      }
      _cache.write(_book!.id, _style!, index.save());
    } on Exception {
      // A damaged later chapter must not prevent reading this one.
    }
  }

  int? pageOf(LinkTarget target) {
    if (!_exact || !_ready) return null;
    final position = target.anchor == null
        ? BookPosition(target.chapter, 0)
        : _paginator!.resolve(target);
    return _index!.numberOf(position);
  }

  Future<void> turn(int direction) async {
    if (!_ready || direction == 0) return;
    final revision = ++_revision;
    final page = _page!;
    final paginator = _paginator!;
    try {
      if (direction > 0 && _next != null) {
        final next = _next!;
        _next = null;
        _show(next, BookPosition(next.chapter, next.start), turn: 1);
        return;
      }
      BookPosition? start;
      if (direction < 0 && page.start == 0 && page.chapter > 0) {
        start = await paginator.pageStartAsync(
          BookPosition(page.chapter - 1, 0x7fffffff),
        );
      } else {
        start = direction > 0 ? paginator.next(page) : paginator.previous(page);
        if (start == null) return;
        if (start.chapter != page.chapter) {
          start = await paginator.pageStartAsync(start);
        }
      }
      if (_revision == revision) {
        _show(paginator.page(start), start, turn: direction.sign);
      }
    } catch (error) {
      if (_revision == revision) _fail(error);
    }
  }

  Future<void> _prepare(PageLayout page) async {
    if (!_ready || _page != page) return;
    final paginator = _paginator!;
    try {
      var start = paginator.next(page);
      if (start == null) return;
      if (start.chapter != page.chapter) {
        start = await paginator.pageStartAsync(start);
      }
      if (_ready && _page == page) _next = paginator.page(start);
    } on Exception {
      // Report a bad page only when the reader turns to it.
    }
  }

  Future<void> jump(LinkTarget target) async {
    if (!_ready) return;
    try {
      await _go(_paginator!.resolve(target));
    } catch (error) {
      _fail(error);
    }
  }

  Future<void> jumpToPage(int number) async {
    if (!_ready || number < 1 || (_exact && number > _count)) return;
    final target = _index?.startOf(number);
    if (target != null) await _go(target);
  }

  Future<void> jumpToPercent(int percent) async {
    if (!_exact) return;
    await jumpToPage(max(1, (percent.clamp(0, 100) * _count / 100).ceil()));
  }

  Future<void> home() => _go(BookPosition.start);

  Future<void> end() async {
    if (!_ready) return;
    await _go(BookPosition(_book!.chapterCount - 1, 0x7fffffff));
  }

  Future<void> back() async {
    if (canGoBack) await _go(_history.last, returning: true);
  }

  Future<void> _go(BookPosition target, {bool returning = false}) async {
    if (!_ready) return;
    final revision = ++_revision;
    final paginator = _paginator!;
    try {
      final start = await paginator.pageStartAsync(target);
      if (_revision != revision) return;
      final destination = paginator.page(start);
      if (returning) {
        _history.removeLast();
      } else if (start != BookPosition(_page!.chapter, _page!.start)) {
        _history.add(_position);
      }
      _show(destination, target.offset < destination.end ? target : start);
    } catch (error) {
      if (_revision == revision) _fail(error);
    }
  }

  void _show(PageLayout layout, BookPosition anchor, {int turn = 0}) {
    _page?.dispose();
    _next?.dispose();
    _next = null;
    _page = layout;
    _position = anchor;
    _imagesReady = false;
    layout.images?.then((_) {
      if (_page == layout && !_disposed) {
        _imagesReady = true;
        notifyListeners();
      }
    }).ignore();
    if (turn != 0 && !_index!.complete) {
      _number = max(1, _number + turn);
      _count = max(_number, _count);
    } else {
      _numbers();
    }
    _remember();
    notifyListeners();
    _afterPaint(() => _prepare(layout));
  }

  void _numbers() {
    final index = _index!;
    _exact = index.complete;
    _count = max(1, index.count);
    _number = index.numberOf(_position).clamp(1, _count);
  }

  void _remember() {
    if (_pendingSave == null) _afterPaint(flush);
    _pendingSave = BookRecord(
      id: _book!.id,
      path: path,
      position: _position,
      progress: progress,
      opened: DateTime.now(),
    );
  }

  void _afterPaint(VoidCallback action) {
    SchedulerBinding.instance.endOfFrame.then((_) {
      if (!_disposed) action();
    });
  }

  void flush() {
    final record = _pendingSave;
    if (record == null) return;
    _pendingSave = null;
    try {
      store.save(record);
    } on FileSystemException {
      // Retry with the next page when storage becomes available.
    }
  }

  void _fail(Object error) {
    _failure = switch (error) {
      EpubException(drm: true) => ReaderFailure.protected,
      PathNotFoundException() => ReaderFailure.missing,
      _ => ReaderFailure.broken,
    };
    _ready = false;
    _releaseLayout();
    _page?.dispose();
    _page = null;
    notifyListeners();
  }

  void _releaseLayout() {
    _next?.dispose();
    _next = null;
    _index?.dispose();
    _index = null;
    _paginator?.dispose();
    _paginator = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _ready = false;
    ++_revision;
    flush();
    _page?.dispose();
    _page = null;
    _releaseLayout();
    _book?.close();
    super.dispose();
  }
}
