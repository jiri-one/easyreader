import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/core/settings.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/epub/note.dart';
import 'package:easyreader/layout/page.dart';
import 'package:easyreader/layout/page_style.dart';
import 'package:easyreader/library/book_store.dart';
import 'package:easyreader/reader/reader_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../layout/book.dart' as layout;

const normal = PageStyle(
  family: 'Literata',
  fontSize: 24,
  hyphenate: false,
  size: Size(600, 800),
);

class TestReader {
  TestReader({
    String text = 'whispered to me.\nA second line of text.',
    String? language = 'cs-CZ',
    String? bookLanguage = 'en',
  }) : book = TestBook(text, language, bookLanguage) {
    settings.hyphenate = false;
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
    makeIndex: (paginator, {saved}) => TestIndex(this, paginator, saved),
  );
}

class TestBook extends layout.TestBook {
  TestBook(String text, String? language, String? bookLanguage)
    : super(
        [
          (layout.Blocks()
                ..add(text, language: language)
                ..add('second', style: const BlockStyle(breakBefore: true))
                ..add('third', style: const BlockStyle(breakBefore: true)))
              .chapter,
          Chapter(
            blocks: (layout.Blocks()..add('row\n' * 43)).list,
            anchors: const {'anchor': 120},
          ),
          (layout.Blocks()..add('end')).chapter,
        ],
        language: bookLanguage,
        toc: const [
          TocEntry('One', LinkTarget(0)),
          TocEntry('Two', LinkTarget(1)),
          TocEntry('Three', LinkTarget(2)),
        ],
      );

  BookPosition get second => BookPosition(0, chapters.first.blocks[1].start);
  BookPosition get third => BookPosition(0, chapters.first.blocks[2].start);
  @override
  String title = 'The evening train';
  @override
  String id = 'book-id';
  int closed = 0;
  @override
  void close() => closed++;
}

class TestPaginator extends Paginator {
  TestPaginator(this.reader, PageStyle style) : super(reader.book, style);
  final TestReader reader;

  @override
  Future<BookPosition> pageStartAsync(BookPosition position) async {
    await reader.beforeLayout?.call(position);
    return super.pageStartAsync(position);
  }

  @override
  PageLayout page(BookPosition start) {
    final result = TestPage(this, super.page(start));
    reader.pages.add(result);
    return result;
  }

  @override
  BookPosition? next(PageLayout page) => super.next((page as TestPage).layout);

  @override
  Note? note(PageLayout page, PageLink link) =>
      super.note((page as TestPage).layout, link);
}

class TestIndex extends PageIndex {
  TestIndex(this.reader, Paginator paginator, Uint8List? saved)
    : super(paginator, saved: saved);
  final TestReader reader;
  int estimate = 10;
  @override
  int get count => complete ? super.count : estimate;
  @override
  Future<void> build() async {
    reader.builds++;
    await reader.counting?.future;
    await super.build();
  }
}

class TestPage extends Fake implements PageLayout {
  TestPage(this.paginator, this.layout);
  final TestPaginator paginator;
  final PageLayout layout;
  bool disposed = false;
  int paints = 0;
  TextRange? selection;
  @override
  int get chapter => layout.chapter;
  @override
  int get start => layout.start;
  @override
  int get end => layout.end;
  @override
  Chapter get content => layout.content;
  @override
  Future<void>? get images => layout.images;
  @override
  void paint(
    Canvas canvas, {
    TextRange selection = TextRange.empty,
    Offset origin = Offset.zero,
  }) {
    expectSync(disposed, isFalse);
    paints++;
    this.selection = selection;
    layout.paint(canvas, selection: selection, origin: origin);
  }

  @override
  List<Rect> boxes(TextRange range) => layout.boxes(range);
  @override
  TextRange? wordAt(Offset point, {double slop = 0}) =>
      layout.wordAt(point, slop: slop);
  @override
  TextRange withPunctuation(TextRange range) => layout.withPunctuation(range);
  @override
  PageLink? linkAt(Offset point, {double slop = 0}) =>
      layout.linkAt(point, slop: slop);
  @override
  String text(TextRange range) => layout.text(range);
  @override
  String? languageAt(int offset) => layout.languageAt(offset);
  @override
  void dispose() {
    expectSync(disposed, isFalse);
    disposed = true;
    layout.dispose();
  }
}
