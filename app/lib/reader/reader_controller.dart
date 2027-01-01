import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../core/settings.dart';
import '../epub/model.dart';
import '../epub/epub.dart';
import '../epub/note.dart';
import '../layout/page.dart';
import '../layout/page_style.dart';
import '../library/book_store.dart';
import 'page_cache.dart';

enum ReaderFailure { protected, missing, broken }

// Later, a return would only lose the page that is being read.
const _turnsToReturn = 50;

class ReaderController extends ChangeNotifier {
  ReaderController({
    required this.path,
    required this.openBook,
    required this.settings,
    required this.store,
    required this.dataDirectory,
    this.makePaginator = Paginator.new,
    this.makeIndex = PageIndex.new,
  }) : _cache = PageCache(dataDirectory);

  final String path;
  final FutureOr<Book> Function(String) openBook;
  final Settings settings;
  final BookStore store;
  final String dataDirectory;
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
  String? _unsavedBookId;
  String? _title;
  Completer<void>? _lastTurn;
  int _turns = 0;
  int _restored = 0;
  int _revision = 0;
  int _number = 1;
  int _count = 1;
  var _inChapter = (number: 1, count: 1);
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
  ({int number, int count}) get inChapter => _inChapter;
  bool get counted => _exact;
  double get progress => _exact ? _number / _count : min(.99, _number / _count);
  int get percent => min(_exact ? 100 : 99, 100 * _number ~/ _count);
  bool get canGoBack => _history.isNotEmpty;

  /// Back must lead out of a book that was opened after its last jump.
  bool get jumped => _history.length > _restored;

  Future<void> _open() async {
    final book = await openBook(path);
    if (_disposed) {
      book.close();
      return;
    }
    _book = book;
    if (path.startsWith('$dataDirectory/')) _title = book.title;
    if (book.chapterCount == 0) throw const EpubException('Empty book');
    final saved = store.byId(book.id);
    if (saved == null) return;
    bool exists(BookPosition place) => place.chapter < book.chapterCount;
    if (exists(saved.position)) _position = saved.position;
    _history.addAll(saved.back.where(exists));
    _restored = _history.length;
    _turns = saved.turns;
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
      final index = _index = makeIndex(
        paginator,
        saved: _cache.read(book.id, style),
      );
      final cached = index.complete;
      final start = await paginator.pageStartAsync(_position);
      if (_revision != revision) return;
      _ready = true;
      _show(paginator.page(start), anchor: _position);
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
        if (_unsavedBookId == null) _afterPaint(flush);
        _unsavedBookId = _book!.id;
        notifyListeners();
      }
      _cache.write(_book!.id, _style!, index.save());
    } on Exception {
      // A damaged later chapter must not prevent reading this one.
    }
  }

  int? pageOf(LinkTarget target) {
    if (!_exact || !_ready) return null;
    return _index!.numberOf(_paginator!.resolve(target));
  }

  Future<void> turn(int direction) async {
    if (!_ready || direction == 0) return;
    final previous = _lastTurn;
    final revision = previous == null ? ++_revision : _revision;
    Completer<void>? done;
    try {
      if (previous != null) {
        done = _lastTurn = Completer<void>();
        await previous.future;
        if (_revision != revision) return;
      }
      if (direction > 0 && _next != null) {
        _show(_next!, turn: 1);
        return;
      }
      final page = _page!;
      final paginator = _paginator!;
      BookPosition? start;
      if (direction < 0 && page.start == 0 && page.chapter > 0) {
        start = BookPosition(page.chapter - 1, 0x7fffffff);
      } else {
        start = direction > 0 ? paginator.next(page) : paginator.previous(page);
        if (start == null) return;
      }
      if (start.chapter != page.chapter) {
        done ??= _lastTurn = Completer<void>();
        start = await paginator.pageStartAsync(start);
        if (_revision != revision) return;
      }
      _show(paginator.page(start), turn: direction.sign);
    } catch (error) {
      if (_revision == revision) _fail(error);
    } finally {
      if (done != null) {
        if (_lastTurn == done) _lastTurn = null;
        done.complete();
      }
    }
  }

  Future<void> _prepare(PageLayout page) async {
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

  Note? note(PageLink link) {
    if (!_ready) return null;
    final page = _page!;
    try {
      return findNote(page.content, page.chapter, link.offset, _book!.chapter);
    } on Exception {
      // The jump to a damaged chapter reports it.
      return null;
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
    _lastTurn = null;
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
      _turns = 0;
      _show(destination, anchor: target);
    } catch (error) {
      if (_revision == revision) _fail(error);
    }
  }

  void _show(PageLayout layout, {BookPosition? anchor, int turn = 0}) {
    _page?.dispose();
    if (_next != layout) _next?.dispose();
    _next = null;
    _page = layout;
    _position = anchor != null && anchor.offset < layout.end
        ? anchor
        : BookPosition(layout.chapter, layout.start);
    _imagesReady = false;
    layout.images?.then((_) {
      if (_page == layout) {
        _imagesReady = true;
        notifyListeners();
      }
    }).ignore();
    _numbers(turn);
    if (turn != 0 && ++_turns > _turnsToReturn) _history.clear();
    _restored = min(_restored, _history.length);
    _unsavedBookId = _book!.id;
    notifyListeners();
    _afterPaint(() {
      if (_page != layout) return;
      flush();
      if (_ready) unawaited(_prepare(layout));
    });
  }

  void _numbers([int turn = 0]) {
    final index = _index!;
    if (turn != 0 && (_exact || !index.complete)) {
      _number = max(1, _number + turn);
      _count = max(_number, _count);
    } else {
      _exact = index.complete;
      _count = max(1, index.count);
      _number = index.numberOf(_position).clamp(1, _count);
    }
    _inChapter = index.inChapter(_page!);
  }

  void _afterPaint(VoidCallback action) {
    SchedulerBinding.instance.endOfFrame.then((_) {
      if (!_disposed) action();
    });
  }

  void flush() {
    final id = _unsavedBookId;
    if (id == null) return;
    try {
      store.save(
        BookRecord(
          id: id,
          path: path,
          position: _position,
          progress: progress,
          back: _history.sublist(max(0, _history.length - 10)),
          turns: _turns,
          title: _title,
          read: DateTime.now(),
        ),
      );
      _unsavedBookId = null;
    } on FileSystemException {
      // The next flush can retry even after the book has closed.
    }
  }

  void _fail(Object error) {
    _failure = switch (error) {
      EpubException(drm: true) => ReaderFailure.protected,
      PathNotFoundException() => ReaderFailure.missing,
      _ => ReaderFailure.broken,
    };
    _close();
    notifyListeners();
  }

  void _releaseLayout() {
    _lastTurn = null;
    _next?.dispose();
    _next = null;
    _index?.dispose();
    _index = null;
    _paginator?.dispose();
    _paginator = null;
  }

  void _close() {
    _ready = false;
    ++_revision;
    flush();
    _page?.dispose();
    _page = null;
    _releaseLayout();
    _book?.close();
    _book = null;
    _history.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _close();
    super.dispose();
  }
}
