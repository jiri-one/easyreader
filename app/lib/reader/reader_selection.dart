import 'dart:math';
import 'dart:ui';

import '../layout/page.dart';
import '../platform/host.dart';
import '../translate/easydict.dart';
import '../translate/translation.dart';

class ReaderSelection {
  ReaderSelection(
    this.page,
    this.anchor,
    this.client,
    this.bookLanguage,
    this.host,
  ) : range = anchor {
    _translation = _start();
  }

  final PageLayout page;
  final TextRange anchor;
  final EasyDict client;
  final Host host;
  final String? bookLanguage;
  TextRange range;
  Translation? _translation;
  Rect? bounds;
  Translation? get panel => bounds == null ? null : _translation;

  bool extend(Offset point) {
    if (bounds != null) return false;
    final word = page.wordAt(point, slop: double.infinity);
    if (word == null) return false;
    final start = min(word.start, anchor.start);
    final end = max(word.end, anchor.end);
    if (range.start == start && range.end == end) return false;
    range = TextRange(start: start, end: end);
    _translation?.dispose();
    _translation = null;
    return true;
  }

  Translation _start() {
    String? supported(String? language) {
      final code = language?.toLowerCase().split(RegExp('[-_]')).first;
      return switch (code) {
        'cs' || 'ces' || 'cze' => 'cs',
        'en' || 'eng' => 'en',
        _ => null,
      };
    }

    final from =
        supported(page.languageAt(range.start)) ?? supported(bookLanguage);
    return Translation(
      client,
      page.text(range).trim(),
      single: range == anchor,
      from: from,
      host: host,
    );
  }

  void release() {
    _translation ??= _start();
    final boxes = page.boxes(range);
    bounds = boxes.isEmpty
        ? Rect.zero
        : boxes.first.expandToInclude(boxes.last);
  }

  void dispose() => _translation?.dispose();
}
