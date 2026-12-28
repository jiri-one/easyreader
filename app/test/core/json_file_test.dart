import 'dart:convert';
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

  for (final content in ['{"a": 1', '[1]', '', '{"a": "\xff"}']) {
    test('a damaged file "$content" survives the next write', () {
      file.writeAsBytesSync(latin1.encode(content));
      expect(JsonFile(file.path).read(), isEmpty);
      JsonFile(file.path).write({'b': 2});
      final bad = File('${file.path}.bad1');
      expect(latin1.decode(bad.readAsBytesSync()), content);
      expect(JsonFile(file.path).read(), {'b': 2});
      file.writeAsStringSync('again');
      expect(JsonFile(file.path).read(), isEmpty);
      expect(latin1.decode(bad.readAsBytesSync()), content);
      expect(File('${file.path}.bad2').readAsStringSync(), 'again');
    });
  }

  test('data that could not be read at first joins the next writes', () {
    file.writeAsStringSync('{"a": 1, "b": 2}');
    file.renameSync('${file.path}.away');
    final obstacle = Directory(file.path)..createSync();
    final data = JsonFile(file.path);
    expect(data.read(), isNull);
    obstacle.deleteSync();
    File('${file.path}.away').renameSync(file.path);
    data
      ..write({'b': 3})
      ..write({'b': 3, 'c': 4});
    final saved = JsonFile(file.path).read()!;
    expect(saved, {'a': 1, 'b': 3, 'c': 4});
    expect(saved.keys, ['a', 'b', 'c']);
  });

  test('data that stays unreadable is set aside by the next write', () {
    file.writeAsStringSync('{"b": 2}');
    Process.runSync('chmod', ['000', file.path]);
    final data = JsonFile(file.path);
    expect(data.read(), isNull);
    data.write({'a': 1});
    expect(File('${file.path}.bad1').existsSync(), isTrue);
    expect(JsonFile(file.path).read(), {'a': 1});
  });
}
