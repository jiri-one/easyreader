import 'dart:ui';

import 'package:easyreader/epub/model.dart';
import 'package:easyreader/layout/page_style.dart';
import 'package:easyreader/layout/widths.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('width tables stay bounded when a book uses many styles', () {
    const page = PageStyle(
      family: 'Ahem',
      fontSize: 10,
      size: Size(600, 800),
      italic: true,
    );
    final widths = Widths(page);
    final plain = widths.table(const InlineStyle());
    for (var i = 0; i < 100; i++) {
      final run = InlineStyle(
        scale: 1 + i / 100,
        bold: i.isOdd,
        italic: i % 3 == 0,
      );
      final table = widths.table(run);
      expect(table.advance('a', 0, 0, 1), closeTo(10 * run.scale, 0.02));
      expect(widths.bytes, lessThan(200000));
    }
    expect(widths.table(const InlineStyle()), same(plain));
    expect(face(page, const InlineStyle()).slant, FontStyle.italic);
    expect(face(page, const InlineStyle(italic: true)).slant, FontStyle.normal);
  });

  Future<void> load(String family, String file) => (FontLoader(
    family,
  )..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();

  Widths widths(String family) =>
      Widths(PageStyle(family: family, fontSize: 27, size: Size.zero));

  for (final family in ['Literata', 'AtkinsonHyperlegibleNext']) {
    test('$family measures the same in any order', () async {
      await load(family, family);
      const line = 'Čtyři officers’ efficient coffee – They ate Tři šálky.';
      final fresh = widths(family).table(const InlineStyle());
      final expected = [
        for (var i = 0; i < line.length; i++)
          fresh.advance(line, 0, i, line.length),
      ];
      final alphabet = String.fromCharCodes([
        for (var c = 0xa1; c < 0x500; c++) ...[c, 32],
      ]);
      for (final first in ['Contents', alphabet]) {
        final used = widths(family).table(const InlineStyle());
        for (var i = 0; i < first.length; i++) {
          used.advance(first, 0, i, first.length);
        }
        for (var i = 0; i < line.length; i++) {
          expect(
            used.advance(line, 0, i, line.length),
            closeTo(expected[i], 0.001),
          );
        }
      }
    });
  }

  test('the fingerprint follows every face of a family', () async {
    await load('Changing', 'Literata');
    final regular = widths('Changing').fingerprint;
    expect(widths('Changing').fingerprint, regular);
    await load('Changing', 'Literata-Italic');
    expect(widths('Changing').fingerprint, isNot(regular));
  });

  for (final family in ['Literata', 'NotoSerif', 'Bitter']) {
    test('pair advances agree with $family paragraphs', () async {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/fonts/$family.ttf'))
            ..addFont(rootBundle.load('assets/fonts/$family-Italic.ttf')))
          .load();
      for (final size in [20.0, 80 / 3, 320 / 9, 160 / 3]) {
        for (final italic in [true, false]) {
          final style = PageStyle(
            family: family,
            fontSize: size,
            italic: italic,
            size: const Size(650, 860),
          );
          final font = face(style, const InlineStyle());
          double drawn(String line, {double tracking = 0}) {
            final p =
                (ParagraphBuilder(ParagraphStyle())
                      ..pushStyle(ink(font, tracking: tracking))
                      ..addText(line))
                    .build()
                  ..layout(const ParagraphConstraints(width: 10000));
            final width = p.longestLine;
            p.dispose();
            return width;
          }

          final table = Widths(style).table(const InlineStyle());
          final other = Widths(style).table(const InlineStyle());
          const prefix = 'Na jaře z Prahy vypluly lodě plné cestujících.';
          other.advance(prefix, 0, 0, prefix.length);
          for (final line in [
            'AVATAR First of all, the quiet office.',
            'The quick brown fox jumped over the lazy dog.',
            'Příliš žluťoučký kůň úpěl ďábelské ódy.',
            'To byly těžké chvíle v malé obci.',
            'Waterfall with many waffles and five flowers',
            'Differences in efficiency and difficult affairs',
            'After the first fire, fifty profitable finds.',
            'The travelling salesman thought it quite different',
            'a\u00a0b “very good” test.',
          ]) {
            final whole = drawn(line);
            var width = 0.0;
            var reordered = 0.0;
            for (var i = 0; i < line.length; i++) {
              width += table.advance(line, 0, i, line.length);
              reordered += other.advance(line, 0, i, line.length);
            }
            expect(width, reordered, reason: 'Batch order changed $line');
            final reason = '$family $size italic=$italic $line';
            expect(width, closeTo(whole, 0.5), reason: reason);
            expect(
              drawn(line, tracking: 0.5),
              closeTo(whole + line.length / 2, 0.01),
              reason: reason,
            );
          }
        }
      }
    });
  }
}
