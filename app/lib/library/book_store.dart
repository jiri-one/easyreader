import 'package:flutter/foundation.dart';

import '../core/json_file.dart';
import '../epub/model.dart';

/// What the reader remembers about a book it has opened.
class BookRecord {
  const BookRecord({
    required this.id,
    required this.path,
    required this.position,
    required this.progress,
    required this.opened,
  });

  /// [Book.id].
  final String id;
  final String path;
  final BookPosition position;

  /// From 0 to 1; 1 is a finished book.
  final double progress;
  final DateTime opened;
}

/// The progress of all opened books. A book is found by its path in the
/// browser, and by its id when it has moved.
class BookStore extends ChangeNotifier {
  BookStore(this._file) {
    for (final MapEntry(:key, :value) in _file.read().entries) {
      if (value case {
        'path': final String path,
        'chapter': final int chapter,
        'offset': final int offset,
        'progress': final num progress,
        'opened': final int opened,
      }) {
        _add(
          BookRecord(
            id: key,
            path: path,
            position: BookPosition(chapter, offset),
            progress: progress.toDouble(),
            opened: DateTime.fromMillisecondsSinceEpoch(opened),
          ),
        );
      }
    }
  }

  final JsonFile _file;
  final _byId = <String, BookRecord>{};
  final _byPath = <String, BookRecord>{};

  BookRecord? byId(String id) => _byId[id];

  BookRecord? byPath(String path) => _byPath[path];

  BookRecord? get last => _byId.values.fold(
    null,
    (last, record) =>
        last == null || record.opened.isAfter(last.opened) ? record : last,
  );

  void save(BookRecord record) {
    _add(record);
    _file.write({
      for (final book in _byId.values)
        book.id: {
          'path': book.path,
          'chapter': book.position.chapter,
          'offset': book.position.offset,
          'progress': book.progress,
          'opened': book.opened.millisecondsSinceEpoch,
        },
    });
    notifyListeners();
  }

  void _add(BookRecord record) {
    if (_byId[record.id] case final old? when old.path != record.path) {
      _byPath.remove(old.path);
    }
    _byId[record.id] = record;
    _byPath[record.path] = record;
  }
}
