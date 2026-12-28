import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../epub/model.dart';
import 'page_style.dart';

/// One page, laid out and ready to paint. Points and rectangles are relative
/// to the top left corner of the text.
abstract interface class PageLayout {
  int get chapter;

  /// The offset of the first character on the page.
  int get start;

  /// The offset where the next page starts, or the length of the chapter.
  int get end;

  /// The selected words are inverted.
  void paint(Canvas canvas, {TextRange selection});

  /// Completes when the images of the page can be painted; null without any.
  Future<void>? get images;

  /// The word under [point]. With [nearest] the closest one on the page, for
  /// a finger that drags a selection past the end of a line.
  TextRange? wordAt(Offset point, {bool nearest = false});

  LinkTarget? linkAt(Offset point, {double slop = 0});

  List<Rect> boxes(TextRange range);

  /// The text of the book, paragraphs separated by a line feed.
  String text(TextRange range);

  /// The language of the text at [offset], when the book gives one.
  String? languageAt(int offset);

  void dispose();
}

/// Breaks the chapters of a book into pages of one style.
abstract interface class Paginator {
  factory Paginator(Book book, PageStyle style) => throw UnimplementedError();

  Book get book;

  PageStyle get style;

  /// The page that starts at [start], which has to be a start of a page.
  PageLayout page(BookPosition start);

  /// The start of the page that holds [position].
  BookPosition pageStart(BookPosition position);

  /// Null at the end of the book.
  BookPosition? next(PageLayout page);

  /// Null at the start of the book.
  BookPosition? previous(PageLayout page);

  BookPosition resolve(LinkTarget target);
}

/// Counts the pages of the whole book while the user reads, in slices that do
/// not delay a page turn.
abstract interface class PageIndex implements Listenable {
  factory PageIndex(Paginator paginator, {Uint8List? saved}) =>
      throw UnimplementedError();

  bool get complete;

  /// An estimate until [complete].
  int get count;

  /// From 1; an estimate until [complete].
  int numberOf(BookPosition position);

  /// The start of the page with this number, for a jump. Null until counted.
  BookPosition? startOf(int number);

  Future<void> build();

  /// For the cache on disk, once [complete].
  Uint8List save();

  void dispose();
}
