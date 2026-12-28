import 'dart:typed_data';

/// A place in a book. It survives a change of the font, unlike a page number.
class BookPosition implements Comparable<BookPosition> {
  const BookPosition(this.chapter, this.offset);

  static const start = BookPosition(0, 0);

  /// Index of the chapter in reading order.
  final int chapter;

  /// Offset within the chapter, see [Block.start].
  final int offset;

  @override
  int compareTo(BookPosition other) => chapter != other.chapter
      ? chapter.compareTo(other.chapter)
      : offset.compareTo(other.offset);

  @override
  bool operator ==(Object other) =>
      other is BookPosition &&
      other.chapter == chapter &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(chapter, offset);

  @override
  String toString() => '$chapter:$offset';
}

/// Where a link or an entry of the contents leads.
class LinkTarget {
  const LinkTarget(this.chapter, [this.anchor]);

  final int chapter;

  /// A key of [Chapter.anchors]; null is the start of the chapter.
  final String? anchor;

  @override
  bool operator ==(Object other) =>
      other is LinkTarget && other.chapter == chapter && other.anchor == anchor;

  @override
  int get hashCode => Object.hash(chapter, anchor);
}

class TocEntry {
  const TocEntry(this.title, this.target, {this.depth = 0});

  final String title;
  final LinkTarget target;
  final int depth;
}

/// An opened book. Chapters are parsed when they are asked for and not kept.
abstract interface class Book {
  /// Stays the same when the file is moved or renamed.
  String get id;

  String get title;

  String? get author;

  /// The language tag in lower case, for example `en-gb`.
  String? get language;

  List<TocEntry> get toc;

  int get chapterCount;

  /// The relative length of a chapter, known without parsing it.
  int chapterWeight(int index);

  Chapter chapter(int index);

  Uint8List? resource(String path);

  /// Width and height in pixels, read from the header of the image.
  (int, int)? imageSize(String path);

  void close();
}

class Chapter {
  const Chapter({required this.blocks, this.anchors = const {}});

  final List<Block> blocks;

  /// Offsets of the elements that links can lead to.
  final Map<String, int> anchors;

  int get length => blocks.isEmpty ? 0 : blocks.last.end;
}

/// Every offset of a chapter belongs to exactly one block: a text takes its
/// characters and one more for its end, any other block takes one.
sealed class Block {
  const Block(this.start, this.style);

  final int start;
  final BlockStyle style;

  int get length;

  int get end => start + length;
}

final class TextBlock extends Block {
  const TextBlock(
    super.start,
    super.style, {
    required this.text,
    required this.runs,
    this.images = const {},
    this.language,
  });

  /// White space is collapsed and soft hyphens are gone. A line feed is a
  /// forced line break, U+FFFC stands for an image from [images].
  final String text;

  /// Cover [text] without gaps.
  final List<TextRun> runs;

  /// By the index of their placeholder in [text].
  final Map<int, InlineImage> images;

  /// Differs from [Book.language] only where the book marks it.
  final String? language;

  @override
  int get length => text.length + 1;
}

final class ImageBlock extends Block {
  const ImageBlock(super.start, super.style, this.image);

  final InlineImage image;

  @override
  int get length => 1;
}

final class RuleBlock extends Block {
  const RuleBlock(super.start, super.style);

  @override
  int get length => 1;
}

class InlineImage {
  const InlineImage(this.path, {this.width, this.height});

  /// For [Book.resource].
  final String path;

  /// In CSS pixels, when the book gives the size.
  final double? width;
  final double? height;
}

class TextRun {
  const TextRun(this.end, this.style);

  final int end;
  final InlineStyle style;
}

enum TextShift { none, superscript, subscript }

class InlineStyle {
  const InlineStyle({
    this.bold = false,
    this.italic = false,
    this.monospace = false,
    this.smallCaps = false,
    this.underline = false,
    this.strikethrough = false,
    this.scale = 1,
    this.shift = TextShift.none,
    this.link,
  });

  final bool bold;
  final bool italic;
  final bool monospace;
  final bool smallCaps;
  final bool underline;
  final bool strikethrough;

  /// Multiplies the font size of the reader.
  final double scale;
  final TextShift shift;
  final LinkTarget? link;

  @override
  bool operator ==(Object other) =>
      other is InlineStyle &&
      other.bold == bold &&
      other.italic == italic &&
      other.monospace == monospace &&
      other.smallCaps == smallCaps &&
      other.underline == underline &&
      other.strikethrough == strikethrough &&
      other.scale == scale &&
      other.shift == shift &&
      other.link == link;

  @override
  int get hashCode => Object.hash(
    bold,
    italic,
    monospace,
    smallCaps,
    underline,
    strikethrough,
    scale,
    shift,
    link,
  );
}

enum BlockAlign { start, justify, center, end }

/// Lengths are multiples of the font size of the reader.
class BlockStyle {
  const BlockStyle({
    this.align,
    this.indent = 0,
    this.left = 0,
    this.right = 0,
    this.top = 0,
    this.bottom = 0,
    this.marker,
    this.breakBefore = false,
    this.keepWithNext = false,
    this.preformatted = false,
  });

  /// Null leaves the alignment to the settings of the reader.
  final BlockAlign? align;

  /// Of the first line.
  final double indent;
  final double left;
  final double right;
  final double top;
  final double bottom;

  /// The bullet or number of a list item, drawn in front of the first line.
  final String? marker;
  final bool breakBefore;
  final bool keepWithNext;
  final bool preformatted;
}
