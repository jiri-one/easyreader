import 'dart:math';
import 'dart:ui';

import 'package:flutter/widgets.dart' show GlobalKey;

import '../epub/note.dart';
import '../layout/page.dart';
import '../platform/host.dart';
import '../translate/easydict.dart';
import '../translate/translation.dart';
import 'text_panel.dart';

sealed class ReaderSelection {
  ReaderSelection(this.page, this.range);

  final PageLayout page;
  final panel = GlobalKey<TextPanelState>();
  TextRange range;

  /// Set when the panel is open.
  Rect? bounds;

  void release() {
    final boxes = page.boxes(range);
    bounds = boxes.isEmpty
        ? Rect.zero
        : boxes.first.expandToInclude(boxes.last);
  }

  void dispose() {}
}

class NoteSelection extends ReaderSelection {
  NoteSelection(PageLayout page, this.note)
    : super(page, TextRange(start: note.start, end: note.end)) {
    release();
  }

  final Note note;
}

class WordSelection extends ReaderSelection {
  WordSelection(
    PageLayout page,
    this.anchor,
    this.client,
    this.bookLanguage,
    this.host,
  ) : super(page, anchor) {
    _translation = _start();
  }

  final TextRange anchor;
  final EasyDict client;
  final Host host;
  final String? bookLanguage;
  Translation? _translation;
  Translation? get translation => _translation;

  bool extend(Offset point) {
    if (bounds != null) return false;
    final word = page.wordAt(point, slop: double.infinity);
    if (word == null) return false;
    final words = TextRange(
      start: min(word.start, anchor.start),
      end: max(word.end, anchor.end),
    );
    final next = words == anchor ? anchor : page.withPunctuation(words);
    if (range == next) return false;
    range = next;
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

  @override
  void release() {
    _translation ??= _start();
    super.release();
  }

  @override
  void dispose() => _translation?.dispose();
}
