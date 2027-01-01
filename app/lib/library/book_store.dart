import '../core/json_file.dart';
import '../epub/model.dart';

class BookRecord {
  const BookRecord({
    required this.id,
    required this.path,
    required this.position,
    required this.progress,
    this.back = const [],
    this.turns = 0,
    this.title,
    this.read,
  });

  final String id;
  final String path;
  final BookPosition position;
  final double progress;

  /// The places to return to after jumps, the nearest one last.
  final List<BookPosition> back;

  /// Pages turned since the last jump.
  final int turns;

  /// Set for a copy, whose file name says nothing about the book.
  final String? title;
  final DateTime? read;

  // After a jump the page on the screen is not the place of reading.
  bool get inProgress =>
      back.isNotEmpty && turns == 0 ||
      position != BookPosition.start && progress < 1;

  Map<String, Object> toJson() => {
    'path': path,
    'chapter': position.chapter,
    'offset': position.offset,
    'progress': progress,
    if (back.isNotEmpty) ...{
      'back': [
        for (final place in back) [place.chapter, place.offset],
      ],
      'turns': turns,
    },
    'title': ?title,
    'read': ?read?.millisecondsSinceEpoch,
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
          case final Map<String, Object?> json &&
              {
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
          back: [
            if (json['back'] case final List<Object?> places)
              for (final place in places)
                if (place case [final int chapter, final int offset]
                    when chapter >= 0 && offset >= 0)
                  BookPosition(chapter, offset),
          ],
          turns: switch (json['turns']) {
            final int turns => turns,
            _ => 0,
          },
          title: switch (json['title']) {
            final String title => title,
            _ => null,
          },
          read: switch (json['read']) {
            final int time when time > -_latest && time < _latest =>
              DateTime.fromMillisecondsSinceEpoch(time),
            _ => null,
          },
        );
      }
    }
  }

  // DateTime throws for anything later.
  static const _latest = 8640000000000000;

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

  /// The last book first, without books replaced by another at the same path.
  List<BookRecord> get recent {
    _load();
    final books = _byId.values.where((book) => _byPath[book.path] == book);
    return books.toList().reversed.toList();
  }

  void save(BookRecord record) {
    _load();
    final old = _byId.remove(record.id);
    if (old != null && _byPath[old.path] == old) _byPath.remove(old.path);
    _byId[record.id] = _byPath[record.path] = record;
    _file.write(_byId);
  }
}
