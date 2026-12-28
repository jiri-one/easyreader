import '../core/json_file.dart';
import '../epub/model.dart';

class BookRecord {
  const BookRecord({
    required this.id,
    required this.path,
    required this.position,
    required this.progress,
  });

  final String id;
  final String path;
  final BookPosition position;
  final double progress;

  Map<String, Object> toJson() => {
    'path': path,
    'chapter': position.chapter,
    'offset': position.offset,
    'progress': progress,
  };
}

class BookStore {
  BookStore(this._file) {
    _load();
  }

  // Runs again before every use until the history can be read.
  void _load() {
    if (_loaded) return;
    final records = _file.read();
    if (records == null) return;
    _loaded = true;
    for (final MapEntry(:key, :value) in records.entries) {
      if (value
          case {
            'path': final String path,
            'chapter': final int chapter,
            'offset': final int offset,
            'progress': final num progress,
          }
          when chapter >= 0 && offset >= 0) {
        // A replacement may have the same path and a different book ID.
        _byId[key] = _byPath[path] = BookRecord(
          id: key,
          path: path,
          position: BookPosition(chapter, offset),
          progress: progress.clamp(0, 1).toDouble(),
        );
      }
    }
  }

  final JsonFile _file;
  bool _loaded = false;
  // In the order of saving, so a changed clock cannot mix up the last book.
  final _byId = <String, BookRecord>{};
  final _byPath = <String, BookRecord>{};

  BookRecord? byId(String id) {
    _load();
    return _byId[id];
  }

  BookRecord? byPath(String path) {
    _load();
    return _byPath[path];
  }

  BookRecord? get last {
    _load();
    return _byId.values.lastOrNull;
  }

  void save(BookRecord record) {
    _load();
    final old = _byId.remove(record.id);
    if (old != null && _byPath[old.path] == old) _byPath.remove(old.path);
    _byId[record.id] = _byPath[record.path] = record;
    _file.write(_byId);
  }
}
