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
  bool released = false;
  Translation? get panel => released ? _translation : null;

  bool extend(Offset point) {
    if (released) return false;
    final word = page.wordAt(point, slop: double.infinity);
    if (word == null) return false;
    final next = TextRange(
      start: min(word.start, anchor.start),
      end: max(word.end, anchor.end),
    );
    if (range == next) return false;
    range = next;
    _translation?.dispose();
    _translation = null;
    return true;
  }

  Translation _start() {
    String? supported(String? language) {
      final code = language?.toLowerCase().split(RegExp('[-_]')).first;
      return code == 'cs' || code == 'en' ? code : null;
    }

    final from =
        supported(page.languageAt(range.start)) ??
        supported(bookLanguage) ??
        'en';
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
    released = true;
  }

  bool inLowerHalf(double height) {
    final boxes = page.boxes(range);
    return boxes.isNotEmpty && boxes.first.top + boxes.last.bottom > height;
  }

  void dispose() => _translation?.dispose();
}
