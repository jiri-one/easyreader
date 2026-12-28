import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/core/settings.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/layout/page.dart';
import 'package:easyreader/layout/page_style.dart';
import 'package:easyreader/library/book_store.dart';
import 'package:easyreader/reader/reader_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const normal = PageStyle(
  family: 'Literata',
  fontSize: 24,
  size: Size(600, 800),
);

class TestReader {
  TestReader({
    String text = 'whispered to me.\nA second line of text.',
    String? language = 'cs-CZ',
    String? bookLanguage = 'en',
  }) : book = TestBook(text, language, bookLanguage) {
    addTearDown(() {
      controller.dispose();
      settings.dispose();
      directory.deleteSync(recursive: true);
    });
  }

  final directory = (Directory(
    '../.ai/reader',
  )..createSync(recursive: true)).createTempSync('test-');
  final TestBook book;
  late final settings = Settings(JsonFile('${directory.path}/settings.json'));
  late final store = BookStore(JsonFile('${directory.path}/books.json'));
  late ReaderController controller = create();
  final pages = <TestPage>[];
  Completer<void>? counting;
  Future<void> Function(BookPosition)? beforeLayout;
  int builds = 0;
  bool link = false;

  ReaderController create({
    String path = 'book.epub',
    FutureOr<Book> Function(String)? open,
  }) => ReaderController(
    path: path,
    openBook: open ?? (_) => book,
    settings: settings,
    store: store,
    dataDirectory: directory.path,
    makePaginator: (book, style) => TestPaginator(this, style),
    makeIndex: (paginator, {saved}) =>
        TestIndex(paginator as TestPaginator, saved),
  );
}

class TestBook extends Fake implements Book {
  TestBook(this.text, this.textLanguage, this.language);
  String text;
  String? textLanguage;
  @override
  String? language;
  @override
  String title = 'The evening train';
  @override
  String id = 'book-id';
  @override
  int get chapterCount => lengths.length;
  final lengths = [3000, 2000, 1000];
  int closed = 0;
  @override
  void close() => closed++;
}

class TestPaginator implements Paginator {
  TestPaginator(this.reader, this.style) {
    starts = [
      for (int chapter = 0; chapter < book.chapterCount; chapter++)
        for (int offset = 0; offset < book.lengths[chapter]; offset += step)
          BookPosition(chapter, offset),
    ];
  }
  final TestReader reader;
  @override
  TestBook get book => reader.book;
  @override
  final PageStyle style;
  late final List<BookPosition> starts;
  int get step => style.fontSize <= 27 ? 1000 : 600;
  bool disposed = false;

  @override
  BookPosition pageStart(BookPosition position) =>
      starts.lastWhere((p) => p.compareTo(position) <= 0);
  @override
  Future<BookPosition> pageStartAsync(BookPosition position) async {
    await reader.beforeLayout?.call(position);
    return disposed ? BookPosition.start : pageStart(position);
  }

  @override
  PageLayout page(BookPosition start) {
    expectSync(disposed, isFalse);
    expectSync(starts, contains(start));
    final result = TestPage(this, start.chapter, start.offset);
    reader.pages.add(result);
    return result;
  }

  int _number(PageLayout page) =>
      starts.indexOf(BookPosition(page.chapter, page.start));
  @override
  BookPosition? next(PageLayout page) =>
      starts.elementAtOrNull(_number(page) + 1);
  @override
  BookPosition? previous(PageLayout page) {
    final n = _number(page);
    return n == 0 ? null : starts[n - 1];
  }

  @override
  BookPosition resolve(LinkTarget target) =>
      BookPosition(target.chapter, target.anchor == null ? 0 : 1400);
  @override
  void dispose() => disposed = true;
}

class TestIndex extends ChangeNotifier implements PageIndex {
  TestIndex(this.paginator, Uint8List? saved) {
    if (saved != null && saved.single == 42) complete = true;
  }
  final TestPaginator paginator;
  @override
  bool complete = false;
  int extra = 4;
  @override
  int get count => paginator.starts.length + (complete ? 0 : extra);
  @override
  int numberOf(BookPosition position) =>
      paginator.starts.indexOf(paginator.pageStart(position)) + 1;
  @override
  BookPosition? startOf(int number) =>
      complete ? paginator.starts.elementAtOrNull(number - 1) : null;
  @override
  Future<void> build() async {
    paginator.reader.builds++;
    await paginator.reader.counting?.future;
    if (paginator.disposed) return;
    complete = true;
    notifyListeners();
  }

  @override
  Uint8List save() => Uint8List.fromList([42]);
}

class TestPage extends Fake implements PageLayout {
  TestPage(this.paginator, this.chapter, this.start);
  final TestPaginator paginator;
  @override
  final int chapter;
  @override
  final int start;
  @override
  int get end => min(paginator.book.lengths[chapter], start + paginator.step);
  @override
  Future<void>? get images => null;
  bool disposed = false;
  int paints = 0;
  TextRange? selection;
  String get source => paginator.book.text;
  TextPainter? _painter;
  TextPainter get painter => _painter ??= TextPainter(
    text: TextSpan(
      text: source,
      style: TextStyle(
        fontFamily: paginator.style.family,
        fontSize: paginator.style.fontSize,
        height: paginator.style.lineHeight,
        color: Colors.black,
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.justify,
  )..layout(maxWidth: paginator.style.size.width);

  @override
  void paint(
    Canvas canvas, {
    TextRange selection = TextRange.empty,
    Offset origin = Offset.zero,
  }) {
    expectSync(disposed, isFalse);
    paints++;
    this.selection = selection;
    painter.paint(canvas, Offset.zero);
    if (selection.isValid) {
      for (final box in boxes(selection)) {
        canvas.drawRect(
          box,
          Paint()
            ..color = Colors.white
            ..blendMode = BlendMode.difference,
        );
      }
    }
  }

  @override
  List<Rect> boxes(TextRange range) => painter
      .getBoxesForSelection(
        TextSelection(
          baseOffset: range.start - start,
          extentOffset: range.end - start,
        ),
      )
      .map((box) => box.toRect())
      .toList();

  @override
  TextRange? wordAt(Offset point, {double slop = 0}) {
    if (point.dy > painter.height + slop) return null;
    final offset = painter
        .getPositionForOffset(point)
        .offset
        .clamp(0, source.length - 1);
    final word = painter.getWordBoundary(TextPosition(offset: offset));
    return TextRange(start: start + word.start, end: start + word.end);
  }

  @override
  LinkTarget? linkAt(Offset point, {double slop = 0}) =>
      paginator.reader.link ? const LinkTarget(1, 'anchor') : null;
  @override
  String text(TextRange range) =>
      source.substring(range.start - start, range.end - start);
  @override
  String? languageAt(int offset) => paginator.book.textLanguage;
  @override
  void dispose() {
    expectSync(disposed, isFalse);
    disposed = true;
    _painter?.dispose();
  }
}
