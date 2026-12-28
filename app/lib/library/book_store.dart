import '../core/json_file.dart';
import '../epub/model.dart';

class BookRecord {
  const BookRecord({
    required this.id,
    required this.path,
    required this.position,
    required this.progress,
    required this.opened,
  });

  final String id;
  final String path;
  final BookPosition position;
  final double progress;
  final DateTime opened;

  Map<String, Object> toJson() => {
    'path': path,
    'chapter': position.chapter,
    'offset': position.offset,
    'progress': progress,
    'opened': opened.millisecondsSinceEpoch,
  };
}

class BookStore {
  BookStore(this._file) {
    for (final MapEntry(:key, :value) in _file.read().entries) {
      if (value case {
        'path': final String path,
        'chapter': final int chapter,
        'offset': final int offset,
        'progress': final num progress,
        'opened': final int opened,
      }) {
        final record = BookRecord(
          id: key,
          path: path,
          position: BookPosition(chapter, offset),
          progress: progress.toDouble(),
          opened: DateTime.fromMillisecondsSinceEpoch(opened),
        );
        _byId[key] = record;
        // A replacement may have the same path and a different book ID.
        final previous = _byPath[path];
        if (previous == null || !previous.opened.isAfter(record.opened)) {
          _byPath[path] = record;
        }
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
    final old = _byId[record.id];
    if (old != null && old.path != record.path && _byPath[old.path] == old) {
      _byPath.remove(old.path);
    }
    _byId[record.id] = record;
    _byPath[record.path] = record;
    _file.write(_byId);
  }
}
