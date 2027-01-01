import 'dart:async';
import 'dart:io';

import 'package:easyreader/core/settings.dart';
import 'package:easyreader/core/units.dart';
import 'package:easyreader/epub/epub.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/platform/host.dart';
import 'package:easyreader/reader/note_panel.dart';
import 'package:easyreader/reader/reader_gestures.dart';
import 'package:easyreader/translate/easydict.dart';
import 'package:easyreader/reader/reader_menu.dart';
import 'package:easyreader/reader/reader_page.dart';
import 'package:easyreader/reader/status_line.dart';
import 'package:easyreader/translate/translation_panel.dart';
import 'package:easyreader/ui/button.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/book.dart' show Blocks;
import '../translate/fake_dictionary.dart';
import '../ui/test_app.dart';
import 'fakes.dart';

const viewport = Size(674, 896);
const ratio = 1.875;
const right = Offset(600, 400);
const left = Offset(80, 400);
const strip = Offset(100, 50);
const wait = Duration(milliseconds: 350);

class TestHost extends Host {
  int fullscreen = 0;
  bool installed = false;
  @override
  Future<bool> easyDictInstalled() async => installed;
  @override
  Future<void> toggleFullScreen() async => fullscreen++;
}

class Screen {
  Screen(this.reader);
  final TestReader reader;
  final dict = FakeDictionary();
  final host = TestHost();
  int books = 0;
  int reading = 0;
  int contents = 0;
  int settings = 0;
  int opened = 0;
  int get number => reader.controller.pageNumber;
  TestPage get page => reader.controller.page! as TestPage;
  Offset point(int start, int end) {
    final margin = millimetres(reader.settings.margin);
    return page.boxes(TextRange(start: start, end: end)).first.center +
        Offset(margin, margin);
  }

