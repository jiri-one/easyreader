import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../layout/page_style.dart';
import '../library/book_store.dart';

class PageCache {
  PageCache(String dataDirectory) : _root = Directory('$dataDirectory/pages');

  final Directory _root;

  File _file(String id, PageStyle style) {
    final book = base64Url.encode(utf8.encode(id));
    final key = base64Url.encode(
      utf8.encode(
        jsonEncode([
          style.family,
          style.fontSize,
          style.weight,
          style.italic,
          style.lineHeight,
          style.justify,
          style.hyphenate,
          style.size.width,
          style.size.height,
        ]),
      ),
    );
    return File('${_root.path}/$book/$key');
  }

  Uint8List? read(String id, PageStyle style) {
    final file = _file(id, style);
    try {
      if (!file.existsSync()) return null;
      final data = file.readAsBytesSync();
      file.setLastModifiedSync(DateTime.now());
      return data;
    } on FileSystemException {
      return null;
    }
  }

  void write(String id, PageStyle style, Uint8List bytes) {
    final file = _file(id, style);
    try {
      file.parent.createSync(recursive: true);
      File('${file.path}.new')
        ..writeAsBytesSync(bytes)
        ..renameSync(file.path);
      final older =
          file.parent
              .listSync(followLinks: false)
              .whereType<File>()
              .where((entry) => entry.path != file.path)
              .toList()
            ..sort(
              (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
            );
      for (final extra in older.skip(2)) {
        extra.deleteSync();
      }
    } on FileSystemException {
      // The book remains readable even with a full cache.
    }
  }

  Future<void> removeMissingBooks(BookStore store, String currentId) async {
    try {
      await for (final dir in _root.list(followLinks: false)) {
        if (dir is! Directory) continue;
        final name = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
        final String id;
        try {
          id = utf8.decode(base64Url.decode(name));
        } on FormatException {
          continue;
        }
        if (id == currentId) continue;
        final record = store.byId(id);
        if (record == null ||
            store.byPath(record.path)?.id != id ||
            !await File(record.path).exists()) {
          if (store.byId(id) == record) await dir.delete(recursive: true);
        }
      }
    } on FileSystemException {
      return;
    }
  }
}
