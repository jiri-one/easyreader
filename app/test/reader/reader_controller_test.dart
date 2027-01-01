import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/epub/epub.dart';
import 'package:easyreader/layout/page_style.dart';
import 'package:easyreader/library/book_store.dart';
import 'package:easyreader/reader/page_cache.dart';
import 'package:easyreader/reader/reader_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Future<void> paint(WidgetTester tester) async {
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a turn consumes a prepared page, persists after paint and crosses chapters',
    (tester) async {
      final r = TestReader();
      final c = r.controller;
      await c.layout(normal);
      expect(r.pages.length, 1);
      expect(c.pageCount, 10);
      await paint(tester);
      expect(r.builds, 1);
      expect(r.pages.length, 2);
      expect(c.pageNumber, 1);
      expect(c.pageCount, 6);
      expect(c.pageOf(const LinkTarget(1, 'anchor')), 5);
      expect(r.store.last!.position, BookPosition.start);
      await c.turn(-1);
      expect(c.pageNumber, 1);
      final turn = c.turn(1);
      expect(c.page, r.pages.last);
      await turn;
      expect(r.pages.length, 2);
      expect(r.pages.first.disposed, true);
      expect(r.store.last!.position, BookPosition.start);
      await paint(tester);
      expect(r.store.last!.position, r.book.second);
      expect(r.store.last!.progress, closeTo(1 / 3, 1e-8));
      await c.turn(1);
      await paint(tester);
      await c.turn(1);
      expect(c.position, const BookPosition(1, 0));
      await c.turn(-1);
      expect(c.position, r.book.third);
      await c.end();
      await c.turn(1);
      await paint(tester);
      expect(c.percent, 100);
      expect(r.store.last!.progress, 1);
      expect(c.position, const BookPosition(2, 0));
    },
  );

  testWidgets('the page in a chapter follows turns and jumps', (tester) async {
    final r = TestReader();
    final c = r.controller;
    await c.layout(normal);
    await paint(tester);
    final places = [c.inChapter];
    while (c.pageNumber < c.pageCount) {
      await c.turn(1);
      await paint(tester);
      places.add(c.inChapter);
    }
    expect(places, [
      for (final count in [3, 2, 1])
        for (var number = 1; number <= count; number++)
          (number: number, count: count),
    ]);
    await c.jump(const LinkTarget(1, 'anchor'));
    expect(c.inChapter, (number: 2, count: 2));
    await c.turn(-1);
    await c.turn(-1);
    expect(c.inChapter, (number: 3, count: 3));
    await paint(tester);
  });

  testWidgets('a jump, reflow or close drops waiting turns', (tester) async {
    final r = TestReader();
    final c = r.controller;
    await c.layout(normal);
    await paint(tester);
    for (final action in ['jump', 'reflow', 'close']) {
      await c.jump(const LinkTarget(1));
      final slow = Completer<void>();
      r.beforeLayout = (p) async {
        if (p.chapter == 0 && p.offset > 0) await slow.future;
      };
      final turns = [c.turn(-1), c.turn(1)];
      switch (action) {
        case 'jump':
          await c.home();
        case 'reflow':
          await c.layout(
            PageStyle(
              family: normal.family,
              fontSize: 22,
              hyphenate: false,
              size: normal.size,
            ),
          );
        case 'close':
          c.dispose();
          r.controller = r.create();
      }
      final page = c.page;
      slow.complete();
      await Future.wait(turns);
      expect(c.page, page, reason: action);
      expect(c.failure, isNull);
    }
  });

  testWidgets('a failed save can be retried without another turn', (
    tester,
  ) async {
    final r = TestReader();
    final c = r.controller;
    await c.layout(normal);
    await paint(tester);
    final path = '${r.directory.path}/books.json';
    final obstacle = Directory('$path.new')..createSync();
    await c.turn(1);
    await paint(tester);
    obstacle.deleteSync();
    expect(BookStore(JsonFile(path)).last!.position, BookPosition.start);
    c.flush();
    expect(BookStore(JsonFile(path)).last!.position, r.book.second);
  });

  testWidgets(
    'a link, font changes and page jumps preserve the original anchor',
    (tester) async {
      final r = TestReader();
      final c = r.controller;
      await c.layout(normal);
      await paint(tester);
      await c.jump(const LinkTarget(1, 'anchor'));
      final original = c.page!.start;
      expect(original, greaterThan(0));
      expect(c.position, const BookPosition(1, 120));
      await c.layout(
        PageStyle(
          family: normal.family,
          fontSize: 30,
          hyphenate: false,
          size: normal.size,
        ),
      );
      expect(c.page!.start, isNot(original));
      expect(c.page!.start, lessThanOrEqualTo(c.position.offset));
      expect(c.page!.end, greaterThan(c.position.offset));
      expect(c.position, const BookPosition(1, 120));
      await c.layout(normal);
      expect(c.page!.start, original);
      await c.jumpToPage(3);
      expect(c.position, r.book.third);
      await c.jumpToPercent(100);
      expect(c.position, const BookPosition(2, 0));
      await c.back();
      expect(c.position, r.book.third);
      await c.back();
      expect(c.position, const BookPosition(1, 120));
      await c.back();
      expect(c.position, BookPosition.start);
      expect(c.canGoBack, false);
      await paint(tester);
      expect(r.builds, 1);
    },
  );

  testWidgets('a moved book restores its record and cached count by id', (
    tester,
  ) async {
    final r = TestReader();
    await r.controller.layout(normal);
    await paint(tester);
    await r.controller.jump(const LinkTarget(1, 'anchor'));
    r.controller.dispose();
    final moved = r.controller = r.create(path: 'new/book.epub');
    await moved.layout(normal);
    expect(moved.position, const BookPosition(1, 120));
    expect(moved.pageNumber, 5);
    expect(moved.counted, true);
    await paint(tester);
    expect(r.builds, 1);
    expect(r.store.byPath('book.epub'), isNull);
    expect(r.store.byPath('new/book.epub')!.position, moved.position);
    expect(r.store.last!.title, isNull);
    expect(DateTime.now().difference(r.store.last!.read!).inMinutes, 0);
    moved.dispose();
    final copy = r.create(path: '${r.directory.path}/books/1.epub');
    await copy.layout(normal);
    await paint(tester);
    expect(r.store.last!.title, 'The evening train');
    copy.dispose();
    r.book.id = 'other';
    final other = r.controller = r.create(path: 'new/book.epub');
    await other.layout(normal);
    expect(other.position, BookPosition.start);
    await paint(tester);
  });

  testWidgets('the place before a jump survives closing the book', (
    tester,
  ) async {
    final r = TestReader();
    await r.controller.layout(normal);
    await r.controller.turn(1);
    await r.controller.jump(const LinkTarget(1, 'anchor'));
    expect(r.controller.jumped, true);
    await paint(tester);
    r.controller.dispose();
    final c = r.controller = r.create();
    await c.layout(normal);
    expect(c.position, const BookPosition(1, 120));
    expect([c.canGoBack, c.jumped], [true, false]);
    await c.end();
    expect(c.jumped, true);
    await c.back();
    expect([c.canGoBack, c.jumped], [true, false]);
    await c.back();
    expect(c.position, r.book.second);
    expect(c.canGoBack, false);
    await c.end();
    expect(c.jumped, true);
    await paint(tester);
  });

  testWidgets('the way back ends where it leads to', (tester) async {
    for (final empty in [false, true]) {
      final r = TestReader();
      if (empty) r.book.chapters[0] = const Chapter(blocks: []);
      final c = r.controller;
      await c.layout(normal);
      await paint(tester);
      for (final arrive in [c.home, () => c.turn(-1), c.back]) {
        await c.jumpToPage(2);
        expect(c.canGoBack, true);
        await arrive();
        expect(c.position, BookPosition.start);
        expect(c.canGoBack, false);
      }
      await paint(tester);
    }
  });

  testWidgets('two places on one page are one step back', (tester) async {
    final r = TestReader();
    final c = r.controller;
    await c.layout(normal);
    await c.jump(const LinkTarget(1));
    await c.jump(const LinkTarget(1, 'anchor'));
    await c.end();
    await c.layout(
      PageStyle(
        family: normal.family,
        fontSize: 10,
        hyphenate: false,
        size: normal.size,
      ),
    );
    await c.back();
    expect(c.position, const BookPosition(1, 120));
    await c.back();
    expect(c.position, BookPosition.start);
    expect(c.canGoBack, false);
    await paint(tester);
  });

  testWidgets('the ten nearest places are saved', (tester) async {
    final r = TestReader();
    await r.controller.layout(normal);
    await r.controller.turn(1);
    for (var i = 0; i < 11; i++) {
      await r.controller.jump(LinkTarget((i + 1) % 3));
    }
    await paint(tester);
    final back = r.store.last!.back;
    expect(back.length, 10);
    expect(back, isNot(contains(r.book.second)));
  });

  testWidgets('a chapter that is gone is no way back', (tester) async {
    final r = TestReader();
    r.store.save(
      BookRecord(
        id: r.book.id,
        path: 'book.epub',
        position: r.book.third,
        progress: .1,
        back: [r.book.second, const BookPosition(3, 0)],
      ),
    );
    await r.controller.layout(normal);
    await r.controller.back();
    expect(r.controller.position, r.book.second);
    await paint(tester);
  });

  testWidgets('a jump is forgotten after fifty pages, also of two sessions', (
    tester,
  ) async {
    final r = TestReader();
    Future<void> read(int pages) async {
      for (var i = 0; i < pages; i++) {
        await r.controller.turn(i.isEven ? 1 : -1);
      }
      await paint(tester);
    }

    await r.controller.layout(normal);
    await read(60);
    await r.controller.jump(const LinkTarget(1));
    await read(30);
    r.controller.dispose();
    r.controller = r.create();
    await r.controller.layout(normal);
    await r.controller.jump(const LinkTarget(1));
    await read(19);
    expect(r.controller.canGoBack, true);
    await read(1);
    expect(r.controller.canGoBack, false);
    await r.controller.home();
    expect(r.controller.jumped, true);
    await paint(tester);
  });

  testWidgets('an estimate stays still until the final count', (tester) async {
    final r = TestReader()..counting = Completer<void>();
    final c = r.controller;
    await c.layout(normal);
    await paint(tester);
    expect(c.counted, false);
    expect(c.pageCount, 10);
    final index = c.index! as TestIndex;
    index.estimate = 100;
    final estimate = c.inChapter;
    index.notifyListeners();
    expect(c.pageCount, 10);
    expect(c.inChapter, estimate);
    await c.end();
    expect(c.percent, lessThan(100));
    expect(c.pageOf(const LinkTarget(0)), isNull);
    r.counting!.complete();
    await paint(tester);
    expect(c.counted, true);
    expect(c.pageCount, 6);
    expect(c.inChapter, (number: 1, count: 1));
    expect(c.percent, 100);
    expect(r.store.last!.progress, 1);
  });

  testWidgets('latest jump wins even when an older one finishes later', (
    tester,
  ) async {
    final r = TestReader();
    final c = r.controller;
    await c.layout(normal);
    await paint(tester);
    final slow = Completer<void>();
    r.beforeLayout = (p) async {
      if (p.chapter == 1) await slow.future;
    };
    final first = c.jump(const LinkTarget(1));
    await c.end();
    slow.complete();
    await first;
    expect(c.position, const BookPosition(2, 0));
    await c.back();
    expect(c.canGoBack, false);
    await paint(tester);
  });

  testWidgets('disposal during open closes the late handle exactly once', (
    tester,
  ) async {
    final r = TestReader();
    final pending = Completer<Book>();
    final c = r.controller = r.create(open: (_) => pending.future);
    final opening = c.layout(normal);
    c.dispose();
    r.controller = r.create();
    pending.complete(r.book);
    await opening;
    expect(r.book.closed, 1);
    expect(r.pages, isEmpty);
  });

  testWidgets('a failed jump closes the book and keeps the last good page', (
    tester,
  ) async {
    final r = TestReader();
    final c = r.controller;
    await c.layout(normal);
    await paint(tester);
    await c.turn(1);
    r.beforeLayout = (_) async => throw const EpubException('bad chapter');
    await c.end();
    expect(c.failure, ReaderFailure.broken);
    expect(c.book, isNull);
    expect(r.book.closed, 1);
    expect(r.pages.every((page) => page.disposed), isTrue);
    expect(r.store.last!.position, r.book.second);
    c.dispose();
    r.controller = r.create();
    expect(r.book.closed, 1);
  });

  testWidgets('a save after a failed jump keeps the way back', (tester) async {
    final r = TestReader();
    final c = r.controller;
    await c.layout(normal);
    await c.turn(1);
    await c.jump(const LinkTarget(1));
    final path = '${r.directory.path}/books.json';
    final obstacle = Directory('$path.new')..createSync();
    r.beforeLayout = (_) async => throw const EpubException('bad chapter');
    await c.end();
    obstacle.deleteSync();
    c.flush();
    expect(BookStore(JsonFile(path)).last!.back, [r.book.second]);
    await paint(tester);
  });

  for (final (error, failure) in [
    (const EpubException('drm', drm: true), ReaderFailure.protected),
    (const EpubException('broken'), ReaderFailure.broken),
    (
      const PathNotFoundException('book.epub', OSError()),
      ReaderFailure.missing,
    ),
  ]) {
    testWidgets('opening reports $failure without a progress record', (
      tester,
    ) async {
      final r = TestReader();
      final c = r.controller = r.create(open: (_) => throw error);
      await c.layout(normal);
      expect(c.failure, failure);
      expect(c.page, isNull);
      expect(r.store.last, isNull);
    });
  }

  test(
    'page cache keeps three styles per book and removes missing books',
    () async {
      final r = TestReader();
      final cache = PageCache(r.directory.path);
      final styles = [
        for (int n = 0; n < 4; n++)
          PageStyle(family: 'Písmo/${n + 1}', fontSize: 18, size: normal.size),
      ];
      for (final style in styles) {
        cache.write('one', style, Uint8List.fromList([42]));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(cache.read('one', styles[0]), isNull);
      for (final style in styles.skip(1)) {
        expect(cache.read('one', style), [42]);
      }
      final file = File('${r.directory.path}/two.epub')..createSync();
      r.store.save(
        BookRecord(
          id: 'two',
          path: file.path,
          position: BookPosition.start,
          progress: .1,
        ),
      );
      cache.write('two', normal, Uint8List.fromList([12]));
      await cache.removeMissingBooks(r.store, 'one');
      expect(cache.read('two', normal), [12]);
      file.deleteSync();
      await cache.removeMissingBooks(r.store, 'one');
      expect(cache.read('two', normal), isNull);
      expect(cache.read('one', styles.last), [42]);
    },
  );
}
