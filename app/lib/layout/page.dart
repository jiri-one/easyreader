import 'dart:convert' show jsonEncode;
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/widgets.dart' show Characters;

import '../epub/model.dart';
import '../epub/note.dart';
import 'hyphenation.dart';
import 'page_style.dart';
import 'widths.dart';

part 'lines.dart';
part 'pagination.dart';
part 'page_index.dart';
part 'painting.dart';

/// A link with its offset in the chapter.
typedef PageLink = ({LinkTarget target, int offset});

int _bit(String? language) {
  final index = patternLanguages.indexOf(language ?? '');
  return index == -1 ? 0 : 1 << index;
}

class Paginator {
  Paginator(this.book, this.style)
    : _widths = Widths(style),
      _chapters = List.generate(book.chapterCount, _Starts.new);

  final Book book;
  final PageStyle style;
  final Widths _widths;
  late final _ltr = _paragraphStyle(TextDirection.ltr);
  late final _rtl = _paragraphStyle(TextDirection.rtl);

  ParagraphStyle _paragraphStyle(TextDirection direction) => ParagraphStyle(
    textDirection: direction,
    textAlign: TextAlign.left,
    fontFamily: style.family,
    fontSize: style.fontSize,
  );

  final List<_Starts> _chapters;
  late final _mainLanguage = patternLanguage(book.language);
  final _patterns = <String, Hyphenator>{};
  final _loading = <String, Future<Hyphenator>>{};
  int _loaded = 0;
  int _current = -1;
  Chapter? _content;
  bool _disposed = false;

  Chapter _chapter(int index) {
    if (_current == index) return _content!;
    final result = _read(index);
    _content = result;
    _current = index;
    return result;
  }

  Chapter _read(int index) {
    final content = book.chapter(index);
    final starts = _chapters[index];
    if (!starts.complete) {
      starts.beginnings = {
        for (final entry in book.toc)
          if (entry.target.chapter == index) ?_beginning(entry, content),
      };
    }
    return content;
  }

  /// Contents also list headings inside a chapter, but those start no new page.
  BookPosition? _beginning(TocEntry entry, Chapter content) {
    final at = resolve(entry.target, content);
    final blocks = content.blocks;
    if (at.chapter != entry.target.chapter || blocks.isEmpty) return at;
    var i = content.blockAt(at.offset);
    if (i == blocks.length) return null;
    // A number or a picture can stand above the linked heading.
    while (at.offset - blocks[i].start <= 100) {
      if (i == 0) return BookPosition(at.chapter, 0);
      if (blocks[i].style.breakBefore) {
        return BookPosition(at.chapter, blocks[i].start);
      }
      i--;
    }
    return entry.depth == 0 ? at : null;
  }

  Future<void> _prepare(_Starts starts, Chapter content) async {
    if (!style.hyphenate) return;
    var languages = starts.languages ?? 0;
    if (starts.languages == null) {
      final main = _bit(_mainLanguage);
      for (final block in content.blocks) {
        if (block is TextBlock && !block.style.preformatted) {
          languages |= block.language == null
              ? main
              : _bit(patternLanguage(block.language));
        }
      }
    }
    for (final (index, name) in patternLanguages.indexed) {
      final bit = 1 << index;
      if (languages & bit == 0 || _loaded & bit != 0) continue;
      final patterns = await (_loading[name] ??= Hyphenator.load(name));
      if (_disposed) return;
      _patterns[name] = patterns;
      _loaded |= bit;
    }
    // A synchronous turn may have already fixed the breaks for this chapter.
    starts.languages ??= languages;
  }

  PageLayout page(BookPosition start) {
    final content = _chapter(start.chapter);
    final starts = _chapters[start.chapter];
    final page = PageLayout._(
      start.chapter,
      start.offset,
      content,
      book.language,
      style.size,
    );
    _layout(starts, content, start.offset, page);
    return page;
  }

  void _layout(_Starts starts, Chapter content, int start, [PageLayout? page]) {
    final pass = _Pass(this, content, starts, start, page);
    while (!pass.done) {
      pass.step();
    }
    starts.record(start, pass.offset, content.length);
    page?._finish(this, pass.offset);
  }

