import 'dart:io';
import 'dart:typed_data';

import 'content.dart';
import 'css.dart';
import 'image_size.dart';
import 'model.dart';
import 'package.dart';
import 'zip.dart';

export 'zip.dart' show EpubException;

class EpubBook implements Book {
  EpubBook._(this._package, String path)
    : title =
          _package.title ??
          path
              .split('/')
              .last
              .replaceFirst(RegExp(r'\.epub$', caseSensitive: false), '');

  static EpubBook open(String path) {
    EpubArchive? zip;
    try {
      zip = EpubArchive(path);
      return EpubBook._(EpubPackage(zip), path);
    } catch (e) {
      zip?.close();
      if (e is EpubException || e is PathNotFoundException) rethrow;
      throw EpubException('Cannot open EPUB: $e');
    }
  }

  final EpubPackage _package;
  final _sheets = <String, StyleSheet>{};
  final _sizes = <String, (int, int)?>{};
  (int, Chapter)? _last;
  EpubArchive get _zip => _package.zip;

  @override
  String get id => _zip.id;

  @override
  final String title;

  @override
  String? get author => _package.author;

  @override
  String? get language => _package.language;

  late final String? cover = _package.cover ?? _firstImage();

  String? _firstImage() {
    try {
      final first = chapter(0).blocks.firstOrNull;
      return first is ImageBlock ? first.image.path : null;
    } on EpubException {
      return null;
    }
  }

  @override
  late final List<TocEntry> toc = _package.contents();

  @override
  int get chapterCount => _package.paths.length;

  @override
  int chapterWeight(int index) => _zip.size(_package.paths[index]);

  @override
  Chapter chapter(int index) {
    // A tap on a link looks for a note first and then often jumps.
    if (_last case (final last, final chapter) when last == index) {
      return chapter;
    }
    final path = _package.paths[index];
    try {
      final chapter = ChapterReader(_package, path, _sheets).read();
      _last = (index, chapter);
      return chapter;
    } on EpubException {
      rethrow;
    } on Exception catch (e) {
      throw EpubException('Cannot read chapter: $e');
    }
  }

  T? _resource<T>(String path, T? Function(String) read) {
    final name = _zip.find(path);
    if (name == null) return null;
    try {
      return read(name);
    } on Exception {
      return null;
    }
  }

  @override
  Uint8List? resource(String path) => _resource(path, _zip.read);

  @override
  (int, int)? imageSize(String path) => _resource(
    path,
    (name) => _sizes.putIfAbsent(name, () => imageSizeOf(_zip, name)),
  );

  @override
  void close() {
    _sizes.clear();
    _sheets.clear();
    _zip.close();
  }
}
