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
}
