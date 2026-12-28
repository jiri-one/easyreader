import 'dart:io';

import 'package:easyreader/core/json_file.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/library/book_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late String path;
  BookStore open() => BookStore(JsonFile(path));

  setUp(() {
    final folder = Directory.systemTemp.createTempSync('store-');
    addTearDown(() => folder.deleteSync(recursive: true));
    path = '${folder.path}/progress.json';
  });

  BookRecord record(String id, String path, double progress) => BookRecord(
    id: id,
    path: path,
    position: const BookPosition(1, 2),
    progress: progress,
  );

  test('a reused path and the last book follow the order of saving', () {
    open()
      ..save(record('first', 'book.epub', 0.1))
      ..save(record('second', 'book.epub', 0.2))
      ..save(record('first', 'book.epub', 0.3));
    var store = open();
    expect(store.byPath('book.epub')?.progress, 0.3);
    expect(store.last?.id, 'first');
    store.save(record('second', 'moved.epub', 0.4));
    store = open();
    expect(store.byPath('book.epub')?.id, 'first');
    expect(store.last?.path, 'moved.epub');
  });

  test('a history that could not be read at first keeps its positions', () {
    open()
      ..save(record('a', 'a.epub', 0.1))
      ..save(record('b', 'b.epub', 0.2));
    File(path).renameSync('$path.away');
    final obstacle = Directory(path)..createSync();
    final store = open();
    expect([store.last, store.byPath('a.epub')], [null, null]);
    obstacle.deleteSync();
    File('$path.away').renameSync(path);
    expect(store.byId('a')?.progress, 0.1);
    store.save(record('c', 'c.epub', 0.3));
    expect(open().byPath('b.epub')?.progress, 0.2);
    expect(open().last?.id, 'c');
  });

  test('one bad record harms neither the others nor the next save', () {
    File(path).writeAsStringSync('''{
      "good": {"path": "good.epub", "chapter": 1, "offset": 2, "progress": 0.5},
      "endless": {"path": "a.epub", "chapter": 0, "offset": 0, "progress": 1e309},
      "negative": {"path": "b.epub", "chapter": -1, "offset": 0, "progress": 0},
      "short": {"path": "c.epub"}, "list": []
    }''');
    final store = open();
    expect(store.byId('endless')?.progress, 1);
    expect([store.byId('negative'), store.byId('short')], [null, null]);
    store.save(record('new', 'new.epub', 0.1));
    expect(open().byId('good')?.position, const BookPosition(1, 2));
  });
}
