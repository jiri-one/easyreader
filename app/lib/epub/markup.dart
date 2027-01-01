import 'dart:typed_data';

import 'encoding.dart';
import 'entities.dart';

typedef Attributes = Map<String, String>;

final whitespace = RegExp(r'\s+');

/// Roles repeat the types of EPUB with a `doc-` prefix.
bool hasType(Attributes attrs, Set<String> types) {
  final type = attrs['epub:type'] ?? attrs['type'];
  final role = attrs['role'];
  return type != null && type.split(whitespace).any(types.contains) ||
      role != null &&
          role
              .split(whitespace)
              .any((role) => types.any((type) => role == 'doc-$type'));
}

const _void = {
  'area',
  'base',
  'br',
  'col',
  'embed',
  'hr',
  'img',
  'input',
  'link',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
};

const blockTags = {
  'address',
  'article',
  'aside',
  'blockquote',
  'body',
  'caption',
  'center',
  'dd',
  'div',
  'dl',
  'dt',
  'figcaption',
  'figure',
  'footer',
  'form',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'hgroup',
  'hr',
  'li',
  'main',
  'nav',
  'ol',
  'p',
  'pre',
  'section',
  'table',
  'tbody',
  'tfoot',
  'thead',
  'tr',
  'ul',
};

bool _letter(int c) => (c | 32) >= 97 && (c | 32) <= 122;

bool _nameChar(int c) =>
    _letter(c) ||
    c >= 128 ||
    (c >= 48 && c <= 57) ||
    c == 45 ||
    c == 46 ||
    c == 58 ||
    c == 95;

final _scriptEnd = RegExp(r'</script\s*>', caseSensitive: false);
final _styleEnd = RegExp(r'</style\s*>', caseSensitive: false);
final _body = RegExp(r'<body[\s>]', caseSensitive: false);