  Future<void> show(
    WidgetTester tester, {
    bool hint = false,
    String locale = 'en',
  }) async {
    tester.view.devicePixelRatio = ratio;
    tester.view.physicalSize = viewport * ratio;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    reader.settings.hintShown = !hint;
    await tester.pumpWidget(
      testApp(
        ReaderPage(
          controller: reader.controller,
          easyDict: dict,
          host: host,
          onBooks: () => books++,
          onReading: () async {
            reading++;
          },
          onContents: (controller) async {
            contents++;
          },
          onSettings: () async {
            settings++;
            reader.settings.fontSize += 2;
          },
          onOpened: () => opened++,
        ),
        language: locale,
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'a tap on either half acts on release, a swipe on recognition only once',
    (tester) async {
      final s = Screen(TestReader());
      await s.show(tester);
      final tap = await tester.startGesture(right);
      expect(s.number, 1);
      await tap.up();
      expect(s.number, 2);
      await tester.tapAt(left);
      expect(s.number, 1);
      final swipe = await tester.startGesture(right);
      await swipe.moveBy(const Offset(-35, 3));
      expect(s.number, 2);
      await swipe.moveBy(const Offset(-200, 4));
      await swipe.up();
      expect(s.number, 2);
      await tester.dragFrom(left, const Offset(250, 0));
      expect(s.number, 1);
      await tester.sendEventToBinding(
        const PointerScrollEvent(position: right, scrollDelta: Offset(0, 20)),
      );
      expect(s.number, 2);
      await tester.sendEventToBinding(
        const PointerScrollEvent(position: right, scrollDelta: Offset(0, -20)),
      );
      expect(s.number, 1);
    },
  );

  testWidgets(
    'one tap paints one page in one frame and the book edge stays idle',
    (tester) async {
      final s = Screen(TestReader());
      await s.show(tester);
      await tester.tapAt(left);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.tapAt(right);
      expect(s.number, 2);
      await tester.pump();
      expect(s.page.paints, 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'top strip and down gesture open the menu, outside tap closes without turning',
    (tester) async {
      final s = Screen(TestReader());
      await s.show(tester);
      expect(find.byType(ReaderMenu), findsNothing);
      await tester.tapAt(strip);
      await tester.pump();
      expect(find.text(s.reader.book.title), findsOneWidget);
      expect(find.text('Books'), findsOneWidget);
      await tester.tapAt(right);
      await tester.pump();
      expect(s.number, 1);
      expect(find.byType(ReaderMenu), findsNothing);
      await tester.dragFrom(left, const Offset(0, 50));
      await tester.pump();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(s.settings, 1);
      expect(s.page.paginator.style.fontSize, points(14));
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      expect(s.number, 2);
      expect(find.byType(ReaderMenu), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(s.books, 1);
    },
  );

  testWidgets(
    'holding near a word inverts it at 350 ms and shows results on release',
    (tester) async {
      final s = Screen(TestReader());
      await s.show(tester);
      await tester.longPressAt(right);
      expect(s.dict.lookups, isEmpty);
      expect(s.number, 1);
      final gap = s.point(9, 10) - const Offset(2, 0);
      final g = await tester.startGesture(gap);
      await tester.pump(const Duration(milliseconds: 349));
      expect(s.dict.lookups, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(s.dict.lookups, [('whispered', 'cs')]);
      expect(s.page.selection, const TextRange(start: 0, end: 9));
      expect(find.byType(TranslationPanel), findsNothing);
      await g.up();
      await tester.pumpAndSettle();
      final panel = find.byType(TranslationPanel);
      expect(panel, findsOneWidget);
      expect(tester.getBottomLeft(panel).dy, closeTo(896, .1));
      await tester.tapAt(right);
      await tester.pump();
      expect(panel, findsNothing);
      expect(s.page.selection, TextRange.empty);
      expect(s.number, 1);
    },
  );

  testWidgets(
    'dragging selects whole words with their punctuation and waits for release',
    (tester) async {
      final s = Screen(TestReader(language: null, bookLanguage: 'cs-cz'));
      await s.show(tester);
      final g = await tester.startGesture(s.point(0, 9));
      await tester.pump(wait);
      for (final (from, to, end) in [(13, 15, 16), (0, 9, 9), (19, 24, 25)]) {
        await g.moveTo(s.point(from, to));
        await tester.pump();
        expect(s.page.selection, TextRange(start: 0, end: end));
      }
      expect(s.dict.translations, isEmpty);
      await g.up();
      await tester.pumpAndSettle();
      expect(s.dict.lookups, [('whispered', 'cs')]);
      expect(s.dict.translations, [
        ('whispered to me.', 'cs'),
        ('A second', 'cs'),
      ]);
      expect(
        find.textContaining('Machine translation', findRichText: true),
        findsOneWidget,
      );
    },
  );

  for (final (language, book, from) in [
    (null, null, null),
    ('ces', 'en', 'cs'),
    (null, 'CZE_CZ', 'cs'),
    ('eng-US', 'cs', 'en'),
  ]) {
    testWidgets('a selection in $language with book language $book', (
      tester,
    ) async {
      final s = Screen(TestReader(language: language, bookLanguage: book));
      await s.show(tester);
      final g = await tester.startGesture(s.point(0, 9));
      await tester.pump(wait);
      await g.moveTo(s.point(10, 12));
      await g.up();
      await tester.pumpAndSettle();
      expect(s.dict.lookups, [('whispered', from ?? 'en')]);
      expect(s.dict.translations, [('whispered to', from)]);
    });
  }

  testWidgets(
    'long selections stay visible above or below a paged translation',
    (tester) async {
      final s = Screen(TestReader(text: 'word\n' * 24));
      await s.show(tester);
      for (final (first, last) in [(0, 15), (9, 20)]) {
        final gesture = await tester.startGesture(
          s.point(last * 5, last * 5 + 4),
        );
        await tester.pump(wait);
        await gesture.moveTo(s.point(first * 5, first * 5 + 4));
        await gesture.up();
        await tester.pumpAndSettle();
        final panel = tester.getRect(find.byType(TranslationPanel));
        final book = tester.renderObject<RenderBox>(
          find.descendant(
            of: find.byType(ReaderGestures).first,
            matching: find.byType(CustomPaint),
          ),
        );
        final selection = TextRange(start: first * 5, end: last * 5 + 4);
        expect(s.page.selection, selection);
        for (final box in s.page.boxes(selection)) {
          final visible = Rect.fromPoints(
            book.localToGlobal(box.topLeft),
            book.localToGlobal(box.bottomRight),
          );
          expect(panel.overlaps(visible), isFalse);
        }
        await tester.longPressAt(
          book.localToGlobal(s.page.boxes(selection).first.center),
        );
        await tester.pumpAndSettle();
        expect(find.byType(TranslationPanel), findsOneWidget);
        expect(
          s.page.selection,
          TextRange(start: first * 5, end: first * 5 + 4),
        );
        await tester.tapAt(left);
        await tester.pumpAndSettle();
        expect(find.byType(TranslationPanel), findsNothing);
      }
    },
  );

  testWidgets(
    'a second finger cancels taps, swipes and a selection already started',
    (tester) async {
      final s = Screen(TestReader());
      await s.show(tester);
      final first = await tester.startGesture(right);
      final second = await tester.startGesture(left);
      await first.moveBy(const Offset(-200, 0));
      await second.up();
      await first.up();
      expect(s.number, 1);
      final hold = await tester.startGesture(s.point(0, 9));
      await tester.pump(wait);
      final cancel = await tester.startGesture(left);
      await hold.up();
      await cancel.up();
      await tester.pump();
      expect(find.byType(TranslationPanel), findsNothing);
      expect(s.page.selection, TextRange.empty);
      expect(s.number, 1);
    },
  );

  testWidgets(
    'long lower-half results page above the word and keys leave the book in place',
    (tester) async {
      final text = '${'line\n' * 16}whispered to me.';
      final s = Screen(
        TestReader(text: text, language: null, bookLanguage: null),
      );
      s.dict.answer = const Lookup(text: 'word', from: 'en', to: 'cs');
      s.dict.onTranslate = (text) async => 'dlouhý překlad ' * 200;
      await s.show(tester);
      final p = text.indexOf('whispered');
      await tester.longPressAt(s.point(p, p + 9));
      await tester.pumpAndSettle();
      expect(s.dict.lookups, [('whispered', 'en')]);
      expect(tester.getTopLeft(find.byType(TranslationPanel)).dy, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      expect(find.textContaining(RegExp('^2/')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(TranslationPanel),
          matching: find.textContaining(RegExp('^1/')),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(TranslationPanel), findsNothing);
      expect(s.number, 1);
      expect(s.books, 0);
    },
  );

  testWidgets(
    'a page key dismisses a single result and repeats cannot turn the book',
    (tester) async {
      final s = Screen(TestReader());
      await s.show(tester);
      await tester.longPressAt(s.point(0, 9));
      await tester.pumpAndSettle();
      const key = LogicalKeyboardKey.audioVolumeDown;
      await tester.sendKeyDownEvent(key);
      await tester.pump();
      expect(find.byType(TranslationPanel), findsNothing);
      expect(s.page.selection, TextRange.empty);
      await tester.sendKeyRepeatEvent(key);
      await tester.sendKeyUpEvent(key);
      expect(s.number, 1);
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(s.number, 2);
    },
  );

  testWidgets('an outside swipe or wheel at either end closes only the panel', (
    tester,
  ) async {
    final s = Screen(TestReader());
    s.dict.answer = const Lookup(text: 'word', from: 'en', to: 'cs');
    s.dict.onTranslate = (_) async => 'dlouhý překlad ' * 200;
    await s.show(tester);
    await tester.longPressAt(s.point(0, 9));
    await tester.pumpAndSettle();
    final panel = find.byType(TranslationPanel);
    await tester.drag(panel, const Offset(120, 0));
    await tester.pump();
    expect(panel, findsOneWidget);
    await tester.dragFrom(left, const Offset(120, 0));
    await tester.pump();
    expect(panel, findsNothing);
    expect(s.number, 1);
    await tester.longPressAt(s.point(0, 9));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(panel, findsOneWidget);
    await tester.sendEventToBinding(
      const PointerScrollEvent(position: right, scrollDelta: Offset(0, 20)),
    );
    await tester.pump();
    expect(panel, findsNothing);
    expect(s.number, 1);
  });

  testWidgets('keys, swipes and taps cross a slow chapter in order', (
    tester,
  ) async {
    final s = Screen(TestReader());
    await s.show(tester);
    final c = s.reader.controller;
    await c.jump(const LinkTarget(1));
    await tester.pumpAndSettle();
    final slow = Completer<void>();
    s.reader.beforeLayout = (_) => slow.future;
    final pages = <int>[];
    c.addListener(() => pages.add(c.pageNumber));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.dragFrom(left, const Offset(100, 0));
    await tester.tapAt(right);
    expect(pages, isEmpty);
    slow.complete();
    await tester.pumpAndSettle();
    expect(pages, [3, 2, 1, 2]);
    expect(s.reader.pages.last.start, s.reader.book.third.offset);
  });

  testWidgets('a jump drops a held key repeat', (tester) async {
    final s = Screen(TestReader());
    await s.show(tester);
    const key = LogicalKeyboardKey.pageDown;
    await tester.sendKeyDownEvent(key);
    await tester.sendKeyRepeatEvent(key);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(key);
    expect(s.number, 1);
  });

  testWidgets(
    'held keys advance once per frame and release discards a pending repeat',
    (tester) async {
      final s = Screen(TestReader());
      await s.show(tester);
      const key = LogicalKeyboardKey.pageDown;
      await tester.sendKeyDownEvent(key);
      expect(s.number, 2);
      for (int i = 0; i < 8; i++) {
        await tester.sendKeyRepeatEvent(key);
      }
      expect(s.number, 2);
      await tester.pump();
      expect(s.number, 3);
      await tester.sendKeyRepeatEvent(key);
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
      expect(s.number, 3);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(s.number, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(s.number, 3);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(s.number, 2);
    },
  );

  testWidgets(
    'link, Android back, escape and contents shortcuts respect the navigation order',
    (tester) async {
      final s = Screen(TestReader());
      s.reader.book.chapters[0] =
          (Blocks()..add(
                'Note',
                runs: const [
                  TextRun(4, InlineStyle(link: LinkTarget(1, 'anchor'))),
                ],
              ))
              .chapter;
      await s.show(tester);
      final box = s.page.boxes(const TextRange(start: 0, end: 4)).first;
      final link = s.point(0, 4);
      await tester.tapAt(link - Offset(box.width / 2 + 2, 0));
      await tester.pump();
      expect(find.byType(ReaderMenu), findsOneWidget);
      await tester.tapAt(right);
      await tester.pump();
      await tester.tapAt(link);
      await tester.pumpAndSettle();
      expect(s.number, 3);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.pumpAndSettle();
      expect(s.contents, 1);
      await tester.tapAt(strip);
      await tester.pump();
      // An unhandled Back key comes again as a request to leave the route.
      final handled = await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.escape,
      );
      expect(handled, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ReaderMenu), findsNothing);
      expect(s.number, 3);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(s.number, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(s.books, 1);
    },
  );

  Screen annotated(String note, {int line = 0, String link = ''}) {
    final s = Screen(TestReader());
    final at = line * 5 + 4;
    final text = '${'word\n' * line}word2$link${'\nword' * (15 - line)}';
    const mark = InlineStyle(
      shift: TextShift.superscript,
      link: LinkTarget(1, 'n'),
    );
    final notes = (Blocks()..add('2 $note')).list;
    s.reader.book.chapters
      ..[0] =
          (Blocks()..add(
                text,
                runs: [
                  TextRun(at, const InlineStyle()),
                  TextRun(at + 1, mark),
                  if (link.isNotEmpty) ...[
                    TextRun(at + 2, const InlineStyle()),
                    TextRun(
                      at + 1 + link.length,
                      const InlineStyle(link: LinkTarget(2)),
                    ),
                  ],
                  TextRun(text.length, const InlineStyle()),
                ],
              ))
              .chapter
      ..[1] = Chapter(
        blocks: notes,
        anchors: const {'n': 0},
        parts: {'n': (start: 0, end: notes.last.end, own: true, marker: null)},
      );
    return s;
  }

  testWidgets('a note opens over the page of its mark and leaves it in place', (
    tester,
  ) async {
    final s = annotated('A village with a market.');
    await s.show(tester, locale: 'cs');
    final page = s.page;
    final panel = find.byType(NotePanel);
    for (final close in [
      () => tester.tapAt(right),
      () => tester.binding.handlePopRoute(),
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      () => tester.sendKeyEvent(LogicalKeyboardKey.pageDown),
      () => tester.tap(find.byIcon(Icons.close)),
    ]) {
      await tester.tapAt(s.point(4, 5));
      await tester.pump();
      expect(panel, findsOneWidget);
      expect(find.text('Poznámka 2'), findsOneWidget);
      expect(
        find.text('A village with a market.', findRichText: true),
        findsOneWidget,
      );
      expect(tester.getBottomLeft(panel).dy, closeTo(viewport.height, .1));
      expect(s.page.selection, const TextRange(start: 4, end: 5));
      await close();
      await tester.pump();
      expect(panel, findsNothing);
      expect(s.page.selection, TextRange.empty);
    }
    expect(s.page, page);
    expect(s.reader.controller.canGoBack, isFalse);
    expect(s.books, 0);
  });

  testWidgets('a long note low on the page is read in pages above its mark', (
    tester,
  ) async {
    final s = annotated('village ' * 300, line: 15);
    await s.show(tester);
    final mark = s.point(15 * 5 + 4, 15 * 5 + 5);
    await tester.tapAt(mark);
    await tester.pump();
    final panel = find.byType(NotePanel);
    final rect = tester.getRect(panel);
    expect(rect.top, 0);
    expect(rect.bottom, lessThan(mark.dy));
    Future<void> press(LogicalKeyboardKey key, String page) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(
        find.descendant(
          of: panel,
          matching: find.textContaining(RegExp('^$page')),
        ),
        findsOneWidget,
      );
    }

    await press(LogicalKeyboardKey.pageDown, '2/');
    await press(LogicalKeyboardKey.home, '1/');
    await press(LogicalKeyboardKey.end, r'(\d+)/\1$');
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(panel, findsNothing);
    expect(s.number, 1);
  });

  for (final (place, taps) in [
    ('the mark of a note', const {15: 'note', 17: null}),
    ('another link', const {5: 'page', 15: null}),
    ('a mark and a link', const {14: 'note', 22: 'page'}),
  ]) {
    testWidgets('a tap beside $place can miss it by a little', (tester) async {
      final s = annotated(
        'A village with a market.',
        line: 8,
        link: place == 'a mark and a link' ? ' word' : '',
      );
      final chapters = s.reader.book.chapters;
      if (place == 'another link') {
        final Chapter(:blocks, :anchors) = chapters[1];
        chapters[1] = Chapter(blocks: blocks, anchors: anchors);
      }
      await s.show(tester);
      const mark = TextRange(start: 8 * 5 + 4, end: 8 * 5 + 5);
      final center = s.point(mark.start, mark.end);
      final half = s.page.boxes(mark).single.width / 2;
      for (final MapEntry(key: gap, value: opens) in taps.entries) {
        await tester.tapAt(center + Offset(half + gap, 0));
        await tester.pumpAndSettle();
        expect(find.byType(NotePanel), findsExactly(opens == 'note' ? 1 : 0));
        expect(s.reader.controller.canGoBack, opens == 'page');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });
  }

  testWidgets('holding a word over an open note translates it', (tester) async {
    final s = annotated('A village with a market.');
    await s.show(tester);
    await tester.tapAt(s.point(4, 5));
    await tester.pump();
    await tester.longPressAt(s.point(5, 9));
    await tester.pumpAndSettle();
    expect(find.byType(NotePanel), findsNothing);
    expect(find.byType(TranslationPanel), findsOneWidget);
  });

  testWidgets('the menu returns from a jump, even after closing the book', (
    tester,
  ) async {
    final r = TestReader();
    final s = Screen(r);
    await s.show(tester);
    final back = find.widgetWithText(EinkButton, 'Back');
    await tester.tapAt(strip);
    await tester.pump();
    expect(back, findsNothing);
    await tester.tapAt(right);
    for (final reopened in [false, true]) {
      await r.controller.jump(const LinkTarget(1, 'anchor'));
      await tester.pumpAndSettle();
      expect(s.number, 5);
      if (reopened) {
        final closed = r.controller;
        r.controller = r.create();
        await s.show(tester);
        closed.dispose();
        expect(s.number, 5);
        await tester.binding.handlePopRoute();
        expect(s.books, 1);
      }
      await tester.tapAt(strip);
      await tester.pump();
      expect(tester.getTopLeft(back).dx, 0);
      expect(
        tester.getSize(back),
        tester.getSize(find.widgetWithText(EinkButton, 'Contents')),
      );
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(s.number, 1);
      expect(find.byType(ReaderMenu), findsNothing);
      expect(r.controller.canGoBack, isFalse);
    }
  });

  testWidgets('Back leaves a book that failed after a jump', (tester) async {
    final s = Screen(TestReader());
    await s.show(tester);
    final c = s.reader.controller;
    await c.jump(const LinkTarget(1));
    s.reader.beforeLayout = (_) async => throw const EpubException('bad');
    await c.end();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    expect(s.books, 1);
  });

  testWidgets('the last letter of a slanted line reaches into the margin', (
    tester,
  ) async {
    final font = rootBundle.load('assets/fonts/Literata-Italic.ttf');
    await tester.runAsync((FontLoader('Slanted')..addFont(font)).load);
    final r = TestReader(text: 'half ' * 99);
    r.settings
      ..fontFamily = 'Slanted'
      ..italic = true;
    await Screen(r).show(tester);
    final boundary = find.ancestor(
      of: find.byType(ReaderPage),
      matching: find.byType(RepaintBoundary),
    );
    final pixels = await tester.runAsync(() async {
      final image = await tester
          .firstRenderObject<RenderRepaintBoundary>(boundary)
          .toImage();
      return image.toByteData();
    });
    final edge = (viewport.width - millimetres(r.settings.margin)).ceil();
    var dark = 0;
    for (var y = 0; y < viewport.height; y++) {
      for (var x = edge; x < viewport.width; x++) {
        final at = 4 * (y * viewport.width.toInt() + x);
        if (pixels!.getUint8(at) < 128) dark++;
      }
    }
    expect(dark, greaterThan(9));
  });

  testWidgets('the clock and the final page count do not repaint book text', (
    tester,
  ) async {
    final r = TestReader()..counting = Completer<void>();
    final s = Screen(r);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
    await s.show(tester);
    expect(find.textContaining(RegExp(r'^~1/\d$')), findsOneWidget);
    expect(find.text('~10%'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsOneWidget);
    final rendered = s.page.paints;
    r.counting!.complete();
    await tester.pumpAndSettle();
    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('16%'), findsOneWidget);
    expect(s.page.paints, rendered);
    await tester.pump(const Duration(minutes: 1));
    expect(s.page.paints, rendered);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 2));
    expect(tester.binding.hasScheduledFrame, false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    tester.platformDispatcher.alwaysUse24HourFormatTestValue = false;
    tester.binding.handleMetricsChanged();
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsOneWidget);
    expect(find.textContaining(RegExp('[AP]M')), findsNothing);
    r.settings
      ..showClock = false
      ..showChapter = false
      ..bookProgress = BookProgress.none
      ..margin = 0;
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(StatusLine), findsNothing);
    expect(s.page.paginator.style.size, viewport);
  });

  testWidgets('the bottom line keeps the clock, chapter and book in order', (
    tester,
  ) async {
    final r = TestReader();
    await Screen(r).show(tester);
    await r.controller.jump(const LinkTarget(1, 'anchor'));
    final clock = find.textContaining(RegExp(r'^\d\d:\d\d$'));
    for (final (progress, text) in [
      (BookProgress.percent, '83%'),
      (BookProgress.pages, '5/6'),
    ]) {
      r.settings.bookProgress = progress;
      await tester.pumpAndSettle();
      final line = tester.getRect(find.byType(StatusLine));
      expect(tester.getRect(clock).left, line.left);
      expect(
        tester.getCenter(find.text('2/2')).dx,
        closeTo(line.center.dx, .1),
      );
      expect(tester.getRect(find.text(text)).right, closeTo(line.right, .1));
    }
    r.settings.bookProgress = BookProgress.none;
    await tester.pumpAndSettle();
    expect(find.text('5/6'), findsNothing);
    expect(find.text('2/2'), findsOneWidget);
    r.settings.showChapter = false;
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsNothing);
    expect(clock, findsOneWidget);
  });

  testWidgets(
    'a new hold cancels the previous panel before its next paragraph',
    (tester) async {
      final s = Screen(TestReader());
      final pending = Completer<String>();
      s.dict.onTranslate = (_) => pending.future;
      await s.show(tester);
      final g = await tester.startGesture(s.point(0, 9));
      await tester.pump(wait);
      await g.moveTo(s.point(19, 24));
      await g.up();
      await tester.pumpAndSettle();
      expect(s.dict.translations.length, 1);
      await tester.longPressAt(s.point(10, 12));
      await tester.pumpAndSettle();
      expect(s.dict.cancelled, 1);
      expect(s.dict.lookups.last, ('to', 'cs'));
      pending.complete('late');
      await tester.pumpAndSettle();
      expect(s.dict.translations.length, 1);
      expect(find.textContaining('late', findRichText: true), findsNothing);
    },
  );

  testWidgets('an installed old dictionary needs an update', (tester) async {
    final s = Screen(TestReader());
    s.host.installed = true;
    s.dict.failure = EasyDictFailure.notInstalled;
    await s.show(tester);
    await tester.longPressAt(s.point(0, 9));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Update it', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('the menu shows a long title in full above four equal buttons', (
    tester,
  ) async {
    final s = Screen(TestReader());
    s.reader.book.title = 'The very long title of this book ' * 4;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await s.show(tester);
    await tester.tapAt(strip);
    await tester.pumpAndSettle();
    final title = find.text(s.reader.book.title);
    expect(
      tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
      isFalse,
    );
    final rects = [
      for (final label in ['Books', 'In progress', 'Contents', 'Settings'])
        tester.getRect(find.widgetWithText(EinkButton, label)),
    ];
    for (final (i, rect) in rects.indexed) {
      expect(rect.top, greaterThanOrEqualTo(tester.getRect(title).bottom));
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(rect.width, closeTo(rects.first.width, .01));
      expect(rect.left, closeTo(i * rect.width, .01));
    }
    await tester.tap(find.text('In progress'));
    await tester.pumpAndSettle();
    expect(find.text('In progress'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pumpAndSettle();
    expect(s.reading, 2);
  });

  testWidgets('the bottom line can wait for a tap at the bottom edge', (
    tester,
  ) async {
    const bottom = Offset(600, 880);
    final s = Screen(TestReader());
    await s.show(tester);
    final height = s.page.paginator.style.size.height;
    await tester.tapAt(bottom);
    await tester.pumpAndSettle();
    expect(s.number, 2);

    s.reader.settings.statusOnTap = true;
    await tester.pumpAndSettle();
    expect(find.byType(StatusLine), findsNothing);
    expect(s.page.paginator.style.size.height, greaterThan(height + 20));
    final read = s.number;
    await tester.tapAt(bottom);
    await tester.pumpAndSettle();
    expect(find.text('$read/3'), findsOneWidget);
    await tester.tapAt(bottom);
    await tester.pumpAndSettle();
    expect(find.byType(StatusLine), findsNothing);
    expect(s.number, read);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pumpAndSettle();
    expect(find.byType(StatusLine), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect(find.byType(StatusLine), findsNothing);
    expect(s.number, read - 1);

    s.reader.settings
      ..showClock = false
      ..showChapter = false
      ..bookProgress = BookProgress.none;
    await tester.pumpAndSettle();
    await tester.tapAt(bottom);
    await tester.pumpAndSettle();
    expect(s.number, read);
  });

  testWidgets(
    'Android enters immersive mode and restores system bars when leaving',
    (tester) async {
      final calls = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          calls.add(call.arguments);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final s = Screen(TestReader());
      await s.show(tester);
      expect(calls.last, 'SystemUiMode.immersiveSticky');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.pumpAndSettle();
      expect(
        calls,
        containsAllInOrder([
          'SystemUiMode.immersiveSticky',
          'SystemUiMode.edgeToEdge',
          'SystemUiMode.immersiveSticky',
        ]),
      );
      await tester.pumpWidget(const SizedBox());
      expect(calls.last, 'SystemUiMode.edgeToEdge');
    },
  );

  testWidgets('a held page key only dismisses the hint', (tester) async {
    final s = Screen(TestReader());
    await s.show(tester, hint: true);
    const key = LogicalKeyboardKey.pageDown;
    await tester.sendKeyDownEvent(key);
    await tester.pumpAndSettle();
    expect(find.byType(ReaderHint), findsNothing);
    await tester.sendKeyRepeatEvent(key);
    await tester.sendKeyUpEvent(key);
    expect(s.number, 1);
  });

  testWidgets('first book shows the one-time hint', (tester) async {
    final s = Screen(TestReader());
    await s.show(tester, hint: true, locale: 'cs');
    expect(find.byType(ReaderHint), findsOneWidget);
    expect(s.reader.settings.hintShown, true);
    await tester.tap(find.text('Zavřít'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderHint), findsNothing);
    expect(s.number, 1);
  });

  testWidgets('a missing book offers a way back to the browser', (
    tester,
  ) async {
    final r = TestReader();
    r.controller = r.create(
      open: (_) => throw const PathNotFoundException('test', OSError()),
    );
    final s = Screen(r);
    await s.show(tester);
    expect(find.textContaining('no longer here'), findsOneWidget);
    await tester.tap(find.text('Books'));
    expect(s.books, 1);
  });

  testWidgets(
    'Linux shortcuts change layout, go to the ends and toggle fullscreen',
    (tester) async {
      final s = Screen(TestReader());
      await s.show(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      expect(s.host.fullscreen, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(s.number, 6);
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(s.number, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
      await tester.pumpAndSettle();
      expect(s.page.paginator.style.fontSize, points(12.5));
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pumpAndSettle();
      expect(s.page.paginator.style.fontSize, points(12));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
