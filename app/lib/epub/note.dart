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
final _short = RegExp(r'^[\p{L}\p{N}*†‡§¶‖#,.–-]{1,8}$', unicode: true);
final _number = RegExp(
  r'^(?:\p{N}{1,4}|[*†‡§¶‖#]{1,4}|\p{L}{1,2}|[ivxlc]{1,6})$',
  unicode: true,
  caseSensitive: false,
);

const _removed = r'(?:\[\s*\ufffc+\s*\]|\(\s*\ufffc+\s*\)|\ufffc+)';
final _leadingLink = RegExp('^\\s*$_removed[.:)]?');
final _link = RegExp(_removed);
final _invisible = RegExp('[\u200b\u2060]');
final _edges = RegExp(r'^\s+|\s+$');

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
String _shape(String anchor) => anchor.replaceAll(_digits, '#');

class _Mark {
  _Mark(TextBlock block, int offset) {
    for (final TextRun(end: to, :style) in block.runs) {
      if (style.link != link) {
        if (offset < end) break;
        start = end;
        link = style.link;
        raised = true;
        noted = false;
      }
      raised &=
          style.shift == TextShift.superscript ||
          block.text.substring(end, to).trim().isEmpty;
      noted |= style.note;
      end = to;
    }
    label = _label(block.text.substring(start, end));
    final before = block.text.substring(0, start).split('\n').last;
    first = !_letterOrDigit.hasMatch(before);
  }

  int start = 0;
  int end = 0;
  LinkTarget? link;
  bool raised = true;
  bool noted = false;
  late final String label;
  late final bool first;

  bool get sure => noted || raised && _short.hasMatch(label);
}

Note? findNote(
  Chapter content,
  int chapter,
  int offset,
  Chapter Function(int) open,
) {
  final index = content.blockAt(offset);
  final block = content.blocks[index];
  if (block is! TextBlock) return null;
  final mark = _Mark(block, offset - block.start);
  final link = mark.link;
  if (link == null ||
      !mark.sure && (mark.first || !_number.hasMatch(mark.label))) {
    return null;
  }
  // A link back from a note looks the same when the mark begins a line.
  if (mark.first && link.chapter < chapter) return null;
  bool isHere(int? at) => at != null && content.blockAt(at) == index;
  // Only a link back proves a number. Without a place for it, reading the other
  // chapter would only delay the jump.
  if (!mark.sure && !content.anchors.values.any(isHere)) return null;

  final here = link.chapter == chapter;
  final notes = here ? content : open(link.chapter);
  final range = _range(notes, mark, here ? offset : null);
  if (range == null) return null;
  final (start, end) = range;
  if (here && start <= offset && (mark.first || offset < end)) return null;

  final raw = _read(
    notes,
    start,
    end,
    mark,
    (link) => link?.chapter == chapter && isHere(content.anchors[link?.anchor]),
  );
  if (raw == null) return null;
  final text = _clean(raw.$1, raw.$2, mark.label);
  return text.isEmpty
      ? null
      : Note(
          mark.label.length > 8 ? '' : mark.label,
          block.start + mark.start,
          block.start + mark.end,
          text,
        );
}

int? _lineStart(Block block, int offset) {
  final i = offset - block.start;
  if (block is! TextBlock || i <= 0) return block.start;
  final before = block.text.substring(0, i).split('\n').last;
  return _letter.hasMatch(before) ? null : offset - before.length;
}