bool scanMarkup(
  String source, {
  required void Function(String tag, Attributes attributes) open,
  void Function(String tag)? close,
  void Function(String text)? text,
  int Function(String source, int start)? readText,
  bool html = false,
  Uint8List? bytes,
}) {
  String slice(int start, int end) {
    if (bytes != null) {
      for (var i = start; i < end; i++) {
        if (bytes[i] >= 128) return decodeUtf8Span(bytes, start, end);
      }
    }
    return source.substring(start, end);
  }

  final stack = <String>[];
  void pop(int index) {
    while (stack.length > index) {
      final tag = stack.removeLast();
      close?.call(tag);
    }
  }

  void autoClose(String tag) {
    if (stack.isEmpty) return;
    if (blockTags.contains(tag)) {
      if (stack.last == 'head' || stack.last == 'title') {
        final head = stack.lastIndexOf('head');
        pop(head == -1 ? stack.length - 1 : head);
      }
      for (var i = stack.length - 1; i >= 0; i--) {
        final parent = stack[i];
        if (parent == 'p') {
          pop(i);
          break;
        }
        if (blockTags.contains(parent)) break;
      }
    }
    final boundary = switch (tag) {
      'li' => const {'ol', 'ul'},
      'td' || 'th' => const {'tr', 'table'},
      'tr' => const {'table'},
      'dt' || 'dd' => const {'dl'},
      'a' => const {'body', 'p', 'li', 'div'},
      _ => null,
    };
    if (boundary == null) return;
    for (var i = stack.length - 1; i >= 0; i--) {
      final parent = stack[i];
      if (boundary.contains(parent)) break;
      if (tag == parent ||
          (tag == 'td' && parent == 'th') ||
          (tag == 'th' && parent == 'td') ||
          (tag == 'dt' && parent == 'dd') ||
          (tag == 'dd' && parent == 'dt')) {
        pop(i);
        break;
      }
    }
  }

  final n = source.length;
  var pos = 0;
  while (pos < n) {
    if (source.codeUnitAt(pos) != 60) {
      if (readText != null) pos = readText(source, pos);
      if (pos == n) break;
      if (source.codeUnitAt(pos) != 60) {
        final next = source.indexOf('<', pos);
        text?.call(decodeEntities(slice(pos, next < 0 ? n : next)));
        if (next < 0) break;
        pos = next;
      }
    }
    final lt = pos++;
    if (pos < n && source.codeUnitAt(pos) == 33) {
      if (source.startsWith('!--', pos)) {
        final end = source.indexOf('-->', pos + 3);
        if (end < 0) break;
        pos = end + 3;
      } else if (source.startsWith('![CDATA[', pos)) {
        final end = source.indexOf(']]>', pos + 8);
        text?.call(slice(pos + 8, end < 0 ? n : end));
        if (end < 0) break;
        pos = end + 3;
      } else {
        var brackets = 0;
        while (pos < n) {
          final c = source.codeUnitAt(pos++);
          if (c == 91) brackets++;
          if (c == 93) brackets--;
          if (c == 62 && brackets <= 0) break;
        }
      }
      continue;
    }
    if (pos < n && source.codeUnitAt(pos) == 63) {
      var end = source.indexOf('?>', pos);
      if (end < 0) end = source.indexOf('>', pos);
      if (end < 0) break;
      pos = end + (source.codeUnitAt(end) == 63 ? 2 : 1);
      continue;
    }
    final closing = pos < n && source.codeUnitAt(pos) == 47;
    if (closing) pos++;
    if (pos == n || !_letter(source.codeUnitAt(pos))) {
      text?.call(closing ? '</' : '<');
      continue;
    }
    final start = pos;
    while (pos < n && _nameChar(source.codeUnitAt(pos))) {
      pos++;
    }
    var tag = slice(start, pos).toLowerCase();
    final colon = tag.lastIndexOf(':');
    if (colon >= 0) tag = tag.substring(colon + 1);

    Attributes? attributes;
    var empty = false;
    while (pos < n) {
      final c = source.codeUnitAt(pos);
      if (c == 62 || c == 60) break;
      if (c == 47 && pos + 1 < n && source.codeUnitAt(pos + 1) == 62) {
        empty = true;
        pos++;
        break;
      }
      if (!_nameChar(c)) {
        pos++;
        continue;
      }
      final nameStart = pos++;
      while (pos < n && _nameChar(source.codeUnitAt(pos))) {
        pos++;
      }
      final key = slice(nameStart, pos).toLowerCase();
      while (pos < n && source.codeUnitAt(pos) <= 32) {
        pos++;
      }
      var value = '';
      if (pos < n && source.codeUnitAt(pos) == 61) {
        pos++;
        while (pos < n && source.codeUnitAt(pos) <= 32) {
          pos++;
        }
        if (pos >= n) break;
        final quote = source.codeUnitAt(pos);
        if (quote == 34 || quote == 39) {
          final from = ++pos;
          while (pos < n &&
              source.codeUnitAt(pos) != quote &&
              source.codeUnitAt(pos) != 60) {
            pos++;
          }
          if (pos >= n || source.codeUnitAt(pos) != quote) {
            final end = source.indexOf('>', from);
            if (end >= from && end < pos) pos = end;
            value = slice(from, pos);
          } else {
            value = slice(from, pos++);
          }
        } else {
          final from = pos;
          while (pos < n) {
            final ch = source.codeUnitAt(pos);
            if (ch <= 32 ||
                ch == 62 ||
                ch == 60 ||
                (ch == 47 && source.startsWith('/>', pos))) {
              break;
            }
            pos++;
          }
          value = slice(from, pos);
        }
      }
      (attributes ??= {})[key] = decodeEntities(value);
    }
    if (pos == n || source.codeUnitAt(pos) == 60) {
      text?.call(decodeEntities(slice(lt, pos)));
      continue;
    }
    pos++;
    if (closing) {
      final index = stack.lastIndexOf(tag);
      if (index >= 0) pop(index);
      continue;
    }
    if (html) autoClose(tag);
    open(tag, attributes ?? const {});
    if (empty || (html && _void.contains(tag))) {
      close?.call(tag);
    } else if (html && (tag == 'script' || tag == 'style')) {
      // A raw text boundary can contain Unicode whitespace.
      if (bytes != null) return false;
      final end = (tag == 'style' ? _styleEnd : _scriptEnd)
          .allMatches(source, pos)
          .firstOrNull;
      final until =
          end?.start ?? _body.allMatches(source, pos).firstOrNull?.start ?? n;
      if (tag == 'style') text?.call(source.substring(pos, until));
      pos = end?.end ?? until;
      close?.call(tag);
    } else {
      stack.add(tag);
    }
  }
  pop(0);
  return true;
}
