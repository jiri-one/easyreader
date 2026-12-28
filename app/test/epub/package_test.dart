import 'dart:convert';
import 'dart:io';

import 'package:easyreader/epub/epub.dart';
import 'package:easyreader/epub/model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture.dart';

const _manifest = '''
<item id="nav" properties="nav scripted" href="toc.xhtml" media-type="application/xhtml+xml"/>
<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
<item id="two" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
<item id="three" href="text/ch3.xhtml" media-type="application/xhtml+xml"/>''';
const _spine =
    '<itemref idref="two" linear="no"/><itemref idref="three" linear="no"/>';
const _ncx = '''<ncx><navMap>
<navPoint><navLabel><text> Část I </text></navLabel><content src="text/Chapter%201.xhtml"/>
<navPoint><navLabel><text>A &amp; B</text></navLabel><content src="text/Chapter%201.xhtml#two"/></navPoint>
</navPoint></navMap></ncx>''';

void main() {
  test(
    'OPF 3 metadata, nav precedence, percent paths and nonlinear entries',
    () {
      const source = '<h1>Věc</h1>';
      final b = openBook(
        source,
        manifest: _manifest,
        spine: _spine,
        metadata:
            '''<dc:title> Dílo &amp; život </dc:title><dc:title>Short</dc:title>
        <dc:creator>Jan</dc:creator><dc:creator>Věra</dc:creator><dc:language>CS-cz</dc:language>''',
        resources: {
          'OPS/toc.ncx': _ncx,
          'OPS/toc.xhtml': '''<nav epub:type=" landmarks"><a href="text/Chapter%201.xhtml">Start</a></nav>
          <nav epub:type="frontmatter\ttoc"><ol><li><a href="Text/Chapter%201.xhtml">A <span>book</span></a>
            <ol><li><a href="text/ch3.xhtml#t%C5%99i">III</a></li></ol></li></ol></nav>
          <nav epub:type="page-list"><a href="text/ch3.xhtml">3</a></nav>''',
          'OPS/Text/ch2.xhtml': 'Unused',
          'OPS/Text/ch3.xhtml': '<p id="tři">Tři</p>',
        },
      );
      expect(b.title, 'Dílo & život');
      expect(b.author, 'Jan, Věra');
      expect(b.language, 'cs-cz');
      expect(b.chapterCount, 2);
      expect(b.chapterWeight(0), utf8.encode(source).length);
      expect(b.toc.map((e) => e.title), ['A book', 'III']);
      expect(b.toc.map((e) => e.depth), [0, 1]);
      expect(b.toc.last.target, const LinkTarget(1, 'tři'));
      expect(b.chapter(1).anchors['tři'], 0);
      expect(b.resource('OPS/text/CHAPTER%201.xhtml'), utf8.encode(source));
      expect(b.resource('missing'), isNull);
      expect(b.imageSize('missing'), isNull);
      expect(b.imageSize('OPS/text/ch2.xhtml'), isNull);
    },
  );

  test('OPF 2 and nested NCX labels remain in reading order', () {
    final b = openBook(
      'hello',
      version: '2.0',
      manifest: _manifest,
      resources: {'OPS/toc.ncx': _ncx},
    );
    expect(b.toc.map((e) => e.title), ['Část I', 'A & B']);
    expect(b.toc.last.depth, 1);
    expect(b.toc.last.target, const LinkTarget(0, 'two'));
  });

  test(
    'fallback to NCX, then the spine only for missing or unusable contents',
    () {
      final b = openBook(
        'X',
        manifest: _manifest,
        resources: {
          'OPS/toc.xhtml':
              '<nav epub:type="toc"><a href="absent">Lost</a></nav>',
          'OPS/toc.ncx': _ncx,
          'OPS/Text/ch2.xhtml': 'Two',
        },
        spine: '<itemref idref="two"/>',
      );
      expect(b.toc.map((e) => e.target.chapter), [0, 0]);
      final fallback = openBook(
        'Y',
        manifest: _manifest,
        metadata: '',
        resources: {
          'OPS/toc.xhtml': '<nav epub:type="landmarks"><a href="text/ch2.xhtml">Lost</a></nav>',
          'OPS/Text/ch2.xhtml': 'Two',
        },
        spine: '<itemref idref="two"/>',
      );
      expect(fallback.title, 'book');
      expect(fallback.toc.map((e) => e.title), ['Chapter 1', 'ch2']);
      expect(fallback.toc.map((e) => e.target.chapter), [0, 1]);
    },
  );

  test('a body link includes a nonlinear chapter and its own links', () {
    final b = openBook(
      '<a href="./ch3.xhtml#note">1</a>',
      manifest: _manifest,
      spine: _spine,
      resources: {
        'OPS/Text/ch2.xhtml': 'two',
        'OPS/Text/ch3.xhtml': '<a id="note" href="ch2.xhtml">back</a>',
      },
    );
    expect(b.chapterCount, 3);
    final text = b.chapter(0).blocks.single as TextBlock;
    expect(text.runs.single.style.link, const LinkTarget(2, 'note'));
    expect(b.chapter(2).anchors['note'], 0);
  });

  test('font obfuscation is readable and other encryption is flagged', () {
    String method(String uri) =>
        '<e:EncryptedData><e:EncryptionMethod Algorithm="$uri"/></e:EncryptedData>';
    EpubBook encrypted(String methods) => openBook(
      'ok',
      resources: {
        'META-INF/encryption.xml': '<encryption>$methods</encryption>',
      },
    );
    final fonts =
        method('http://www.idpf.org/2008/embedding') +
        method('http://ns.adobe.com/pdf/enc#RC');
    expect(encrypted(fonts).chapterCount, 1);
    for (final extra in ['<EncryptedData/>', method('unknown')]) {
      expect(
        () => encrypted(fonts + extra),
        throwsA(isA<EpubException>().having((e) => e.drm, 'drm', true)),
      );
    }
  });

  test(
    'broken container, missing spine and missing file are distinguished',
    () {
      for (final files in [
        {'no-book': 'no'},
        {'META-INF/container.xml': '<rootfile full-path="no.opf"/>'},
        {
          'META-INF/container.xml': '<rootfile full-path="test.opf"/>',
          'test.opf': '<package><spine/></package>',
        },
      ]) {
        final file = archive(files);
        expect(
          () => EpubBook.open(file.path),
          throwsA(isA<EpubException>().having((e) => e.drm, 'drm', false)),
        );
        expect(
          () => EpubBook.open('${file.path}.missing'),
          throwsA(isA<PathNotFoundException>()),
        );
      }
    },
  );

  test('select an OPF among several rootfiles and recover an unmarked nav', () {
    final file = archive({
      'META-INF/container.xml': """<container><rootfile full-path="extra.pdf" media-type="application/pdf"/>
      <rootfile full-path="text/package.opf" media-type="application/oebps-package+xml"/></container>""",
      'extra.pdf': 'PDF',
      'text/package.opf':
          """<package><manifest><item id="a" href="a.xhtml"/></manifest>
        <spine><itemref idref="a"/></spine></package>""",
      'text/a.xhtml': 'one',
      'text/nav.xhtml':
          '<nav><ol><li><a href="a.xhtml">Con&shy;tents</a></li></ol></nav>',
    });
    final book = EpubBook.open(file.path);
    addTearDown(book.close);
    expect(book.toc.single.title, 'Contents');
  });

  test('a broken later entry does not prevent opening the first page', () {
    final file = archive({
      'b.xhtml': 'unreadable',
      'META-INF/container.xml': '<rootfile full-path="package.opf"/>',
      'package.opf': """<package><manifest><item id="a" href="a.xhtml"/><item id="b" href="b.xhtml"/></manifest>
        <spine><itemref idref="a"/><itemref idref="b"/></spine></package>""",
      'a.xhtml': 'one',
    });
    final bytes = file.readAsBytesSync()..[0] = 0;
    file.writeAsBytesSync(bytes);
    final book = EpubBook.open(file.path);
    addTearDown(book.close);
    expect(book.chapterCount, 2);
    expect((book.chapter(0).blocks.single as TextBlock).text, 'one');
    expect(() => book.chapter(1), throwsA(isA<EpubException>()));
  });
}
