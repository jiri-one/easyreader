import 'dart:typed_data';
import 'dart:ui';

import 'package:easyreader/epub/model.dart';
import 'package:easyreader/layout/page.dart';
import 'package:easyreader/layout/page_style.dart';
import 'package:flutter_test/flutter_test.dart';

import 'book.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  PageLayout open(Paginator p) {
    final page = p.page(BookPosition.start);
    addTearDown(p.dispose);
    addTearDown(page.dispose);
    return page;
  }

  test(
    'greedy breaks hold punctuation, NBSP and short Czech and Slovak words',
    () {
      int first(String text, double width, [String? lang]) => open(
        pages(Blocks()..add(text), width: width, height: 10, language: lang),
      ).end;

      expect(first('abc d efg', 50), 6);
      expect(first('abc d\u00a0efg', 50), 4);
      expect(first('abc d\u200befg', 50), 6);
      expect(first('abc\u200b\u200b def', 50), 6);
      expect(first('abc-def', 50), 4);
      expect(first('abc—def', 50), 4);
      expect(first('abc\nxyz', 50), 4);
      expect(first('abcdefghijkl', 50), 5);
      expect(first('abcdef.gh', 60), 5);
      expect(first('一二三，四', 30), 2);
      for (final language in ['cs', 'sk', 'cs-cz', 'sk-sk']) {
        for (final letter in 'ksvzouaiKSVZOUAI'.split('')) {
          expect(first('abc $letter def', 50, language), 4);
        }
      }
    },
  );

  test(
    'hyphen belongs to the displayed prefix and never to selected text',
    () async {
      final p = pages(
        Blocks()..add('an afternoon'),
        width: 70,
        height: 10,
        language: 'en',
      );
      await p.pageStartAsync(BookPosition.start);
      final first = open(p);
      expect(first.end, 5);
      expect(first.boxes(range(3, 5)).single.width, closeTo(30, 0.01));
      expect(first.text(first.wordAt(const Offset(45, 5))!), 'afternoon');
      final second = p.page(p.next(first)!);
      addTearDown(second.dispose);
      expect(second.text(second.wordAt(const Offset(5, 5))!), 'afternoon');
    },
  );

  test('block margins collapse and disappear on a new page', () {
    final b = Blocks()
      ..add('abc', style: const BlockStyle(top: 2, bottom: 0.8))
      ..add('def', style: const BlockStyle(top: 1.2, bottom: 3))
      ..add('ghi', style: const BlockStyle(top: 2));
    final p = pages(b, height: 40);
    final page = open(p);
    expect(page.boxes(range(0, 7)), [
      rectMoreOrLessEquals(const Rect.fromLTWH(0, 0, 30, 10), epsilon: 0.01),
      rectMoreOrLessEquals(const Rect.fromLTWH(0, 22, 30, 10), epsilon: 0.01),
    ]);
    expect(page.end, 8);
    final next = p.page(p.next(page)!);
    addTearDown(next.dispose);
    expect(next.boxes(range(8, 11)).single.top, 0);
  });

  test('a gap never fills a page and marks a new scene at the top of one', () {
    for (final (style, top) in const [
      (BlockStyle(blank: 9, breakBefore: true), 0.0),
      (BlockStyle(blank: 9, keepWithNext: true), 0.0),
      (BlockStyle(blank: 9), 10.0),
    ]) {
      final p = pages(
        Blocks()
          ..add('body')
          ..add('next', style: style),
      );
      final second = p.page(p.next(open(p))!);
      addTearDown(second.dispose);
      expect(second.boxes(range(5, 9)).single.top, closeTo(top, 0.01));
    }
    final page = open(
      pages(
        Blocks()
          ..add('body', style: const BlockStyle(bottom: 1))
          ..add('next', style: const BlockStyle(top: 1, blank: 2)),
      ),
    );
    expect(page.boxes(range(5, 9)).single.top, closeTo(40, 0.01));
  });

  test('offsets of dropped empty lines belong to the page before them', () {
    const blank = BlockStyle(blank: 2);
    final p = pages(
      Blocks()
        ..add('one', dropped: 4, style: blank)
        ..add('two', dropped: 4, style: blank)
        ..add('three', dropped: 4, style: blank),
      height: 20,
    );
    final first = open(p);
    expect([first.start, first.end], [0, 12]);
    expect(first.boxes(range(4, 7)).single.top, 0);
    final second = p.page(p.next(first)!);
    addTearDown(second.dispose);
    expect([second.start, second.end], [12, 20]);
    expect(p.previous(second), BookPosition.start);
    for (final (offset, start) in const [(3, 0), (8, 0), (11, 0), (17, 12)]) {
      expect(p.pageStart(BookPosition(0, offset)).offset, start);
    }
  });

  test('a mark after the last text leads to the text or file after it', () {
    final chapter = Chapter(
      blocks:
          (Blocks()
                ..add('body')
                ..add('text', dropped: 3))
              .list,
      anchors: const {'last': 13, 'first': 0, 'gap': 6, 'inside': 10},
    );
    final p = Paginator(
      TestBook([chapter, chapter]),
      const PageStyle(family: 'Ahem', fontSize: 10, size: Size(100, 60)),
    );
    addTearDown(p.dispose);
    for (final (chapter, anchor, position) in const [
      (0, 'last', BookPosition(1, 0)),
      (0, 'first', BookPosition(0, 0)),
      (0, 'gap', BookPosition(0, 8)),
      (0, 'inside', BookPosition(0, 10)),
      (1, 'last', BookPosition(1, 13)),
    ]) {
      expect(p.resolve(LinkTarget(chapter, anchor)), position);
    }
  });

  test('keep heading with next line and honor explicit page breaks', () {
    final b = Blocks()
      ..add('body')
      ..add('title', style: const BlockStyle(keepWithNext: true))
      ..add('intro')
      ..add('again', style: const BlockStyle(breakBefore: true));
    final p = pages(b, height: 20);
    final first = open(p);
    expect(first.end, 5);
    final second = p.page(p.next(first)!);
    addTearDown(second.dispose);
    expect(second.end, 17);
    final large = open(pages(b));
    expect(large.end, 17);
    expect(large.boxes(range(0, 22)).length, 3);
  });

  test(
    'indent, side margins, centered and end alignment, preformatted spaces',
    () {
      final b = Blocks()
        ..add('abc def', style: const BlockStyle(indent: 1, left: 1, right: 2))
        ..add('line', style: const BlockStyle(align: BlockAlign.center))
        ..add('line', style: const BlockStyle(align: BlockAlign.end, right: 1))
        ..add('  x', style: const BlockStyle(preformatted: true));
      final page = open(pages(b));
      expect(page.boxes(range(0, 7)).map((r) => r.left), [20, 10]);
      expect(page.boxes(range(8, 12)).single.left, closeTo(30, 0.01));
      expect(page.boxes(range(13, 17)).single.left, closeTo(50, 0.01));
      expect(page.boxes(range(20, 21)).single.left, closeTo(20, 0.01));
    },
  );

  test('only ordinary non-final lines justify, within the stretch limit', () {
    final b = Blocks()..add('abc def abc def\nxyz uvw');
    final page = open(pages(b, width: 72));
    final boxes = page.boxes(range(0, 23));
    expect(boxes.map((b) => b.width.round()), [72, 70, 70]);
    for (final (width, justify, line) in const [
      (76.0, true, 76.0),
      (77.0, true, 70.0),
      (72.0, false, 70.0),
    ]) {
      final page = open(pages(b, width: width, justify: justify));
      expect(page.boxes(range(0, 7)).single.width, closeTo(line, 0.01));
      expect(page.boxes(range(3, 4)).single.width, lessThan(15));
    }
  });

  test('a row of blanks stretches as one space', () {
    final b = Blocks()..add('ab\u200b\u200b cd ef gh');
    final page = open(pages(b, width: 88));
    for (final (word, left) in [(0, 0.0), (5, 34.0), (8, 68.0)]) {
      final box = page.boxes(range(word, word + 2)).single;
      expect(box.left, closeTo(left, 0.01));
    }
  });

  test('joined letters are never spaced', () {
    final b = Blocks()..add('ابج دهو ابج');
    expect(
      open(pages(b, width: 74)).boxes(range(0, 7)).single.width,
      closeTo(74, 0.01),
    );
    expect(
      open(pages(b, width: 76)).boxes(range(0, 7)).single.width,
      closeTo(70, 0.01),
    );
  });

  test(
    'tightening gaps admits a whole word without stretching a final line',
    () {
      final b = Blocks()..add('ab cd ef gh');
      final page = open(pages(b, width: 78));
      expect(page.boxes(range(0, 8)).single.width, closeTo(78, 0.01));
      expect(page.boxes(range(9, 11)).single.width, closeTo(20, 0.01));
      final ragged = open(pages(b, width: 78, justify: false));
      expect(ragged.boxes(range(0, 8)).length, 2);
    },
  );

  test('word spacing widens every gap between words and moves the breaks', () {
    final b = Blocks()..add('ab cd\u00a0ef gh');
    PageLayout spaced(double width, {bool justify = false}) =>
        open(pages(b, width: width, justify: justify, wordSpacing: 1.5));
    expect(spaced(130).boxes(range(0, 11)).single.width, closeTo(125, 0.01));
    expect(spaced(120).boxes(range(0, 11)).length, 2);
    final justified = spaced(98.3, justify: true);
    for (final gap in [2, 5]) {
      final box = justified.boxes(range(gap, gap + 1)).single;
      expect(box.width, closeTo(18.85, 0.01));
    }
    final code = Blocks()
      ..add('a  b', style: const BlockStyle(preformatted: true));
    expect(
      open(pages(code, wordSpacing: 2)).boxes(range(0, 4)).single.width,
      closeTo(40, 0.01),
    );
  });

  test('a line justifies exactly with a gap before punctuation', () {
    final page = open(pages(Blocks()..add('ab ! cd ef'), width: 75));
    expect(page.boxes(range(0, 7)).single.width, closeTo(75, 0.01));
  });

  test('links and whole words are addressed in chapter positions', () {
    const link = LinkTarget(0, 'n');
    final b = Blocks()
      ..add('one')
      ..add(
        'a two’s!',
        language: 'sk',
        runs: const [
          TextRun(2, InlineStyle()),
          TextRun(7, InlineStyle(link: link, underline: true)),
          TextRun(8, InlineStyle()),
        ],
      );
    final page = open(pages(b, language: 'cs'));
    expect(page.wordAt(const Offset(15, 15)), isNull);
    expect(page.wordAt(const Offset(14, 15), slop: 16), range(4, 5));
    expect(page.wordAt(const Offset(16, 15), slop: 16), range(6, 11));
    expect(page.wordAt(const Offset(50, 36), slop: 16), range(6, 11));
    expect(page.wordAt(const Offset(50, 37), slop: 16), isNull);
    expect(page.wordAt(const Offset(15, 5)), range(0, 3));
    expect(page.wordAt(const Offset(50, 15)), range(6, 11));
    expect(
      page.wordAt(const Offset(400, 200), slop: double.infinity),
      range(6, 11),
    );
    expect(page.linkAt(const Offset(40, 15)), (target: link, offset: 6));
    expect(page.linkAt(const Offset(75, 15)), isNull);
    expect(page.linkAt(const Offset(75, 15), slop: 6)?.target, link);
    expect(page.languageAt(0), 'cs');
    expect(page.languageAt(8), 'sk');
    expect(page.text(range(0, 11)), 'one\na two’s');
    expect(page.boxes(range(0, 11)), [
      rectMoreOrLessEquals(const Rect.fromLTWH(0, 0, 30, 10), epsilon: 0.01),
      rectMoreOrLessEquals(const Rect.fromLTWH(0, 10, 70, 10), epsilon: 0.01),
    ]);
  });

  test('gaps before punctuation are as wide as the others', () {
    for (final (spacing, room, width) in [
      (0.7, 112.0, 108.0),
      (0.7, 300.0, 108.0),
      (2.0, 300.0, 160.0),
    ]) {
      final page = open(
        pages(Blocks()..add('ab ! cd ? ef'), width: room, wordSpacing: spacing),
      );
      expect(page.boxes(range(0, 12)).single.width, closeTo(width, 0.01));
    }
  });

  test('linked numbers are text unless they are attached to a word', () {
    const link = InlineStyle(link: LinkTarget(0, 'n'));
    const noted = InlineStyle(link: LinkTarget(0, 'n'), note: true);
    final page = open(
      pages(
        Blocks()..add(
          'see 12 or Part: 18 a[1] biv (3) p\u202f7\u200b8',
          runs: const [
            TextRun(4, InlineStyle()),
            TextRun(6, link),
            TextRun(10, InlineStyle()),
            TextRun(18, link),
            TextRun(20, InlineStyle()),
            TextRun(23, link),
            TextRun(25, InlineStyle()),
            TextRun(27, noted),
            TextRun(29, InlineStyle()),
            TextRun(30, link),
            TextRun(34, InlineStyle()),
            TextRun(35, link),
            TextRun(36, InlineStyle()),
            TextRun(37, link),
          ],
        ),
        width: 400,
      ),
    );
    expect(page.text(range(0, 37)), 'see 12 or Part: 18 a b (3) p\u202f78');
    expect(page.text(range(16, 18)), '18');
  });

  test('marks of notes stay out of words and selected text', () {
    const link = LinkTarget(0, 'n');
    const raised = InlineStyle(shift: TextShift.superscript);
    final b = Blocks()
      ..add(
        'one1 m2 H2O 23rd',
        runs: const [
          TextRun(3, InlineStyle()),
          TextRun(4, InlineStyle(shift: TextShift.superscript, link: link)),
          TextRun(6, InlineStyle()),
          TextRun(7, raised),
          TextRun(9, InlineStyle()),
          TextRun(10, InlineStyle(shift: TextShift.subscript)),
          TextRun(14, InlineStyle()),
          TextRun(16, raised),
        ],
      );
    final page = open(pages(b, width: 200));
    TextRange? word(int offset) => page.wordAt(
      page.boxes(range(offset, offset + 1)).single.center,
      slop: 10,
    );
    expect([word(0), word(3)], [range(0, 3), range(0, 3)]);
    expect([word(5), word(8)], [range(5, 6), range(8, 11)]);
    expect([word(12), word(14)], [range(12, 16), range(12, 16)]);
    expect(page.text(range(0, 16)), 'one m2 H2O 23rd');
  });

  test('a passage takes in the quotes and punctuation around it', () {
    const text = 'He said (“Don’t go!”), "Why?" and left—again. „Dobře.“';
    final page = open(pages(Blocks()..add(text), width: 1000));
    for (final (from, to, passage) in const [
      ('Don’t', 'go', '(“Don’t go!”),'),
      ('Why', 'Why', '"Why?"'),
      ('and', 'left', 'and left'),
      ('Dobře', 'Dobře', '„Dobře.“'),
      ('He', 'said', 'He said'),
    ]) {
      final words = range(text.indexOf(from), text.indexOf(to) + to.length);
      expect(page.text(page.withPunctuation(words)), passage);
    }
  });

  test('a passage reaches the punctuation behind a note', () {
    const runs = [
      TextRun(6, InlineStyle()),
      TextRun(7, InlineStyle(link: LinkTarget(0, 'n'), note: true)),
      TextRun(14, InlineStyle()),
      TextRun(15, InlineStyle(link: LinkTarget(0, 'n'), note: true)),
      TextRun(20, InlineStyle()),
    ];
    final page = open(
      pages(Blocks()..add('“Ready1?” Later2 on.', runs: runs), width: 1000),
    );
    expect(page.withPunctuation(range(1, 6)), range(0, 9));
    expect(page.withPunctuation(range(10, 15)), range(10, 15));
  });

  test('a word joiner keeps a word together and out of the lookup', () {
    final page = open(pages(Blocks()..add('co\u2060operate')));
    final word = page.wordAt(const Offset(5, 5))!;
    expect(word, range(0, 10));
    expect(page.text(word), 'cooperate');
  });

  test('a picture on its own leads to its link', () {
    const link = LinkTarget(0, 'n');
    const image = InlineImage('image', width: 20, height: 10);
    final page = open(
      Paginator(
        TestBook(
          [
            const Chapter(
              blocks: [ImageBlock(0, BlockStyle(), image, link: link)],
            ),
          ],
          dimensions: (20, 10),
        ),
        const PageStyle(family: 'Ahem', fontSize: 10, size: Size(100, 60)),
      ),
    );
    expect(page.linkAt(const Offset(50, 5)), (target: link, offset: 0));
  });

  test('a note is read without leaving the chapter of its mark', () {
    const mark = InlineStyle(
      shift: TextShift.superscript,
      link: LinkTarget(1, 'n'),
    );
    final text = Blocks()
      ..add('Word1', runs: const [TextRun(4, InlineStyle()), TextRun(5, mark)]);
    final notes = Chapter(
      blocks: (Blocks()..add('1 Text')).list,
      anchors: const {'n': 0},
      parts: const {'n': (start: 0, end: 7, own: true)},
    );
    final book = TestBook([text.chapter, notes]);
    final paginator = Paginator(
      book,
      const PageStyle(family: 'Ahem', fontSize: 10, size: Size(100, 60)),
    );
    final page = open(paginator);
    final note = paginator.note(page, page.linkAt(const Offset(45, 5))!)!;
    expect(note.text.single.$1, 'Text');
    expect((note.start, note.end), (4, 5));
    paginator.page(BookPosition.start).dispose();
    expect(book.reads, [0, 1]);
  });

  test(
    'small caps, superscript and subscript leave the line box unchanged',
    () {
      final b = Blocks()
        ..add(
          'aAb2b3',
          runs: const [
            TextRun(3, InlineStyle(smallCaps: true)),
            TextRun(4, InlineStyle(shift: TextShift.superscript)),
            TextRun(5, InlineStyle(strikethrough: true)),
            TextRun(6, InlineStyle(shift: TextShift.subscript)),
          ],
        );
      final page = open(pages(b));
      expect(
        page.boxes(range(0, 6)).single,
        rectMoreOrLessEquals(const Rect.fromLTWH(0, 0, 50, 10), epsilon: 0.01),
      );
      expect(page.text(range(0, 6)), 'aAb2b3');
    },
  );

  test('emergency breaks preserve grapheme clusters', () {
    final b = Blocks()..add('a\u0301b🪴👨‍👩‍👧‍👦');
    final p = pages(b, width: 10, height: 10);
    final first = open(p);
    final ends = [first.end];
    var next = p.next(first);
    while (next != null) {
      final page = p.page(next);
      ends.add(page.end);
      next = p.next(page);
      page.dispose();
    }
    expect(ends, [2, 3, 5, b.end]);
  });

  test('adjacent words invert with the entire space and line box', () async {
    final page = open(pages(Blocks()..add('one two')));
    final pixels = await snapshot(page, selection: range(0, 7));
    expect(pixels.getUint8(4 * 35), 0);
    expect(pixels.getUint8(4 * (900 + 35)), 0);
    expect(pixels.getUint8(4 * (1000 + 35)), 255);
    expect(pixels.getUint8(4 * (500 + 5)), 255);
  });

  test(
    'cover and inline pictures preserve aspect ratio and fit their boxes',
    () async {
      final recorder = PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff000000), BlendMode.src);
      final picture = recorder.endRecording();
      final bitmap = await picture.toImage(40, 20);
      final bytes = await bitmap.toByteData(format: ImageByteFormat.png);
      picture.dispose();
      bitmap.dispose();
      const image = InlineImage('image', width: 20, height: 30);
      const style = PageStyle(
        family: 'Ahem',
        fontSize: 10,
        lineHeight: 1,
        size: Size(100, 60),
      );
      PageLayout render(Chapter chapter) => open(
        Paginator(
          TestBook(
            [chapter],
            bytes: Uint8List.sublistView(bytes!),
            dimensions: (40, 20),
          ),
          style,
        ),
      );
      final cover = render(
        const Chapter(blocks: [ImageBlock(0, BlockStyle(), image)]),
      );
      expect(cover.images, isNotNull);
      await cover.images;
      final pixels = await snapshot(cover);
      expect(pixels.getUint8(4 * 450), 255);
      expect(pixels.getUint8(4 * 550), 0);
      expect(pixels.getUint8(4 * 5499), 0);
      expect(pixels.getUint8(4 * 5500), 255);
      final b = Blocks()..add('a\ufffcb', images: {1: image});
      final inline = render(b.chapter);
      await inline.images;
      expect(inline.boxes(range(2, 3)).single.left, closeTo(30, 0.01));
      final pending = render(b.chapter);
      pending.dispose();
      await pending.images;
    },
  );
}

Future<ByteData> snapshot(
  PageLayout page, {
  TextRange selection = TextRange.empty,
}) async {
  final recorder = PictureRecorder();
  page.paint(Canvas(recorder), selection: selection);
  final picture = recorder.endRecording();
  final image = await picture.toImage(100, 60);
  final pixels = await image.toByteData();
  image.dispose();
  picture.dispose();
  return pixels!;
}
