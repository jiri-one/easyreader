import 'dart:math';

import 'model.dart';

// A longer text reads better on pages of its own.
const _longest = 10000;

final _digits = RegExp(r'\p{N}+', unicode: true);
final _letter = RegExp(r'\p{L}', unicode: true);
final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _wrapping = RegExp(
  r'[\s\u200b\u2060\ufffc\u2190-\u21ff\ufe0e\ufe0f^\[\](){}]',
);
final _stops = RegExp(r'[.,:;]+$');
final _number = RegExp(
  r'^(?:\p{N}{1,4}|[*†‡§¶‖#]{1,4}|\p{L}{1,2}|[ivxlc]{1,6})$',
  unicode: true,
  caseSensitive: false,
);
const _link = r'(?:\[\s*\ufffc+\s*\]|\(\s*\ufffc+\s*\)|\ufffc+)';

class Note {
  const Note(this.mark, this.start, this.end, this.text);

  /// Empty when it is a picture or too long for a title.
  final String mark;

  // The place of the mark in its chapter.
  final int start;
  final int end;
  final List<(String, InlineStyle)> text;
}

String _label(String text) =>
    text.replaceAll(_wrapping, '').replaceFirst(_stops, '');
String _shape(String? anchor) => anchor?.replaceAll(_digits, '#') ?? '';

class _Mark {
  _Mark(this.block, int offset) {
    for (final TextRun(end: to, :style) in block.runs) {
      if (style.link != link) {
        if (offset < end) break;
        start = end;
        link = style.link;
        raised = true;
      }
      raised &=
          style.shift == TextShift.superscript ||
          block.text.substring(end, to).trim().isEmpty;
      noted = style.note;
      end = to;
    }
    label = _label(block.text.substring(start, end));
  }

  final TextBlock block;
  int start = 0;
  int end = 0;
  LinkTarget? link;
  bool raised = true;
  bool noted = false;
  late final String label;

  bool get sure => noted || raised;

  // A number at the start of a line belongs to contents or to a note.
  bool get possible =>
      sure ||
      _number.hasMatch(label) &&
          block.text
              .substring(0, start)
              .split('\n')
              .last
              .contains(_letterOrDigit);
}

Note? findNote(
  Chapter content,
  int chapter,
  int offset,
  Chapter Function(int) open,
) {
  final block = content.blocks[content.blockAt(offset)];
  if (block is! TextBlock) return null;
  final mark = _Mark(block, offset - block.start);
  final link = mark.link;
  // Notes follow their marks, so a link backwards returns from a note.
  if (link == null || link.chapter < chapter || !mark.possible) return null;
  bool isHere(int at) => at >= block.start && at < block.end;
  // Only a link back proves a number. Without a place for it, another chapter
  // would be read in vain.
  if (!mark.sure && !content.anchors.values.any(isHere)) return null;

  final here = link.chapter == chapter;
  final notes = here ? content : open(link.chapter);
  final part = _find(notes, mark, here ? block : null);
  if (part == null) return null;

  final from = block.start + mark.start, to = block.start + mark.end;
  bool leadsBack(LinkTarget? link, String words) {
    final at = link?.chapter == chapter ? content.anchors[link?.anchor] : null;
    if (at == null || !isHere(at)) return false;
    // Words that lead to the line of the mark belong to the note.
    final label = _label(words);
    return at >= from && at <= to || label.isEmpty || label == mark.label;
  }

  final text = _Text();
  if (!text.read(notes, part, leadsBack)) return null;
  final linked = text.text.contains('\ufffc');
  final marker = notes.blocks[notes.blockAt(part.start)].style.marker;
  final listed = marker != null && _label(marker) == mark.label;
  final led = text.dropNumber(listed ? '' : mark.label);
  // Without a link back or the number it can be any part of the book.
  if (!linked && !(mark.sure && (listed || led || mark.noted && part.own))) {
    return null;
  }
  final parts = text.parts;
  return parts.isEmpty
      ? null
      : Note(mark.label.length > 8 ? '' : mark.label, from, to, parts);
}

int? _lineStart(Block block, int offset) {
  final i = offset - block.start;
  if (block is! TextBlock || i <= 0) return block.start;
  final line = block.text.lastIndexOf('\n', i - 1) + 1;
  final letter = block.text.indexOf(_letter, line);
  return letter >= 0 && letter < i ? null : block.start + line;
}

