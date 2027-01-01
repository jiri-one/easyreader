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
// A table has a line between its cells.
const _cell = r'(?:\s*\|\s)?';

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

/// A link with all its words, whatever their styles are.
class _Link {
  _Link(this.block, int offset) {
    for (final TextRun(end: to, :style) in block.runs) {
      if (style.link != target) {
        if (offset < end) break;
        start = end;
        target = style.link;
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
  LinkTarget? target;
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
  final mark = _Link(block, offset - block.start);
  final target = mark.target;
  // Notes follow their marks, so a link backwards returns from a note.
  if (target == null || target.chapter < chapter || !mark.possible) return null;
  bool isHere(int at) => at >= block.start && at < block.end;
  // Only a link back proves a number. Without a place for it, another chapter
  // would be read in vain.
  if (!mark.sure && !content.anchors.values.any(isHere)) return null;

  final here = target.chapter == chapter;
  final notes = here ? content : open(target.chapter);
  final part = _find(notes, mark, here ? block : null);
  if (part == null) return null;

  final from = block.start + mark.start, to = block.start + mark.end;
  bool leadsBack(LinkTarget? link, String label) {
    final at = link?.chapter == chapter ? content.anchors[link?.anchor] : null;
    if (at == null || !isHere(at)) return false;
    // Words that lead to the line of the mark belong to the note.
    return at >= from && at < to || label.isEmpty || label == mark.label;
  }

  final text = _Text();
  if (!text.read(notes, part, leadsBack)) return null;
  final title = mark.label.length > 8 ? '' : mark.label;
  final marker = part.marker;
  // Without a link back or the number it can be any part of the book.
  final proven =
      text.dropLinks(title) ||
      mark.noted && part.own ||
      mark.sure &&
          (marker != null && _label(marker) == title || text.dropNumber(title));
  final parts = text.parts;
  return !proven || parts.isEmpty ? null : Note(title, from, to, parts);
}

int? _lineStart(Block block, int offset) {
  final i = offset - block.start;
  if (block is! TextBlock || i <= 0) return block.start;
  final line = block.text.lastIndexOf('\n', i - 1) + 1;
  final before = block.text.substring(line, i);
  return before.contains(_letter) ? null : block.start + line;
}

/// The note of a mark, or null when its beginning or end is not clear.
Part? _find(Chapter notes, _Link mark, TextBlock? text) {
  final id = mark.target!.anchor;
  final whole = (start: 0, end: notes.length, own: false, marker: null);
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
  if (part.own) return part;

  // An anchor can stand in the empty lines behind the last block.
  var end = min(part.end, notes.length);
  var other = end;
  for (final MapEntry(key: anchor, value: to) in notes.anchors.entries) {
    if (to <= start || to >= end) continue;
    final line = _lineStart(notes.blocks[notes.blockAt(to)], to);
    if (line == null || line <= start) continue;
    if (_shape(anchor) == _shape(id)) {
      end = line;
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

  // Among the paragraphs of the book only a margin of its own tells where
  // a note ends, and only a link back proves such a guess.
  if (text != null && part.start <= text.start) {
    final body = bare && rest.isNotEmpty ? rest.first : first;
    final margin = body.style.left;
    final behind = notes.blocksIn(body.end, end);
    final book = behind.where((b) => b.style.left != margin).firstOrNull;
    if (behind.isNotEmpty && margin == text.style.left ||
        book != null &&
            (book.style.left != text.style.left ||
                first.runs.every((run) => run.style.link == null))) {
      return null;
    }
    end = book?.start ?? end;
  }
  // An anchor of another kind can begin a page or the next note.
  return other < end
      ? null
      : (start: start, end: end, own: false, marker: part.marker);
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
    final Part(:start, :end, marker: number) = part;
    if (end - start > _longest) return false;
    for (final block in notes.blocksIn(start, end)) {
      if (block is ImageBlock && !leadsBack(block.link, '')) return false;
      if (block is! TextBlock) continue;
      final first = text.isEmpty, marker = block.style.marker;
      if (!first) _add('\n', const InlineStyle());
      if (marker != null && !(first && marker == number)) {
        _add('$marker ', const InlineStyle());
      }
      var from = max(0, start - block.start);
      for (final TextRun(end: to, :style) in block.runs) {
        final until = min(to, end - block.start);
        if (from >= until) continue;
        final words = block.text.substring(from, until);
        final link = style.link;
        final back = link != null && leadsBack(link, _Link(block, from).label);
        from = until;
        if (back) {
          _add('\ufffc' * words.length, style);
        } else if (words.contains('\ufffc')) {
          return false;
        } else {
          _add(words, style);
        }
      }
    }
    _cut('[\u200b\u2060]');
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

  bool dropLinks(String number) {
    final n = RegExp.escape(number);
    // A number beside the link back belongs to it.
    return _cut('^\\s*(?:[\\[(]?$n[\\]).:|\\s]*)?$_link[\\]).:]?$_cell|$_link');
  }

  /// Only for a proof: any other number can belong to the text.
  bool dropNumber(String number) {
    if (number.isEmpty) return false;
    final raised = _styles
        .takeWhile((style) => style.shift == TextShift.superscript)
        .length;
    // Without its style or a space, a number can belong to the text, and a
    // letter can even be a word.
    final after = _label(text.substring(0, raised)) == number
        ? '[.:)]*'
        : _letter.hasMatch(number)
        ? r'(?:[.:)]+\s|\s*\n)'
        : _digits.hasMatch(number)
        ? r'[.:)]*(?:\s|$)'
        : '(?![*†‡§¶‖#])[.:)]*';
    final n = RegExp.escape(number);
    return _cut('^\\s*(?:\\[$n\\]|\\($n\\)|$n$after)$_cell');
  }

  List<(String, InlineStyle)> get parts {
    _cut(r'^\s+|\s+$');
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
