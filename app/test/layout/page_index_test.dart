import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:easyreader/epub/model.dart';
import 'package:easyreader/layout/page.dart';
import 'package:easyreader/layout/page_style.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';

import 'book.dart';

const style = PageStyle(family: 'Ahem', fontSize: 10, size: Size(134, 58));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'every position belongs to exactly one page in every direction',
    () async {
      await (FontLoader(
        'Literata',
      )..addFont(rootBundle.load('assets/fonts/Literata.ttf'))).load();
      final random = Random(27);
      const words = [
        'a',
        'tomorrow',
        'two',
        'enormous',
        'yellow',
        's',
        'krásným',
        'překvapením',
        'se',
        'to',
        'jaru',
        'dovolil',
        'Člověk',
        'hyphenation',
        'question?',
        'long–term',
        'one\u00a0two',
        'many\nbreaks',
        '🌿',
        'na\u0301pad',
      ];
      final chapters = List.generate(4, (c) {
        final b = Blocks();
        for (var i = 0; i < 18; i++) {
          final text = List.generate(
            3 + random.nextInt(45),
            (_) => words[random.nextInt(words.length)],
          ).join(' ');
          b.add(
            text,
            style: BlockStyle(
              top: random.nextDouble(),
              bottom: random.nextDouble(),
              left: random.nextDouble(),
              indent: random.nextDouble(),
              keepWithNext: i % 7 == 1,
              breakBefore: i % 13 == 0,
            ),
            language: c.isOdd ? 'cs' : 'en',
          );
        }
        return b.chapter;
      });
      final book = TestBook(chapters);
      for (final font in ['Ahem', 'Literata']) {
        final style = PageStyle(
          family: font,
          fontSize: 10,
          size: const Size(207, 96),
        );
        final p = Paginator(book, style);
        final index = PageIndex(p);
        var at = BookPosition.start;
        final positions = <BookPosition>[];
        final ends = <int>[];
        while (true) {
          expect(await p.pageStartAsync(at), at);
          final page = p.page(at);
          expect(page.start, at.offset);
          expect(page.end, greaterThan(page.start));
          expect(page.end, lessThanOrEqualTo(chapters[at.chapter].length));
          positions.add(at);
          ends.add(page.end);
          final next = p.next(page);
          if (next?.chapter != at.chapter) {
            expect(page.end, chapters[at.chapter].length);
            if (next != null) expect(next.offset, 0);
          } else {
            expect(next!.offset, page.end);
          }
          page.dispose();
          if (next == null) break;
          at = next;
        }
        expect(index.complete, isTrue);
        final fresh = Paginator(book, style);
        final counted = PageIndex(fresh);
        await counted.build();
        expect(counted.count, positions.length);
        expect(counted.save(), index.save());
        for (var i = positions.length - 1; i >= 0; i--) {
          final pos = positions[i];
          final page = fresh.page(pos);
          expect(page.end, ends[i]);
          expect(fresh.previous(page), i == 0 ? null : positions[i - 1]);
          expect(counted.startOf(i + 1), pos);
          for (var j = page.start; j < page.end; j++) {
            final point = BookPosition(pos.chapter, j);
            if (fresh.pageStart(point) != pos ||
                counted.numberOf(point) != i + 1) {
              fail('$point belongs to $pos');
            }
          }
          page.dispose();
        }
        final restored = Paginator(book, style);
        final cache = PageIndex(restored, saved: index.save());
        expect(cache.complete, isTrue);
        for (final i in List.generate(
          positions.length,
          (i) => i,
        )..shuffle(random)) {
          final start = await restored.pageStartAsync(
            BookPosition(positions[i].chapter, ends[i] - 1),
          );
          expect(start, positions[i]);
          final page = restored.page(start);
          expect(page.end, ends[i]);
          page.dispose();
        }
        cache.dispose();
        restored.dispose();
        counted.dispose();
        fresh.dispose();
        index.dispose();
        p.dispose();
      }
    },
  );

  test(
    'estimated numbers use chapter weights without opening chapters',
    () async {
      final book = TestBook([
        for (final n in [12, 80, 40]) (Blocks()..add('word ' * n)).chapter,
        const Chapter(blocks: []),
      ]);
      final p = Paginator(book, style);
      final index = PageIndex(p);
      expect(index.complete, isFalse);
      expect(index.count, greaterThan(book.chapterCount));
      expect(
        index.numberOf(const BookPosition(2, 0)),
        greaterThan(index.numberOf(const BookPosition(1, 0)) + 1),
      );
      expect(index.startOf(3), isNull);
      expect(book.reads, isEmpty);
      var notices = 0;
      index.addListener(() => notices++);
      await index.build();
      expect(notices, greaterThan(0));
      expect(index.complete, isTrue);
      expect(index.startOf(0), isNull);
      expect(index.startOf(index.count + 1), isNull);
      expect(index.startOf(index.count), const BookPosition(3, 0));
      expect(index.numberOf(index.startOf(index.count)!), index.count);
      index.dispose();
      p.dispose();
    },
  );

  test(
    'wrong layout, truncated and damaged page caches are discarded',
    () async {
      final book = TestBook([(Blocks()..add('one two ' * 100)).chapter]);
      final p = Paginator(book, style);
      final index = PageIndex(p);
      await index.build();
      final data = index.save();
      final wrong = Uint8List.fromList(data);
      wrong[0]++;
      final corrupt = Uint8List.fromList(data);
      corrupt.fillRange(corrupt.length - 4, corrupt.length, 0);
      for (final bad in [
        wrong,
        corrupt,
        data.sublist(0, 8),
        data.sublist(0, data.length - 2),
      ]) {
        final test = PageIndex(Paginator(book, style), saved: bad);
        expect(test.complete, isFalse);
        test.dispose();
      }
      for (final (fontSize, wordSpacing) in [(11.0, 1.0), (10.0, 1.1)]) {
        final other = PageStyle(
          family: 'Ahem',
          fontSize: fontSize,
          wordSpacing: wordSpacing,
          size: style.size,
        );
        final changed = PageIndex(Paginator(book, other), saved: data);
        expect(changed.complete, isFalse);
        changed.dispose();
      }
      index.dispose();
      p.dispose();
    },
  );

  test(
    'a large single chapter opens immediately and can be cancelled',
    () async {
      final b = Blocks()..add('one two three four five six ' * 75000);
      final p = pages(b);
      final index = PageIndex(p);
      final page = p.page(await p.pageStartAsync(BookPosition.start));
      expect(page.end, inInclusiveRange(1, 100));
      expect(index.complete, isFalse);
      final making = index.build();
      final seeking = p.pageStartAsync(BookPosition(0, b.end - 1));
      await Future<void>.delayed(Duration.zero);
      expect(index.complete, isFalse);
      page.dispose();
      index.dispose();
      p.dispose();
      await making;
      expect(await seeking, BookPosition.start);
    },
  );

  test(
    'a later language is loaded on demand and restored with the cache',
    () async {
      final book = TestBook([
        (Blocks()..add('single')).chapter,
        (Blocks()..add('an afternoon', language: 'en')).chapter,
      ], language: 'cs');
      const pageStyle = PageStyle(
        family: 'Ahem',
        fontSize: 10,
        lineHeight: 1,
        size: Size(70, 10),
      );
      final paginator = Paginator(book, pageStyle);
      final index = PageIndex(paginator);
      final first = paginator.page(
        await paginator.pageStartAsync(BookPosition.start),
      );
      expect(book.reads, [0]);
      final next = paginator.next(first)!;
      first.dispose();
      await index.build();
      final second = paginator.page(next);
      expect(second.end, 5);
      second.dispose();
      final restored = Paginator(book, pageStyle);
      final cache = PageIndex(restored, saved: index.save());
      expect(cache.startOf(3), const BookPosition(1, 5));
      final again = restored.page(await restored.pageStartAsync(next));
      expect(again.end, 5);
      again.dispose();
      cache.dispose();
      restored.dispose();
      index.dispose();
      paginator.dispose();
    },
  );

  test('anchor offsets are resolved before finding the containing page', () {
    final b = Blocks()..add('First second third fourth fifth ' * 10);
    final book = TestBook([
      Chapter(blocks: b.list, anchors: const {'target': 135}),
    ]);
    final p = Paginator(book, style);
    expect(
      p.resolve(const LinkTarget(0, 'target')),
      const BookPosition(0, 135),
    );
    expect(p.resolve(const LinkTarget(0, 'missing')), BookPosition.start);
    p.dispose();
  });
}
