import 'package:easyreader/epub/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture.dart';

List<TextBlock> texts(String body) =>
    openBook(body).chapter(0).blocks.whereType<TextBlock>().toList();

InlineStyle styleAt(TextBlock block, String text) {
  final index = block.text.indexOf(text);
  expect(index, isNonNegative);
  return block.runs.firstWhere((run) => run.end > index).style;
}

void main() {
  test(
    'UTF-8 spans keep interior BOMs and UTF-16 offsets after collapsing',
    () {
      final chapter = openBook(
        '<p id="č">  \ufeffA  \t\n Ž\u00ad  B<b>\ufeff🐞</b><a id="k"/>X</p>',
      ).chapter(0);
      final block = chapter.blocks.single as TextBlock;
      expect(block.text, '\ufeffA Ž B\ufeff🐞X');
      expect(chapter.anchors, {'č': 0, 'k': 9});
      expect(block.runs.map((r) => r.end), [6, 9, 10]);
    },
  );

  test('an incomplete UTF-8 character ends at the next tag', () {
    final chapter = openBook([
      ...'<p>Hi  '.codeUnits,
      0xe2,
      0x82,
      ...'<b>!</b></p>'.codeUnits,
    ]).chapter(0);
    expect((chapter.blocks.single as TextBlock).text, 'Hi \ufffd!');
  });

  test('HTML whitespace, runs, pre, forced breaks and language', () {
    final chapter = openBook('''<body lang="cs-CZ">
      <p>   Good&#32; <em> day  </em><b> to</b>   you&shy;!&nbsp;1 <br>  line  </p>
      <pre xml:lang="FR">  a\r\n b\tc  </pre><p>A\u00ad<b>\u00ad</b>B</p>
    </body>''').chapter(0);
    final b = chapter.blocks.cast<TextBlock>();
    expect(b.map((v) => v.text), [
      'Good day to you!\u00a01\nline',
      '  a\n b\tc',
      'AB',
    ]);
    expect(b.first.language, isNull);
    expect(b[1].language, 'fr');
    expect(b[1].style.preformatted, isTrue);
    expect(b[1].runs.single.style.monospace, isTrue);
    expect(styleAt(b.first, 'day').italic, isTrue);
    expect(styleAt(b.first, 'to').bold, isTrue);
    expect(b.last.runs.single.end, 2);
    expect(b.map((v) => v.start), [0, 24, 35]);
    expect(chapter.length, 38);
    for (final block in b) {
      var prev = 0;
      for (final run in block.runs) {
        expect(run.end, greaterThan(prev));
        prev = run.end;
      }
      expect(prev, block.text.length);
    }
  });

  test('a row of blanks becomes one space of the same length', () {
    final b = texts('''<p>a&nbsp; b&nbsp;c &emsp; d<b>&nbsp;</b> e&ensp;f</p>
      <p>&nbsp; a &nbsp;&nbsp;b c<br/>&nbsp; d</p>
      <p>a&nbsp;b&nbsp;c d</p><pre>a&nbsp; b</pre>''');
    expect(b.map((v) => v.text), [
      'a\u200b b\u00a0c\u200b\u200b d\u200b e f',
      '\u00a0 a\u200b\u200b b c\n\u00a0 d',
      'a b c d',
      'a\u00a0 b',
    ]);
  });

  test('links and anchors use UTF-16 offsets after collapsing', () {
    final chapter = openBook('''<body id="a">
      <p id="start">📚  A <a name="short"/>word<a href="#pozn%C3%A1mka"><sup>1</sup></a>.</p>
      <aside epub:type="footnote" id="poznámka"><p>Text <a href="#short">↩</a></p></aside>
      <p><a href="https://example.org">External</a></p>
    </body>''').chapter(0);
    final blocks = chapter.blocks.cast<TextBlock>();
    expect(chapter.anchors['a'], 0);
    expect(chapter.anchors['start'], 0);
    expect(chapter.anchors['short'], blocks.first.text.indexOf('word'));
    expect(chapter.anchors['poznámka'], blocks[1].start);
    final ref = styleAt(blocks.first, '1');
    expect(ref.link, const LinkTarget(0, 'poznámka'));
    expect(ref.shift, TextShift.superscript);
    expect(ref.scale, 1);
    expect(styleAt(blocks[1], '↩').link, const LinkTarget(0, 'short'));
    expect(blocks.last.runs.single.style.link, isNull);
  });

  test('recover missing tags, skip hidden content and keep ruby base and annotation', () {
    final result = texts('''<html><head><title>Invisible</title><body>
      <script>if (a < b) bad()</script><p>A <i>broken <b>sentence</i>.</b>
      <p>B <ruby>東<rp>(</rp><rt>higashi</rt><rp>)</rp></ruby>
      <span hidden>hidden</span><form><p>form</p></form>
      <video>video</video><audio>audio</audio><span style="visibility:hidden">hidden</span>
      <div style="display:none"><p>secret</p></div><p>end''');
    expect(result.map((v) => v.text), [
      'A broken sentence.',
      'B 東 [higashi]',
      'end',
    ]);
    expect(styleAt(result.first, 'sentence').bold, isTrue);
    expect(styleAt(result.first, '.').bold, isFalse);
  });

  test('aria-hidden initials and linked note markers stay visible', () {
    final block = texts(
      '<p><span aria-hidden="true">O</span>nce'
      '<a href="#fn"><sup aria-hidden="true">1</sup></a>.</p>',
    ).single;
    expect(block.text, 'Once1.');
    expect(styleAt(block, '1').link, const LinkTarget(0, 'fn'));
  });

  test('empty lines become a gap but keep their place in the offsets', () {
    final chapter = openBook('''<body>
      <p>End</p><p><a id="mark"/> </p>
      <div><br/><br/><a id="late"/><br/></div><h2>Title</h2>
      <p>&nbsp;</p><p>Text<br/><br/></p><p>&nbsp;<br/>&nbsp;</p><hr/>
      <p><a id="end"/><br/></p>
    </body>''').chapter(0);
    final blocks = chapter.blocks;
    expect(blocks.map((b) => b is TextBlock ? b.text : null), [
      'End',
      'Title',
      'Text',
      null,
    ]);
    expect(blocks.map((b) => b.style.blank), [0, 3, 1, 3]);
    expect(blocks.map((b) => b.start), [0, 8, 16, 27]);
    expect(chapter.anchors, {'mark': 4, 'late': 6, 'end': chapter.length});
  });

  test('an anchor knows the block around it', () {
    final chapter = openBook('''<body><p id="a">One</p>
      <div id="b"><p class="x">Two <a id="c"/></p><p class="x">Three</p></div>
      <div class="y"><p><a name="d" id="e">Four</a></p></div>
      <div class="y"><p id="f">Five</p></div><div id="g"/>
      <table><tr id="h"><td><div id="i">Six</div></td><td>Seven</td></tr></table>
      <div id="j" hidden>Hidden</div><div id="b">Eight</div>
      <p id="k" epub:type="footnote">Nine</p></body>''').chapter(0);
    Part part(int start, int end, {bool own = false}) =>
        (start: start, end: end, own: own, marker: null);
    expect(chapter.length, 47);
    expect(chapter.parts, {
      'a': part(0, 47),
      'b': part(4, 14, own: true),
      'c': part(4, 14),
      'd': part(14, 19),
      'e': part(14, 19),
      'f': part(19, 24),
      'g': part(24, 24, own: true),
      'h': part(24, 36, own: true),
      'i': part(24, 36),
      'k': part(42, 47, own: true),
    });
  });

  test('an anchor knows the marker before its text', () {
    final chapter = openBook('''<body><div id="a"><ol><li id="b"><div id="c">
      <p id="d">One</p><div id="e">Two</div></div></li><li id="f"><ol start="7">
      <li id="g">Three</li></ol></li></ol></div></body>''').chapter(0);
    expect(chapter.parts.map((id, part) => MapEntry(id, part.marker)), {
      'a': null,
      'b': '1.',
      'c': '1.',
      'd': '1.',
      'e': null,
      'f': '2.',
      'g': '7.',
    });
  });

  test('hidden note anchors lead to the note body', () {
    final chapter = openBook('''<p>Text<a href="#fn">1</a></p>
      <aside hidden epub:type="sidebar" role="note">Hidden</aside>
      <aside hidden epub:type="other footnote" id="fn"><p>Body</p></aside>
      <aside hidden role="doc-footnote" id="role"><p>Role</p></aside>
      <p>Next</p>''').chapter(0);
    final blocks = chapter.blocks.cast<TextBlock>();
    expect(blocks.map((b) => b.text), ['Text1', 'Body', 'Role', 'Next']);
    expect(chapter.anchors['fn'], blocks[1].start);
    expect(chapter.anchors['role'], blocks[2].start);
  });

  test('links marked as references to notes are told apart', () {
    final block = texts(
      '<p>a<a href="#n" epub:type="x noteref"><b>i</b></a> '
      'b<a href="#n" role="doc-noteref">j</a> c<a href="#n">k</a></p>',
    ).single;
    expect(['i', 'j', 'k', 'a'].map((s) => styleAt(block, s).note), [
      true,
      true,
      false,
      false,
    ]);
  });

  test(
    'lists handle nested blocks, numbering overrides and implicit closing',
    () {
      final result = texts('''<ol type="I" start="4">
      <li><p>first</p><p>continued</p><ul><li>inner</li></ul></li>
      <li value="26" type="a">letter<li type="A">next<li>last</ol>
      <ol start="-2"><li>negative</li><li value="1">reset</li></ol>''');
      expect(result.map((b) => b.text), [
        'first',
        'continued',
        'inner',
        'letter',
        'next',
        'last',
        'negative',
        'reset',
      ]);
      expect(result.map((b) => b.style.marker), [
        'IV.',
        null,
        '•',
        'z.',
        'AA.',
        'XXVIII.',
        '-2.',
        '1.',
      ]);
    },
  );

  test('one readable block per table row, including nested paragraphs', () {
    final result = texts(
      '''<table><thead><tr><th>One</th><th>Two</th></tr></thead>
      <tbody><tr><th>Label </th> <td> <p>A</p><p><i>B</i></p></td></tr>
      <tr><td> C <td>D</table>''',
    );
    expect(result.map((b) => b.text), ['One | Two', 'Label | A B', 'C | D']);
    expect(styleAt(result[1], 'Label').bold, isTrue);
    expect(styleAt(result[1], 'A').bold, isFalse);
    expect(styleAt(result[1], 'B').italic, isTrue);
  });

  test('nested rows keep the outer cell separator', () {
    final blocks = texts('''<table><tr><td>one<table>
      <tr><td>two</td><td>three</td></tr></table>four</td><td>five</td></tr>
      <tr><td>six</td><td>seven</td></tr></table>''');
    expect(blocks.map((b) => b.text), [
      'one two | three four | five',
      'six | seven',
    ]);
  });

  test('SVG definitions and metadata do not count as visible artwork', () {
    final chapter = openBook(
      '''<svg><defs><path/><image href="unused.gif"/></defs>
      <metadata><info/></metadata><title>Cover</title><desc>Book</desc>
      <style>g { fill: black }</style><g><image href="cover.gif"/></g></svg>''',
      resources: {
        'OPS/Text/cover.gif': [1],
        'OPS/Text/unused.gif': [2],
      },
    ).chapter(0);
    expect(
      (chapter.blocks.single as ImageBlock).image.path,
      'OPS/Text/cover.gif',
    );
  });

  test('a standalone image keeps the surrounding link', () {
    final chapter = openBook(
      '<p><a href="#end"><img src="pic.gif"/></a></p><p id="end">End</p>',
      resources: {
        'OPS/Text/pic.gif': [1],
      },
    ).chapter(0);
    expect(
      (chapter.blocks.first as ImageBlock).link,
      const LinkTarget(0, 'end'),
    );
  });

  test(
    'standalone, inline and wrapped SVG pictures share canonical resources',
    () {
      final b = openBook(
        '''<p id="pic"> <img width="80" height="40px" src="../images/caf%C3%A9%20x.gif"/> </p>
      <p> A <img src="../images/café%20x.gif" style="width: 20px; height:auto"> B </p>
      <hr/><svg><title>Cover</title><g><image xlink:href="../images/café x.gif"/></g></svg>
      <svg><image href="../images/café x.gif"/><path d=""/></svg><svg><text>skip</text></svg>
      <p id="end">done</p>''',
        resources: {
          'OPS/Images/café x.gif': [...'GIF89a'.codeUnits, 80, 0, 40, 0],
        },
      );
      final chapter = b.chapter(0);
      final blocks = chapter.blocks;
      expect(blocks.length, 5);
      final picture = (blocks.first as ImageBlock).image;
      expect(picture.path, 'OPS/Images/café x.gif');
      expect((picture.width, picture.height), (80.0, 40.0));
      expect(b.imageSize(picture.path), (80, 40));
      final paragraph = blocks[1] as TextBlock;
      expect(paragraph.text, 'A \ufffc B');
      expect(paragraph.images[2]!.path, picture.path);
      expect(paragraph.images[2]!.width, 20);
      expect(blocks[2], isA<RuleBlock>());
      expect((blocks[3] as ImageBlock).image.path, picture.path);
      expect(blocks.last.start, 9);
      expect(chapter.anchors['end'], 9);
    },
  );

  test('anchors after pending spaces follow only spaces that are kept', () {
    final ch = openBook(
      """<p>one <i name="two" id="same">two</i> <a id="end"/></p>
        <p><img src="pic.gif"/> <a id="after"/></p>""",
      resources: {
        'OPS/Text/pic.gif': [1],
      },
    ).chapter(0);
    expect(ch.anchors, {'two': 4, 'same': 4, 'end': 7, 'after': 9});
    expect(ch.length, 9);
  });
}
