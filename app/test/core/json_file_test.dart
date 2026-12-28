import 'dart:io';

import 'package:easyreader/core/json_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late File file;

  setUp(() {
    final folder = Directory.systemTemp.createTempSync('json-');
    addTearDown(() => folder.deleteSync(recursive: true));
    file = File('${folder.path}/data.json');
  });

  test('a missing file is empty and appears with the first write', () {
    expect(JsonFile(file.path).read(), isEmpty);
    JsonFile(file.path).write({'a': 1});
    expect(JsonFile(file.path).read(), {'a': 1});
    expect(file.parent.listSync(), hasLength(1));
  });

  for (final content in ['{"a": 1', '[1]', '']) {
    test('a damaged file "$content" survives the next write', () {
      file.writeAsStringSync(content);
      expect(JsonFile(file.path).read(), isEmpty);
      JsonFile(file.path).write({'b': 2});
      expect(File('${file.path}.bad').readAsStringSync(), content);
      expect(JsonFile(file.path).read(), {'b': 2});
    });
  }
}
