import 'package:easyreader/epub/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture.dart';

void main() {
  test('styles below the head apply to earlier paragraphs', () {
    for (final tag in [
      '<link rel="stylesheet" href="../a.css"/>',
      '<STYLE>p {font-weight:bold}</STYLE>',
    ]) {
      final book = openBook(
        '<head><link rel="icon" href="icon"/></head><body><p>First</p>$tag</body>',
        resources: {'OPS/a.css': 'p {font-weight:bold}'},
      );
      final block = book.chapter(0).blocks.single as TextBlock;
      expect(block.runs.single.style.bold, isTrue);
    }
  });

  test('cascade orders selectors across linked, embedded and inline rules', () {
    final book = openBook(
      '''<html><head><link rel="stylesheet" href="../a.css"/>
      <style>
        p, h1 { text-align: left; }
        p.late { text-align: center; }
        .high {font-weight:normal}
        .early {font-weight:bold}
        .hide { display: none; }
      </style></head>
      <body><section class="part">
      <p id="special" class="late"><span><em>word</em></span></p>
      <p class="late early high">later</p>
      <p class="late" style="text-align:justify;font-style:italic">inline</p>
      <p class="hide">secret</p><p>plain</p>
      </section></body></html>''',
      resources: {
        'OPS/a.css': '''@charset "utf-8";
        /* comment */ p.late { text-align: right }
        #special { text-align:right; font-weight:bold }
        section.part p#special em { font-style:normal; text-decoration:underline }
        .hide {display:block}
      ''',
      },
    );
    final blocks = book.chapter(0).blocks.cast<TextBlock>();
    expect(blocks.map((b) => b.text), ['word', 'later', 'inline', 'plain']);
    expect(blocks.map((b) => b.style.align), [
      BlockAlign.end,
      BlockAlign.center,
      null,
      null,
    ]);
    expect(
      blocks.first.runs.single.style,
      const InlineStyle(bold: true, underline: true),
    );
    expect(blocks[1].runs.single.style.bold, isTrue);
    expect(blocks[2].runs.single.style.italic, isTrue);
    expect(blocks.last.runs.single.style.italic, isFalse);
  });

  test('the reader decides about justification, but not of headings', () {
    final blocks = openBook('''<style>body {text-align: justify}</style><body>
      <h2>Title</h2><h2 style="text-align:center">Centered</h2>
      <p style="text-align:left">left</p><p>inherited</p>
      <p style="text-align:center">center</p></body>''').chapter(0).blocks;
    expect(blocks.map((b) => b.style.align), [
      BlockAlign.start,
      BlockAlign.center,
      null,
      null,
      BlockAlign.center,
    ]);
  });

  test('sibling classes and their parents determine inherited styles', () {
    final blocks = openBook('''<style>
    .a {font-weight:bold} .b {font-style:italic} div .a {display:none}
    </style><body><p class="a">A</p><p class="a">A</p><p class="b">B</p>
    <p>plain</p><div><p class="a">hidden</p></div></body>''').chapter(0).blocks;
    expect(blocks.cast<TextBlock>().map((b) => b.runs.single.style), const [
      InlineStyle(bold: true),
      InlineStyle(bold: true),
      InlineStyle(italic: true),
      InlineStyle(),
    ]);
  });

  test('paragraphs without a style of their own are indented', () {
    final blocks = openBook('''<body><p>plain</p>
    <p style="text-indent:0">flush</p><p style="margin:1em 0">spaced</p>
    <ul><li><p>item</p></li></ul><div>div</div>
    <div style="text-align:center"><p>centered</p></div>
    <p style="text-align:center">centered</p></body>''').chapter(0).blocks;
    expect(blocks.map((b) => b.style.indent), [1.2, 0, 0, 0, 0, 0, 0]);
  });

  test('bounded margins and page breaks survive nested blocks', () {
    final blocks = openBook('''<body style="margin:3em 80px">
    <p>normal</p><section style="page-break-before:always"><p style="margin:1em 2em .5em 1.5em;text-indent:-.5em">indent</p></section>
    <p style="margin:999em;text-indent:300px;break-after:page">huge</p>
    <p>new</p><p style="break-after:avoid">keep</p><p>next</p>
    </body>''').chapter(0).blocks;
    final normal = blocks.first.style;
    expect(
      (normal.left, normal.right, normal.top, normal.bottom),
      (0, 0, 0, 0),
    );
    final s = blocks[1].style;
    expect((s.top, s.right, s.bottom, s.left, s.indent), (1, 2, .5, 1.5, -.5));
    expect(s.breakBefore, isTrue);
    expect(blocks[2].style.left, lessThanOrEqualTo(3));
    expect(blocks[2].style.indent, lessThanOrEqualTo(3));
    expect(blocks[3].style.breakBefore, isTrue);
    expect(blocks[4].style.keepWithNext, isTrue);
    expect(blocks.last.style.breakBefore, isFalse);
  });

  test('body scale stays one and inline sizes compose relative to it', () {
    final blocks = openBook(
      '''<style>body{font-size:20px}p{font-size:45px}h2{font-size:30px}
      .inner{font-size:80%;font-variant:small-caps} .up{vertical-align:super;font-weight:600}</style>
      <body><h2>Title</h2><p>A<span style="font-size:1.5em">B<span class="inner">C</span></span>D</p>
      <p><sub>x</sub><span class="up">y</span><del>z</del><u>u</u><code>c</code></p>
      <p style="white-space:pre">  pre   served</p></body>''',
    ).chapter(0).blocks.cast<TextBlock>();
    final heading = blocks.first;
    expect(heading.style.keepWithNext, isTrue);
    expect(
      heading.runs.single.style,
      const InlineStyle(bold: true, scale: 1.5),
    );
    expect(blocks[1].runs.map((r) => r.style.scale), [
      1,
      1.5,
      closeTo(1.2, .001),
      1,
    ]);
    expect(blocks[1].runs[2].style.smallCaps, isTrue);
    final styles = blocks[2].runs.map((r) => r.style).toList();
    expect(styles[0].shift, TextShift.subscript);
    expect(styles[1].shift, TextShift.superscript);
    expect(styles[1].bold, isTrue);
    expect(styles[2].strikethrough, isTrue);
    expect(styles[3].underline, isTrue);
    expect(styles[4].monospace, isTrue);
    expect(blocks.last.text, '  pre   served');
    expect(blocks.last.style.preformatted, isTrue);
  });

  test('embedded CDATA, compatibility rules and print styles', () {
    final chapter = openBook(
      """<head><style><![CDATA[
        section h2{display:none}
        @supports(font-size: 0){ section h2 {display:block} }
        @media print {p {display:none}}
        @media screen, handheld {.screen {font-style: italic}}
        @supports(display:flex) {p {display:none}}
        h2{font-weight: normal;font-size:.8em}
        sup{vertical-align:top}
    ]]></style></head>
    <body><section><h2>Heading</h2><p class="screen">A<sup>2</sup></p></section></body>""",
    ).chapter(0);
    final blocks = chapter.blocks.cast<TextBlock>();
    expect(blocks.first.text, 'Heading');
    expect(blocks.first.runs.single.style.bold, isTrue);
    expect(blocks.first.runs.single.style.scale, greaterThan(1));
    expect(blocks.last.text, 'A2');
    expect(blocks.last.runs.first.style.italic, isTrue);
    expect(blocks.last.runs.last.style.shift, TextShift.superscript);
  });
}
