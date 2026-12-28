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
    for (var i = 0; i < 16; i++) {
      final run = InlineStyle(
        scale: 1 + i / 16,
        bold: i.isOdd,
        italic: i % 3 == 0,
      );
      final table = widths.table(run);
      expect(table.advance('a', 0, 0, 1), closeTo(10 * run.scale, 0.02));
      expect(widths.bytes, lessThan(2000000));
    }
    expect(face(page, const InlineStyle()).slant, FontStyle.italic);
    expect(face(page, const InlineStyle(italic: true)).slant, FontStyle.normal);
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
            final p =
                (ParagraphBuilder(ParagraphStyle())
                      ..pushStyle(
                        TextStyle(
                          fontFamily: family,
                          fontSize: size,
                          fontStyle: italic
                              ? FontStyle.italic
                              : FontStyle.normal,
                        ),
                      )
                      ..addText(line))
                    .build()
                  ..layout(const ParagraphConstraints(width: 10000));
            var width = 0.0;
            var reordered = 0.0;
            for (var i = 0; i < line.length; i++) {
              width += table.advance(line, 0, i, line.length);
              reordered += other.advance(line, 0, i, line.length);
            }
            expect(width, reordered, reason: 'Batch order changed $line');
            expect(
              width,
              closeTo(p.longestLine, 0.5),
              reason: '$family $size italic=$italic $line',
            );
            p.dispose();
          }
        }
      }
    });
  }
}
