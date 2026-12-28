import 'package:easyreader/layout/hyphenation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('two- and three-letter codes, with or without a region', () {
    const tags = ['cs', 'cze', 'ces-cz', 'eng', 'eng-us', 'ger', 'fr', 'fra'];
    expect(tags.map(patternLanguage), [
      ...['cs', 'cs', 'cs', 'en', 'en', 'de', null, null],
    ]);
  });

  for (final sample in {
    'en-US': ['hy-phen-ation', 'as-so-ciate', 'dif-fer-ent', 'project'],
    'en-GB': ['uni-ver-sity', 'through-out'],
    'cs-CZ': ['koe-fi-ci-ent', 'úhlo-příčka', 'ja-zy-kový'],
    'sk': ['ne-do-stat-kami', 'me-tóda'],
    'de-DE': ['Was-ser', 'Sil-ben-tren-nung'],
  }.entries) {
    test('patterns and exceptions for ${sample.key}', () async {
      final h = await Hyphenator.load(
        patternLanguage(sample.key.toLowerCase())!,
      );
      for (final expected in sample.value) {
        final word = expected.replaceAll('-', '');
        final points = h.breaks(word);
        final actual = [
          for (var i = 0; i < word.length; i++)
            '${points.contains(i) ? "-" : ""}${word[i]}',
        ].join();
        expect(actual, expected);
      }
      for (final word in ['ASHOWER', 'ještě2', 'OK', 'ship', 'letter1a']) {
        expect(h.breaks(word), isEmpty);
      }
    });
  }
}