  BookPosition pageStart(BookPosition position) {
    final chapter = position.chapter;
    final starts = _chapters[chapter];
    while (starts.needs(position.offset)) {
      _layout(starts, _chapter(chapter), starts.last);
    }
    return BookPosition(chapter, starts.at(position.offset));
  }

  Future<BookPosition> pageStartAsync(BookPosition position) async {
    if (_disposed) return BookPosition.start;
    final chapter = position.chapter;
    final content = _chapter(chapter);
    final starts = _chapters[chapter];
    await _prepare(starts, content);
    if (_disposed) return BookPosition.start;
    if (starts.needs(position.offset)) {
      await _count(starts, content, position.offset, _Slice(), () => _disposed);
      if (_disposed) return BookPosition.start;
    }
    return BookPosition(chapter, starts.at(position.offset));
  }

  Future<void> _count(
    _Starts starts,
    Chapter content,
    int until,
    _Slice slice,
    bool Function() stop,
  ) async {
    var steps = 0;
    while (starts.needs(until)) {
      final start = starts.last;
      final pass = _Pass(this, content, starts, start);
      while (!pass.done) {
        if (steps++ & 7 == 0 && slice.expired) {
          await slice.yieldNow();
          if (stop()) return;
          if (starts.last != start || starts.complete) break;
        }
        pass.step();
      }
      if (pass.done) starts.record(start, pass.offset, content.length);
    }
  }

  BookPosition? next(PageLayout page) {
    if (page.end < page._content.length) {
      return BookPosition(page.chapter, page.end);
    }
    if (page.chapter + 1 >= book.chapterCount) return null;
    return BookPosition(page.chapter + 1, 0);
  }

  BookPosition? previous(PageLayout page) {
    if (page.start > 0) {
      return pageStart(BookPosition(page.chapter, page.start - 1));
    }
    if (page.chapter == 0) return null;
    return pageStart(BookPosition(page.chapter - 1, 0x7fffffff));
  }

  BookPosition resolve(LinkTarget target, [Chapter? content]) {
    final id = target.anchor;
    if (id == null) return BookPosition(target.chapter, 0);
    final chapter = content ?? _chapter(target.chapter);
    final offset = chapter.anchors[id] ?? 0;
    // Some books mark a chapter in the empty lines above it, or even at the end
    // of the previous file.
    final index = chapter.blockAt(offset);
    if (index < chapter.blocks.length) {
      return BookPosition(
        target.chapter,
        max(offset, chapter.blocks[index].start),
      );
    }
    return target.chapter + 1 < book.chapterCount
        ? BookPosition(target.chapter + 1, 0)
        : BookPosition(target.chapter, offset);
  }

  Note? note(PageLayout page, PageLink link) => findNote(
    page._content,
    page.chapter,
    link.offset,
    (chapter) => _current == chapter ? _content! : book.chapter(chapter),
  );

  Size _imageSize(InlineImage image, double width, {bool cover = false}) {
    final raw = book.imageSize(image.path);
    final w = raw?.$1.toDouble() ?? image.width ?? style.fontSize;
    final h = raw?.$2.toDouble() ?? image.height ?? style.fontSize;
    if (w <= 0 || h <= 0) return Size.zero;
    var scale = min(width / w, style.size.height / h);
    if (!cover) {
      if (image.width == null && image.height == null) scale = min(1.0, scale);
      if (image.width != null) scale = min(scale, image.width! / w);
      if (image.height != null) scale = min(scale, image.height! / h);
    }
    return Size(w * scale, h * scale);
  }

  void dispose() {
    _disposed = true;
    _content = null;
    _patterns.clear();
    _loading.clear();
  }
}

class _Slice {
  final _clock = Stopwatch()..start();

  bool get expired => _clock.elapsedMicroseconds >= 4200;

  Future<void> yieldNow() async {
    await Future<void>.delayed(Duration.zero);
    _clock.reset();
  }
}
