import 'css.dart';
import 'markup.dart';
import 'model.dart';

final _length = RegExp(r'^([+-]?(?:\d+(?:\.\d*)?|\.\d+))([a-z%]*)$');

double? _pixels(String? value, double em, double root, double percent) {
  if (value == null || value == 'auto') return null;
  if (value == '0') return 0;
  final match = _length.firstMatch(value);
  if (match == null) return null;
  final n = double.tryParse(match[1]!);
  if (n == null || !n.isFinite) return null;
  return switch (match[2]) {
    'px' || '' => n,
    'pt' => n * 4 / 3,
    'pc' => n * 16,
    'in' => n * 96,
    'cm' => n * 96 / 2.54,
    'mm' => n * 96 / 25.4,
    'em' => n * em,
    'rem' => n * root,
    'ex' || 'ch' => n * em * .5,
    '%' => n * percent / 100,
    _ => null,
  };
}

double? imageDimension(String? value) {
  if (value == null || value.endsWith('%')) return null;
  final size = _pixels(value.trim().toLowerCase(), 16, 16, 0);
  return size != null && size.isFinite && size > 0 ? size : null;
}

bool _pageBreak(String? value) =>
    value == 'always' || value == 'page' || value == 'left' || value == 'right';

double _fontSize(String? value, double parent, double root, double fallback) {
  if (value == null) return fallback;
  return switch (value) {
    'x-small' || 'xx-small' => 10,
    'small' => 13,
    'medium' => 16,
    'large' => 18,
    'x-large' => 24,
    'xx-large' => 32,
    'smaller' => parent / 1.2,
    'larger' => parent * 1.2,
    'inherit' => parent,
    _ => _pixels(value, parent, root, parent) ?? fallback,
  };
}

const _headingScale = {
  'h1': 1.8,
  'h2': 1.55,
  'h3': 1.35,
  'h4': 1.25,
  'h5': 1.15,
  'h6': 1.1,
};

class Format {
  const Format({
    this.inline = const InlineStyle(),
    this.block = const BlockStyle(),
    this.language,
    this.breakAfter = false,
    this.isBlock = false,
  });

  final InlineStyle inline;
  final BlockStyle block;
  final String? language;
  final bool breakAfter;
  final bool isBlock;
}

class Formatter {
  double _root = 16;
  double _body = 16;

  Format resolve(
    Element element,
    Format parent,
    Map<String, String> css,
    LinkTarget? link,
  ) {
    final tag = element.tag;
    final attrs = element.attributes;
    final outer = tag == 'html' || tag == 'body';
    final block = blockTags.contains(tag) || css['display'] == 'block';
    final heading = _headingScale[tag];
    final base = parent.inline;
    final size = css['font-size'];
    if (outer) {
      _body = _fontSize(size, _root, _root, _root).clamp(4.0, 96.0);
      if (tag == 'html') _root = _body;
    }
    var scale = base.scale;
    if (heading != null || !block && !outer) {
      final fallback =
          heading ??
          switch (tag) {
            'small' => .83 * base.scale,
            'big' => 1.2 * base.scale,
            _ => base.scale,
          };
      scale =
          (_fontSize(size, base.scale * _body, _root, fallback * _body) / _body)
              .clamp(heading == null ? .6 : 1.05, 2.5);
    }
    final decoration = css['text-decoration'];
    final weight = css['font-weight'];
    final inline = InlineStyle(
      bold:
          heading != null ||
          tag == 'th' ||
          switch (weight) {
            'normal' || 'lighter' => false,
            'bold' || 'bolder' => true,
            null => tag == 'strong' || tag == 'b' || base.bold,
            _ => (int.tryParse(weight) ?? (base.bold ? 700 : 400)) >= 600,
          },
      italic: switch (css['font-style']) {
        'normal' => false,
        'italic' || 'oblique' => true,
        _ =>
          base.italic || const {'i', 'em', 'cite', 'dfn', 'var'}.contains(tag),
      },
      monospace:
          base.monospace ||
          const {'code', 'pre', 'kbd', 'tt', 'samp'}.contains(tag),
      smallCaps: switch (css['font-variant']) {
        'normal' => false,
        'small-caps' || 'all-small-caps' => true,
        _ => base.smallCaps,
      },
      underline:
          decoration?.contains('underline') ??
          (base.underline || tag == 'u' || tag == 'ins' || link != null),
      strikethrough:
          decoration?.contains('line-through') ??
          (base.strikethrough || tag == 's' || tag == 'del' || tag == 'strike'),
      shift: switch (css['vertical-align']) {
        'super' => TextShift.superscript,
        'sub' => TextShift.subscript,
        'baseline' => TextShift.none,
        _ when tag == 'sup' => TextShift.superscript,
        _ when tag == 'sub' => TextShift.subscript,
        _ => base.shift,
      },
      scale: scale,
      link: link ?? base.link,
      note:
          base.note ||
          tag == 'a' && hasType(attrs, const {'noteref', 'doc-noteref'}),
    );

    final inherited = parent.block;
    final language =
        (attrs['xml:lang'] ?? attrs['lang'])?.toLowerCase() ?? parent.language;
    final preformatted = switch (css['white-space']) {
      'pre' || 'pre-wrap' || 'break-spaces' => true,
      'normal' || 'nowrap' => false,
      _ => tag == 'pre' || inherited.preformatted,
    };
    if (!block && !outer && preformatted == inherited.preformatted) {
      return Format(inline: inline, block: inherited, language: language);
    }

    double length(String name, double fallback) {
      final value = _pixels(css[name], scale * _body, _root, 24 * _body);
      return value == null ? fallback : value / _body;
    }

    final quote = tag == 'blockquote';
    final left = outer
        ? 0.0
        : length('margin-left', quote || tag == 'dd' ? 1.5 : 0);
    final right = outer ? 0.0 : length('margin-right', quote ? 1.5 : 0);
    final align = switch (css['text-align'] ??
        attrs['align']?.toLowerCase() ??
        tag) {
      'center' => BlockAlign.center,
      'right' || 'end' => BlockAlign.end,
      'left' ||
      'start' ||
      'justify' => heading == null ? null : BlockAlign.start,
      _ => inherited.align ?? (heading == null ? null : BlockAlign.start),
    };
    // Paragraphs without any style of the book would run into each other.
    final plain =
        tag == 'p' &&
        align == null &&
        inherited.indent == 0 &&
        element.parent?.tag != 'li' &&
        !css.containsKey('margin-top') &&
        !css.containsKey('margin-bottom');
    final indent = length('text-indent', plain ? 1.2 : inherited.indent);
    final after = css['break-after'];
    return Format(
      inline: inline,
      language: language,
      isBlock: block,
      breakAfter: _pageBreak(after),
      block: BlockStyle(
        align: align,
        indent: indent.clamp(-3.0, 3.0),
        left: (left + inherited.left).clamp(0.0, 3.0),
        right: (right + inherited.right).clamp(0.0, 3.0),
        top: outer
            ? 0
            : length('margin-top', heading == null ? 0 : 1).clamp(0.0, 3.0),
        bottom: outer
            ? 0
            : length('margin-bottom', heading == null ? 0 : .5).clamp(0.0, 3.0),
        preformatted: preformatted,
        breakBefore: _pageBreak(css['break-before']),
        keepWithNext:
            heading != null || after == 'avoid' || after == 'avoid-page',
      ),
    );
  }
}
