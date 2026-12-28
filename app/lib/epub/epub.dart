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
  EpubArchive get _zip => _package.zip;

  @override
  String get id => _zip.id;

  @override
  final String title;

  @override
  String? get author => _package.author;

  @override
  String? get language => _package.language;

  @override
  late final List<TocEntry> toc = _package.contents();

  @override
  int get chapterCount => _package.paths.length;

  @override
  int chapterWeight(int index) => _zip.size(_package.paths[index]);

  @override
  Chapter chapter(int index) {
    final path = _package.paths[index];
    try {
      return ChapterReader(_package, path, _sheets).read();
    } on EpubException {
      rethrow;
    } on Exception catch (e) {
      throw EpubException('Cannot read chapter: $e');
    }
  }

  @override
  Uint8List? resource(String path) {
    final name = _zip.find(path);
    if (name == null) return null;
    try {
      return _zip.read(name);
    } on Exception {
      return null;
    }
  }

  @override
  (int, int)? imageSize(String path) {
    final name = _zip.find(path);
    if (name == null) return null;
    try {
      return imageSizeOf(_zip, name);
    } on Exception {
      return null;
    }
  }

  @override
  void close() => _zip.close();
}