/// The note of a mark, or null when its beginning or end is not clear.
Part? _find(Chapter notes, _Mark mark, TextBlock? text) {
  final LinkTarget(:chapter, anchor: id) = mark.link!;
  final whole = (start: 0, end: notes.length, own: false);
  var part = id == null ? whole : notes.parts[id];
  if (part == null) return null;

  final at = notes.anchors[id] ?? 0;
  final i = notes.blockAt(at);
  if (i == notes.blocks.length) return null;
  final first = notes.blocks[i];
  // A note begins a line; the link back leads into the middle of one.
  final start = _lineStart(first, at);
  if (first is! TextBlock || start == null) return null;
  if (text != null && start <= text.start + mark.start) return null;
  final title = _label(first.text.substring(start - first.start));
  final bare = title.isEmpty || title == mark.label;
  if (first.style.keepWithNext && !bare && !mark.noted) return null;

  if (part.end <= first.start) part = whole;
  if (part.own) return (start: start, end: part.end, own: true);

  // An anchor can stand in the empty lines behind the last block.
  var end = min(part.end, notes.length);
  var other = end;
  String? next;
  for (final MapEntry(key: anchor, value: to) in notes.anchors.entries) {
    if (to >= end) continue;
    final line = _lineStart(notes.blocks[notes.blockAt(to)], to);
    if (line == null || line <= start) continue;
    if (_shape(anchor) == _shape(id)) {
      end = line;
      next = anchor;
    } else {
      other = min(other, line);
    }
  }

  final rest = notes.blocksIn(first.end, end);
  final stop = rest
      .where(
        (block) =>
            block is RuleBlock ||
            block.style.keepWithNext ||
            block.style.breakBefore,
      )
      .firstOrNull;
  if (stop != null) {
    // It can also divide a note that has the part for itself.
    if (part.start == first.start) return null;
    end = stop.start;
  }

  // Notes can also stand between the paragraphs of the book, where only
  // a margin of its own tells how long a note is.
  final target = LinkTarget(chapter, next);
  if (text != null &&
      part.start <= text.start &&
      (next == null ||
          rest.whereType<TextBlock>().any(
            (block) => block.runs.any((run) => run.style.link == target),
          ))) {
    final body = bare && rest.isNotEmpty ? rest.first : first;
    final margin = body.style.left;
    final behind = notes.blocksIn(body.end, end);
    final book = behind.where((b) => b.style.left != margin).firstOrNull;
    if (behind.isNotEmpty && margin == text.style.left ||
        book != null && book.style.left != text.style.left) {
      return null;
    }
    end = book?.start ?? end;
  }
  // An anchor of another kind can begin a page or the next note.
  return other < end ? null : (start: start, end: end, own: false);
}

class _Text {
  /// U+FFFC stands for the links back.
  String text = '';
  final _styles = <InlineStyle>[];

  void _add(String part, InlineStyle style) {
    text += part;
    _styles.addAll(List.filled(part.length, style));
  }

  /// False for a text that the panel cannot show.
  bool read(
    Chapter notes,
    Part part,
    bool Function(LinkTarget?, String) leadsBack,
  ) {
    final Part(:start, :end) = part;
    if (end - start > _longest) return false;
    for (final block in notes.blocksIn(start, end)) {
      if (block is ImageBlock && !leadsBack(block.link, '')) return false;
      if (block is! TextBlock) continue;
      if (text.isNotEmpty) {
        final marker = block.style.marker;
        _add(marker == null ? '\n' : '\n$marker ', const InlineStyle());
      }
      var from = max(0, start - block.start);
      for (final TextRun(end: to, :style) in block.runs) {
        final until = min(to, end - block.start);
        if (from >= until) continue;
        final words = block.text.substring(from, until);
        from = until;
        if (leadsBack(style.link, words)) {
          _add('\ufffc' * words.length, style);
        } else if (words.contains('\ufffc')) {
          return false;
        } else {
          _add(words, style);
        }
      }
    }
    return true;
  }

  bool _cut(String pattern) {
    final matches = RegExp(pattern).allMatches(text).toList();
    for (final match in matches.reversed) {
      text = text.replaceRange(match.start, match.end, '');
      _styles.removeRange(match.start, match.end);
    }
    return matches.isNotEmpty;
  }

  /// Drops the number, which is in the title already, or the link back that
  /// stands for it.
  bool dropNumber(String label) {
    var number = '$_link[.:)]?';
    if (label.isNotEmpty) {
      // A letter on its own can be a word of the note.
      final after = _letter.hasMatch(label)
          ? r'(?:[.:)]+\s|\s*\n)'
          : r'[.:)]*(?:\s|$)';
      final n = RegExp.escape(label);
      number += '|\\[$n\\]|\\($n\\)|$n$after';
    }
    _cut('[\u200b\u2060]');
    return _cut('^\\s*(?:$number)');
  }

  List<(String, InlineStyle)> get parts {
    _cut(_link);
    // Without its number, a row of a table begins with the line between cells.
    _cut(r'^[\s|]+|\s+$');
    final parts = <(String, InlineStyle)>[];
    var from = 0;
    for (var i = 1; i <= _styles.length; i++) {
      if (i < _styles.length && _styles[i] == _styles[from]) continue;
      parts.add((text.substring(from, i), _styles[from]));
      from = i;
    }
    return parts;
  }
}
