import 'markup.dart';

final _space = RegExp(r'\s+');
final _comments = RegExp(r'/\*.*?\*/|<!\[CDATA\[|\]\]>|<!--|-->', dotAll: true);
final _brace = RegExp(r'[{}]');
final _supports = RegExp(r'^@supports\s*\(\s*([-a-z]+)\s*:\s*([^()]+)\)$');
final _ident = RegExp(r'([.#]?)([-\w\u0080-\uffff]+|\*)');
final _important = RegExp(r'!\s*important\s*$');

class Element {
  Element(this.tag, this.attributes, this.parent);

  final String tag;
  final Attributes attributes;
  final Element? parent;
  late final classes = _classes();

  List<String> _classes() {
    final names = attributes['class'];
    if (names == null) return const [];
    for (var i = 0; i < names.length; i++) {
      if (names.codeUnitAt(i) <= 32) return names.split(_space);
    }
    return [names];
  }
}

class _Selector {
  _Selector(this.tag, this.id, this.classes);
  final String? tag;
  final String? id;
  final List<String> classes;

  bool matches(Element element) {
    if (tag != null && element.tag != tag) return false;
    if (id != null && element.attributes['id'] != id) return false;
    for (final name in classes) {
      if (!element.classes.contains(name)) return false;
    }
    return true;
  }

  static _Selector? parse(String token) {
    String? tag;
    String? id;
    final classes = <String>[];
    var pos = 0;
    for (final match in _ident.allMatches(token)) {
      if (match.start != pos) return null;
      final name = match[2]!;
      switch (match[1]) {
        case '#':
          id = name;
        case '.':
          classes.add(name);
        default:
          if (pos > 0) return null;
          if (name != '*') tag = name.toLowerCase();
      }
      pos = match.end;
    }
    return pos == token.length ? _Selector(tag, id, classes) : null;
  }
}

class _Rule {
  _Rule(this.selectors, this.priority, this.values, this.order);
  final int order;
  final List<_Selector> selectors;
  final int priority;
  final Map<String, String> values;

  bool matches(Element element) {
    if (!selectors.last.matches(element)) return false;
    var parent = element.parent;
    for (var i = selectors.length - 2; i >= 0; i--) {
      final selector = selectors[i];
      while (parent != null && !selector.matches(parent)) {
        parent = parent.parent;
      }
      if (parent == null) return false;
      parent = parent.parent;
    }
    return true;
  }
}

const _sides = ['margin-top', 'margin-right', 'margin-bottom', 'margin-left'];
const _supported = {
  'margin',
  'margin-top',
  'margin-right',
  'margin-bottom',
  'margin-left',
  'text-align',
  'text-indent',
  'font-weight',
  'font-style',
  'font-variant',
  'font-variant-caps',
  'font-size',
  'display',
  'white-space',
  'visibility',
  'break-before',
  'break-after',
  'vertical-align',
  'text-decoration',
  'text-decoration-line',
  'width',
  'height',
};

Map<String, String> _declarations(String source) {
  final values = <String, String>{};
  for (final piece in source.split(';')) {
    final colon = piece.indexOf(':');
    if (colon < 1) continue;
    var name = piece.substring(0, colon).trim().toLowerCase();
    if (name == 'page-break-before' || name == 'page-break-after') {
      name = name.substring(5);
    }
    if (!_supported.contains(name)) continue;
    if (name == 'font-variant-caps') name = 'font-variant';
    if (name == 'text-decoration-line') name = 'text-decoration';
    final value = piece.substring(colon + 1).trim().toLowerCase();
    if (value.isEmpty) continue;
    final important = value.contains('!') && _important.hasMatch(value);
    final clean = important ? value.replaceFirst(_important, '').trim() : value;
    if (name == 'margin') {
      final parts = clean.split(_space);
      if (parts.length > 4) continue;
      for (var i = 0; i < 4; i++) {
        final index = i == 3 && parts.length == 3 ? 1 : i % parts.length;
        values[important ? '!${_sides[i]}' : _sides[i]] = parts[index];
      }
    } else {
      values[important ? '!$name' : name] = clean;
    }
  }
  return values;
}

bool _applies(String prefix) {
  if (prefix.startsWith('@media')) {
    return !prefix.contains('print') ||
        prefix.contains('screen') ||
        prefix.contains('handheld') ||
        prefix.contains('all');
  }
  final feature = _supports.firstMatch(prefix);
  if (feature == null) return false;
  if (feature[1] == 'display') {
    return const {'none', 'block', 'inline'}.contains(feature[2]!.trim());
  }
  return _supported.contains(feature[1]);
}

class StyleSheet {
  StyleSheet(String css) {
    css = css.replaceAll(_comments, '');
    String? selectors;
    var start = 0;
    var skip = 0;
    for (final brace in _brace.allMatches(css)) {
      final piece = css.substring(start, brace.start);
      start = brace.end;
      if (brace[0] == '{') {
        if (skip > 0) {
          skip++;
          continue;
        }
        final prefix = piece.substring(piece.lastIndexOf(';') + 1).trim();
        if (prefix.startsWith('@')) {
          if (!_applies(prefix.toLowerCase())) skip = 1;
        } else {
          selectors = prefix;
        }
      } else if (skip > 0) {
        skip--;
      } else if (selectors != null) {
        final values = _declarations(piece);
        if (values.isNotEmpty) {
          for (final source in selectors.split(',')) {
            _add(source.trim(), values);
          }
        }
        selectors = null;
      }
    }
  }

  var _count = 0;
  final _byKey = <String, List<_Rule>>{};

  void _add(String source, Map<String, String> values) {
    if (source.isEmpty) return;
    final selectors = <_Selector>[];
    var priority = 0;
    for (final part in source.split(_space)) {
      final selector = _Selector.parse(part);
      if (selector == null) return;
      selectors.add(selector);
      if (selector.tag != null) priority++;
      priority += selector.classes.length << 10;
      if (selector.id != null) priority += 1 << 20;
    }
    final last = selectors.last;
    final key = last.id != null
        ? '#${last.id}'
        : last.classes.isNotEmpty
        ? '.${last.classes.first}'
        : last.tag ?? '*';
    (_byKey[key] ??= []).add(_Rule(selectors, priority, values, _count++));
  }
}

class Cascade {
  final sheets = <StyleSheet>[];

  Map<String, String> match(Element element) {
    final inline = element.attributes['style'];
    if (sheets.isEmpty && inline == null) return const {};
    final rules = <(_Rule, int)>[];
    var offset = 0;
    for (final sheet in sheets) {
      void add(String key) {
        final candidates = sheet._byKey[key];
        if (candidates == null) return;
        for (final rule in candidates) {
          if (!rule.matches(element)) continue;
          rules.add((rule, offset + rule.order));
        }
      }

      add('*');
      add(element.tag);
      final id = element.attributes['id'];
      if (id != null) add('#$id');
      for (final name in element.classes) {
        add('.$name');
      }
      offset += sheet._count;
    }
    if (rules.isEmpty && inline == null) return const {};
    if (rules.length > 1) {
      rules.sort((a, b) {
        final priority = a.$1.priority.compareTo(b.$1.priority);
        return priority != 0 ? priority : a.$2.compareTo(b.$2);
      });
    }
    final result = <String, String>{};
    for (final (rule, _) in rules) {
      result.addAll(rule.values);
    }
    if (inline != null) result.addAll(_declarations(inline));
    for (final key
        in result.keys.where((key) => key.startsWith('!')).toList()) {
      result[key.substring(1)] = result.remove(key)!;
    }
    return result;
  }
}
