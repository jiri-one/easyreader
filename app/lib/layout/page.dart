import 'dart:convert' show jsonEncode;
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/widgets.dart' show Characters;

import '../epub/model.dart';
import 'hyphenation.dart';
import 'page_style.dart';
import 'widths.dart';

part 'lines.dart';
part 'pagination.dart';
part 'page_index.dart';
part 'painting.dart';

int _bit(String? language) {
  final index = patternLanguages.indexOf(language ?? '');
  return index == -1 ? 0 : 1 << index;
}

class Paginator {
  Paginator(this.book, this.style)
    : _widths = Widths(style),
      _chapters = List.generate(book.chapterCount, (_) => _Starts());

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
    final result = book.chapter(index);
    _content = result;
    _current = index;
    return result;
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

  BookPosition resolve(LinkTarget target) {
    final id = target.anchor;
    if (id == null) return BookPosition(target.chapter, 0);
    final chapter = _chapter(target.chapter);
    final offset = chapter.anchors[id] ?? 0;
    // Some books mark a chapter in the empty lines above it, or even at the end
    // of the previous file.
    final index = _blockAt(chapter.blocks, offset);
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
