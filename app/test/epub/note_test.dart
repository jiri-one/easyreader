import 'package:easyreader/epub/epub.dart';
import 'package:easyreader/epub/model.dart';
import 'package:easyreader/epub/note.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture.dart';

EpubBook open(String body, [String notes = '']) => openBook(
  '<body>$body</body>',
  manifest:
      '<item href="text/n.xhtml" id="n" media-type="application/xhtml+xml"/>',
  spine: '<itemref idref="n"/>',
  resources: {
    'OPS/Text/n.xhtml': '<body>$notes</body>',
    'OPS/Text/pic.gif': [1],
  },
);

Note? tap(EpubBook book, {String? mark, int chapter = 0}) {
  final content = book.chapter(chapter);
  for (final block in content.blocks.whereType<TextBlock>()) {
    var from = 0;
    for (final run in block.runs) {
      if (run.style.link != null &&
          (mark == null ||
              block.text.substring(from, run.end).trim() == mark)) {
        return findNote(content, chapter, block.start + from, book.chapter);
      }
      from = run.end;
    }
  }
  fail('There is no such link');
}

String? read(Note? note) => note?.text.map((part) => part.$1).join();

void main() {
  for (final (tool, mark, body, notes) in [
    (
      'Word',
      '[2]',
      '<p>in the kampong<a href="n.xhtml#_ftn2" id="_ftnref2">'
          '<span style="vertical-align:super">[2]</span></a></p>',
      '<div id="ftn1"><p><a href="chapter 1.xhtml#_ftnref1" id="_ftn1">[1]</a>'
          ' Other.</p></div><div id="ftn2"><p>'
          '<a href="chapter 1.xhtml#_ftnref2" id="_ftn2">[2]</a> A village'
          ' with a market.</p><p><i>Ed.</i></p></div><p>The end.</p>',
    ),
    (
      'InDesign',
      '2',
      '<p>in the kampong<span id="b2"><a href="#f2">2</a></span></p>'
          '<div><div id="f1"><p><a href="#b1">1</a> Other.</p></div>'
          '<div id="f2"><p><a href="#b2">2</a>\tA village with a market.</p>'
          '<p>Ed.</p><p><a href="#b2"><img src="pic.gif"/></a></p></div></div>'
          '<p>The end.</p>',
      '',
    ),
    (
      'Pandoc',
      '2',
      '<p>in the kampong<a href="#fn2" id="fnref2" epub:type="noteref">2</a>'
          '</p><section><hr/><ol><li id="fn1"><p>Other.</p></li>'
          '<li id="fn2"><p>A village with a market.</p>'
          '<p>Ed.<a href="#fnref2">↩︎</a></p></li></ol></section>',
      '',
    ),
    (
      'Calibre',
      '2',
      '<p>in the kampong<sup><a href="#n2" id="b2">2</a></sup></p><dl>'
          '<dt id="n1">[<a href="#b1">←1</a>]</dt><dd><p>Other.</p></dd>'
          '<dt id="n2">[<a href="#b2">←2</a>]</dt>'
          '<dd><p>A village with a market.</p><p>Ed.</p></dd></dl>',
      '',
    ),
    (
      'FB2',
      '[2]',
      '<p>in the kampong<a href="n.xhtml#n_2"><sup>[2]</sup></a></p>',
      '<h1>Notes</h1><h3 id="n_1">1.</h3><p>Other.</p><h3 id="n_2">2.</h3>'
          '<p>A village with a market.</p><p>Ed.</p>'
          '<h3 id="n_3">3.</h3><p>Other.</p>',
    ),
    (
      'MOBI',
      '2',
      '<p>in the kampong<a href="n.xhtml#filepos20"><sup>2</sup></a></p>',
      '<p id="filepos10">1. Other.</p><p id="filepos20">2. A village with'
          ' a market.</p><p id="page9">Ed.</p><p id="filepos30">3. Other.</p>'
          '<p id="filepos40">4. Other.</p>',
    ),
    (
      'Gutenberg',
      '2',
      '<p>in the kampong<a href="n.xhtml#link2" id="ref2"><sup>2</sup></a></p>',
      '<h3>FOOTNOTES:</h3><p><a id="link1"/>1 (<a href="chapter 1.xhtml#ref1">'
          'return</a>)<br/>Other.</p><p><a id="link2"/>2 '
          '(<a href="chapter 1.xhtml#ref2">return</a>)<br/>'
          'A village with a market.</p><p>Ed.</p>',
    ),
    (
      'an empty element before each note',
      '2',
      '<p>in the kampong<a href="n.xhtml#n2"><sup>2</sup></a></p>',
      '<div id="n1"></div><p>1 Other.</p><div id="n2"></div>'
          '<p>2 A village with a market.</p><p>Ed.</p>'
          '<div id="n3"></div><p>3 Other.</p>',
    ),
    (
      'line breaks',
      '2',
      '<p>in the kampong<a href="n.xhtml#n2"><sup>2</sup></a></p>',
      '<p>1 <a id="n1"/>Other.<br/>2 <a id="n2"/>A village with a market.<br/>'
          'Ed.<br/>3 <a id="n3"/>Other.</p>',
    ),
    (
      'a file for each note',
      ' 2',
      '<p>in the kampong<a href="n.xhtml"> <sup>2</sup></a></p>',
      '<p>2 A village with a market.</p><p>Ed.</p>',
    ),
  ]) {
    test('a note made by $tool is read from its first to its last word', () {
      final note = tap(open(body, notes))!;
      expect(read(note), 'A village with a market.\nEd.');
      expect(note.mark, '2');
      expect(note.start, 14);
      expect(note.end, 14 + mark.length);
    });
  }

  test('notes between the paragraphs of a book end where the book goes on', () {
    final book = open('''<p>One<a href="#n1" id="b1">[1]</a>.</p>
      <p id="n1"><a href="#b1">[1]</a> First.</p><p>The story goes on.</p>
      <p>Two<a href="#n2" id="b2">[*]</a>.</p>
      <p id="n2"><a href="#b2">[*]</a></p><p>Second.</p><p>And on.</p>
      <p>Three<a href="#n3" id="b3">[3]</a>.</p>
      <p id="n3"><a href="#b3">↩</a></p><p>Third.</p><p>And on.</p>''');
    expect(read(tap(book)), 'First.');
    expect(read(tap(book, mark: '[*]')), 'Second.');
    expect(read(tap(book, mark: '[3]')), 'Third.');
  });

  test('a note above its mark ends with the list', () {
    final book = open('''<div><p id="n1">1 One.</p><p>More.</p></div>
      <p>Word<sup><a href="#n1">1</a></sup></p>''');
    expect(read(tap(book)), 'One.\nMore.');
  });

  test('the last note of a list ends with the list, a heading or a break', () {
    String? last(String notes) => read(
      tap(open('<p>Word<sup><a href="n.xhtml#n2">2</a></sup></p>', notes)),
    );
    const list = '<p id="n1">1 One.</p><p id="n2">2 Two.</p><p>More.</p>';
    expect(last('<div>$list</div><p>About</p>'), 'Two.\nMore.');
    expect(last('$list<h2>About</h2><p>us</p>'), 'Two.\nMore.');
    expect(last('$list<hr/><p>About</p>'), 'Two.\nMore.');
    expect(
      last('$list<p style="page-break-before:always">About</p>'),
      'Two.\nMore.',
    );
    expect(last('<p id="n2">2 Two.</p><p id="n3">&#160;</p>'), 'Two.');
  });

  const raised = '<p>Word<a href="n.xhtml#n" id="b"><sup>1</sup></a></p>';
  const back = '<a href="chapter 1.xhtml#b">';
  for (final (place, body, notes) in [
    (
      'a line of contents',
      '<p><a href="n.xhtml#n" id="b">1</a></p>',
      '<p id="n">${back}1</a> Text</p>',
    ),
    (
      'a line of contents behind a line break',
      '<p>Contents<br/><a href="n.xhtml#n" id="b">1</a></p>',
      '<p id="n">${back}1</a> Text</p>',
    ),
    (
      'a page by its number',
      '<p>Words, <a href="n.xhtml#n" id="b">1</a></p>',
      '<p id="n">1 Text</p>',
    ),
    (
      'a page with a link to another line',
      '<p id="a">Line</p><p>Words, <a href="n.xhtml#n" id="b">1</a></p>',
      '<p id="n"><a href="chapter 1.xhtml#a">1</a> Text</p>',
    ),
    (
      'a page with a link to another chapter',
      '<p>Words, <a href="n.xhtml#n" id="b">1</a></p>',
      '<p id="n"><a href="#b">1</a> Text</p>',
    ),
    (
      'a word',
      '<p>The <a href="n.xhtml#n" id="b">text</a></p>',
      '<p id="n">${back}1</a> Text</p>',
    ),
    (
      'a word with a raised end',
      '<p>The <a href="n.xhtml#n">1<sup>st</sup></a></p>',
      '<p id="n">1 Text</p>',
    ),
    (
      'the text from its note',
      '<p>Text<sup><a href="n.xhtml#n">↩</a></sup></p>',
      '<p id="n">Text</p>',
    ),
    ('the middle of a line', raised, '<p>Some <a id="n"/>text</p>'),
    ('a chapter', raised, '<h2 id="n">Chapter</h2><p>Text</p>'),
    ('a lost place', raised, '<p>Text</p>'),
    ('a hidden note', raised, '<div id="n" hidden>1 Text</div><p>Other</p>'),
    (
      'a picture',
      raised,
      '<div id="n">1 Map:<p><img src="pic.gif"/></p></div>',
    ),
    ('a small picture', raised, '<p id="n">1 Map: <img src="pic.gif"/></p>'),
    ('a long text', raised, '<p id="n">${'word ' * 2500}</p>'),
    ('nothing but a number', raised, '<p id="n">1</p>'),
    ('its own line', '<p id="n">Text<sup><a href="#n">1</a></sup></p>', ''),
  ]) {
    test('a link to $place is not a note', () {
      expect(tap(open(body, notes)), isNull);
    });
  }

  test('the order tells a mark at the start of a line from the link back', () {
    final book = open(
      '<p><a href="n.xhtml#n1" id="b1"><sup>1</sup></a> A poem</p>',
      '<p id="n1"><a href="chapter 1.xhtml#b1"><sup>1</sup></a> By Homer.</p>',
    );
    expect(read(tap(book)), 'By Homer.');
    expect(tap(book, chapter: 1), isNull);
    final page = open('''<p id="b1">A poem<a href="#n1"><sup>1</sup></a></p>
      <p id="n1"><a href="#b1"><sup>[1]</sup></a> By Homer.</p>''');
    expect(read(tap(page)), 'By Homer.');
    expect(tap(page, mark: '[1]'), isNull);
  });

  test('a number behind a year is a mark', () {
    final book = open(
      '<p>1984<a href="n.xhtml#n" id="b">[1]</a></p>',
      '<p id="n">$back[1]</a> A novel.</p>',
    );
    expect(read(tap(book)), 'A novel.');
  });

  test('a number without a place for a way back opens no other chapter', () {
    final content = open('<p>Page <a href="n.xhtml">1</a></p>').chapter(0);
    expect(
      findNote(content, 0, 5, (_) => fail('The chapter was read')),
      isNull,
    );
  });

  test('only the number before the text is dropped', () {
    String? note(String mark, String text) => read(
      tap(
        open(
          '<p>Word<a href="n.xhtml#n" id="b"><sup>$mark</sup></a></p>',
          '<p id="n">$text</p>',
        ),
      ),
    );
    expect(note('2', '[2] Text'), 'Text');
    expect(note('2', '(2) Text'), 'Text');
    expect(note('2', '\u2060 2\u200b Text'), 'Text');
    expect(note('2', '$back 2</a>. 2 apples'), '2 apples');
    expect(note('2', '20 apples'), '20 apples');
    expect(note('a', 'a) Text'), 'Text');
    expect(note('a', 'a horse'), 'a horse');
    expect(note('*', '[* Text ($back↩</a>)]'), '[* Text ]');
  });

  test('only a link marked as a note may lead to a heading', () {
    final book = open(
      '<p>Word<a href="n.xhtml#n" epub:type="noteref">1</a>,'
          '<sup><a href="n.xhtml#n">2</a></sup></p>',
      '<div id="n"><h4>Note one</h4><p>Text</p></div>',
    );
    expect(read(tap(book)), 'Note one\nText');
    expect(tap(book, mark: '2'), isNull);
  });

  test('a note keeps its styles and a title without brackets', () {
    final book = open('''<p>A<a href="#n"><sup>[454a]</sup></a>
      B<a href="#n" epub:type="noteref"><img src="pic.gif"/></a>
      C<a href="#n" epub:type="noteref">see the note</a></p>
      <aside id="n"><p>By <i>Sir <b>W. Scott</b></i>.</p></aside>''');
    final note = tap(book)!;
    expect(note.mark, '454a');
    expect(note.text.map((part) => part.$1), ['By ', 'Sir ', 'W. Scott', '.']);
    expect(note.text.map((part) => (part.$2.italic, part.$2.bold)), [
      (false, false),
      (true, false),
      (true, true),
      (false, false),
    ]);
    for (final mark in ['\ufffc', 'see the note']) {
      expect(tap(book, mark: mark)!.mark, isEmpty);
      expect(read(tap(book, mark: mark)), 'By Sir W. Scott.');
    }
  });
}
