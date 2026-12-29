import 'dart:typed_data';
import 'dart:ui';

import 'package:easyreader/epub/model.dart';
import 'package:easyreader/layout/page.dart';
import 'package:easyreader/layout/page_style.dart';

class TestBook implements Book {
  TestBook(
    this.chapters, {
    this.language,
    this.bytes,
    this.dimensions,
    this.toc = const [],
  });

  final List<Chapter> chapters;
  final Uint8List? bytes;
  final (int, int)? dimensions;
  final reads = <int>[];

  @override
  final String? language;
  @override
  String get title => 'Book';
  @override
  String? get author => null;
  @override
  String get id => 'id';
  @override
  final List<TocEntry> toc;
  @override
  int get chapterCount => chapters.length;
  @override
  int chapterWeight(int index) => chapters[index].length;
  @override
  Chapter chapter(int index) {
    reads.add(index);
    return chapters[index];
  }

  @override
  Uint8List? resource(String path) => bytes;
  @override
  (int, int)? imageSize(String path) => dimensions;
  @override
  void close() {}
}

class Blocks {
  final list = <Block>[];
  int get end => list.isEmpty ? 0 : list.last.end;

  void add(
    String text, {
    BlockStyle style = const BlockStyle(),
    List<TextRun>? runs,
    String? language,
    Map<int, InlineImage> images = const {},
    int dropped = 0,
  }) {
    list.add(
      TextBlock(
        end + dropped,
        style,
        text: text,
        runs: runs ?? [TextRun(text.length, const InlineStyle())],
        language: language,
        images: images,
      ),
    );
  }

  Chapter get chapter => Chapter(blocks: list);
}

Paginator pages(
  Blocks b, {
  double width = 100,
  double height = 60,
  String? language,
  bool justify = true,
  double wordSpacing = 1,
}) {
  return Paginator(
    TestBook([b.chapter], language: language),
    PageStyle(
      family: 'Ahem',
      fontSize: 10,
      lineHeight: 1,
      size: Size(width, height),
      wordSpacing: wordSpacing,
      justify: justify,
    ),
  );
}

TextRange range(int start, int end) => TextRange(start: start, end: end);
