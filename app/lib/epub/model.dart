import 'dart:typed_data';

/// Chapter offsets preserve the reading position across font changes.
class BookPosition implements Comparable<BookPosition> {
  const BookPosition(this.chapter, this.offset);

  static const start = BookPosition(0, 0);

  final int chapter;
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

class LinkTarget {
  const LinkTarget(this.chapter, [this.anchor]);

  final int chapter;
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

abstract interface class Book {
  /// Progress must follow a file when it moves.
  String get id;
  String get title;
  String? get author;
  String? get language;
  List<TocEntry> get toc;
  int get chapterCount;

  /// Page estimates need a weight before the chapter is parsed.
  int chapterWeight(int index);
  Chapter chapter(int index);

  Uint8List? resource(String path);
  (int, int)? imageSize(String path);

  void close();
}

/// The block that bears an anchor, or the one around its paragraph, and the
/// marker of a list before its text.
typedef Part = ({int start, int end, bool own, String? marker});

class Chapter {
  const Chapter({
    required this.blocks,
    this.anchors = const {},
    this.parts = const {},
  });

  final List<Block> blocks;
  final Map<String, int> anchors;

  /// Nothing else tells where a note ends.
  final Map<String, Part> parts;

  int get length => blocks.isEmpty ? 0 : blocks.last.end;

  int blockAt(int offset) {
    var lo = 0;
    var hi = blocks.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (blocks[mid].end <= offset) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  Iterable<Block> blocksIn(int start, int end) =>
      blocks.skip(blockAt(start)).takeWhile((block) => block.start < end);
}

sealed class Block {
  const Block(this.start, this.style);

  final int start;
  final BlockStyle style;

  // Even a rule or an image needs a distinct position.
  int get length => 1;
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

  final String text;
  final List<TextRun> runs;

  // Each U+FFFC reserves a text offset so inline images survive reflow.
  final Map<int, InlineImage> images;
  final String? language;

  // The paragraph break needs its own offset.
  @override
  int get length => text.length + 1;
}

final class ImageBlock extends Block {
  const ImageBlock(super.start, super.style, this.image, {this.link});

  final InlineImage image;
  final LinkTarget? link;
}

final class RuleBlock extends Block {
  const RuleBlock(super.start, super.style);
}

class InlineImage {
  const InlineImage(this.path, {this.width, this.height});

  final String path;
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
    this.note = false,
  });

  final bool bold;
  final bool italic;
  final bool monospace;
  final bool smallCaps;
  final bool underline;
  final bool strikethrough;
  final double scale;
  final TextShift shift;
  final LinkTarget? link;
  final bool note;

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
      other.link == link &&
      other.note == note;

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
    note,
  );
}

enum BlockAlign { start, justify, center, end }

/// Distances in em follow the reader's font size.
class BlockStyle {
  const BlockStyle({
    this.align,
    this.indent = 0,
    this.left = 0,
    this.right = 0,
    this.top = 0,
    this.bottom = 0,
    this.blank = 0,
    this.marker,
    this.breakBefore = false,
    this.keepWithNext = false,
    this.preformatted = false,
  });

  // Leave ordinary prose unset so the reader controls justification.
  final BlockAlign? align;
  final double indent;
  final double left;
  final double right;
  final double top;
  final double bottom;

  /// Empty lines above the block.
  final int blank;
  final String? marker;
  final bool breakBefore;
  final bool keepWithNext;
  final bool preformatted;
}