(int, int)? _range(Chapter notes, _Mark mark, int? markAt) {
  final id = mark.link!.anchor;
  final at = id == null ? 0 : notes.anchors[id];
  var part = id == null
      ? (start: 0, end: notes.length, own: true)
      : notes.parts[id];
  if (at == null || part == null) return null;

  final blocks = notes.blocks;
  final i = notes.blockAt(at);
  if (i == blocks.length) return null;
  final first = blocks[i];
  // A note begins a line; the link back leads into the middle of one.
  final start = _lineStart(first, at);
  if (first is! TextBlock || start == null) return null;
  final title = _label(first.text.substring(start - first.start));
  final bare = title.isEmpty || title == mark.label;
  if (first.style.keepWithNext && !bare && !mark.noted) return null;

  if (part.end <= first.start) {
    part = (start: 0, end: notes.length, own: false);
  }
  if (part.own) return (start, part.end);

  // An anchor can stand in the empty lines behind the last block.
  var end = min(part.end, notes.length);
  String? next;
  final shape = _shape(id!);
  for (final MapEntry(key: anchor, value: to) in notes.anchors.entries) {
    if (to <= at || to >= end || _shape(anchor) != shape) continue;
    final line = _lineStart(blocks[notes.blockAt(to)], to);
    if (line == null || line <= start) continue;
    end = line;
    next = anchor;
  }
  // Notes can also stand between the paragraphs of the book.
  final mixed = next == null
      ? markAt != null && part.start <= markAt && markAt < part.end
      : _leadsTo(notes, i + 1, end, LinkTarget(mark.link!.chapter, next));
  for (var j = i + 1; j < blocks.length && blocks[j].start < end; j++) {
    final Block(:start, :style) = blocks[j];
    if (blocks[j] is RuleBlock || style.keepWithNext || style.breakBefore) {
      end = start;
    }
  }
  if (mixed) {
    end = min(end, blocks[bare && i + 1 < blocks.length ? i + 1 : i].end);
  }
  return (start, end);
}

bool _leadsTo(Chapter notes, int from, int end, LinkTarget target) {
  for (var i = from; i < notes.blocks.length; i++) {
    final block = notes.blocks[i];
    if (block.start >= end) break;
    if (block is TextBlock &&
        block.runs.any((run) => run.style.link == target)) {
      return true;
    }
  }
  return false;
}

/// The text with its style for each character and U+FFFC for the links back.
(String, List<InlineStyle>)? _read(
  Chapter notes,
  int start,
  int end,
  _Mark mark,
  bool Function(LinkTarget?) leadsBack,
) {
  if (end - start > _longest) return null;
  final text = StringBuffer();
  final styles = <InlineStyle>[];
  void add(String part, InlineStyle style) {
    text.write(part);
    styles.addAll(List.filled(part.length, style));
  }

  var proved = mark.sure;
  for (var i = notes.blockAt(start); i < notes.blocks.length; i++) {
    final block = notes.blocks[i];
    if (block.start >= end) break;
    if (block is ImageBlock && !leadsBack(block.link)) return null;
    if (block is! TextBlock) continue;
    if (styles.isNotEmpty) add('\n', const InlineStyle());
    var run = 0;
    for (final TextRun(end: to, :style) in block.runs) {
      final from = max(run, start - block.start);
      final until = min(to, end - block.start);
      run = to;
      if (from >= until) continue;
      final part = block.text.substring(from, until);
      if (leadsBack(style.link)) {
        proved = true;
        add('\ufffc' * part.length, style);
      } else if (part.contains('\ufffc')) {
        return null;
      } else {
        add(part, style);
      }
    }
  }
  return proved ? (text.toString(), styles) : null;
}

/// Without the links back and the number, which is in the title already.
List<(String, InlineStyle)> _clean(
  String text,
  List<InlineStyle> styles,
  String label,
) {
  bool cut(RegExp pattern) {
    final matches = pattern.allMatches(text).toList();
    for (final match in matches.reversed) {
      text = text.replaceRange(match.start, match.end, '');
      styles.removeRange(match.start, match.end);
    }
    return matches.isNotEmpty;
  }

  cut(_invisible);
  if (!cut(_leadingLink) && label.isNotEmpty) {
    // A letter on its own can be a word of the note.
    final after = _letter.hasMatch(label)
        ? r'(?:[.:)]+\s|\s*\n)'
        : r'[.:)]*(?:\s|$)';
    final number = RegExp.escape(label);
    cut(RegExp('^\\s*(?:\\[$number\\]|\\($number\\)|$number$after)'));
  }
  cut(_link);
  cut(_edges);

  final parts = <(String, InlineStyle)>[];
  var from = 0;
  for (var i = 1; i <= styles.length; i++) {
    if (i < styles.length && styles[i] == styles[from]) continue;
    parts.add((text.substring(from, i), styles[from]));
    from = i;
  }
  return parts;
}
