import 'dart:io';

import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/core/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late String path;
  Settings open() => Settings(JsonFile(path));

  setUp(() {
    final folder = Directory.systemTemp.createTempSync('settings-');
    addTearDown(() => folder.deleteSync(recursive: true));
    path = '${folder.path}/settings.json';
  });

  test('a stand-in for a missing font is not saved as the choice', () {
    final settings = open()..fontFamily = 'Garamond';
    settings
      ..fontFallback = 'Literata'
      ..italic = true;
    expect(settings.fontFamily, 'Literata');
    expect(open().fontFamily, 'Garamond');

    var changes = 0;
    settings.addListener(() => changes++);
    settings.fontFamily = 'Garamond';
    expect((settings.fontFamily, changes), ('Garamond', 1));
  });

  test('values that no control can set are limited or replaced', () {
    File(path).writeAsStringSync(
      '{"fontSize": 0, "fontWeight": 450, "lineHeight": 1e309, '
      '"wordSpacing": -3, "margin": "wide", "justify": false, '
      '"bookProgress": "both"}',
    );
    final settings = open();
    expect(settings.fontSize, 6);
    expect(settings.fontWeight, 400);
    expect(settings.lineHeight, 2);
    expect(settings.wordSpacing, 0.7);
    expect(settings.margin, 1.5);
    expect(settings.justify, isFalse);
    expect(settings.bookProgress, BookProgress.percent);
    settings.italic = true;
    expect((open().italic, open().lineHeight), (true, 2));
  });

  test('a change that cannot be written applies and the next one saves it', () {
    final settings = open();
    var changes = 0;
    settings.addListener(() => changes++);
    final obstacle = Directory('$path.new')..createSync();
    settings.fontSize = 14;
    expect((settings.fontSize, changes), (14, 1));
    obstacle.deleteSync();
    settings.fontSize = 14;
    expect((open().fontSize, changes), (14, 1));
  });
}
