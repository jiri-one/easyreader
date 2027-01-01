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

  test('the cover is a marked image or the picture that opens the book', () {
    const image = 'media-type="image/jpeg"';
    const named = '<item id="old" href="old.jpg" $image/>';
    const marked =
        '<item id="new" properties="cover-image" href="new.jpg" $image/>';
    const meta = '<meta name="cover" content="old"/>';
    String? cover(String text, {String manifest = '', String metadata = ''}) =>
        openBook(
          text,
          manifest: manifest,
          metadata: metadata,
          resources: {
            'OPS/old.jpg': 'old',
            'OPS/new.jpg': 'new',
            'OPS/text/first.jpg': 'first',
          },
        ).cover;

    const picture = '<img src="first.jpg"/><p>Text</p>';
    expect(
      cover(picture, manifest: named + marked, metadata: meta),
      'OPS/new.jpg',
    );
    expect(cover(picture, manifest: named, metadata: meta), 'OPS/old.jpg');
    expect(cover(picture, manifest: named), 'OPS/text/first.jpg');
    expect(
      cover(picture, metadata: '<meta name="cover" content="c0"/>'),
      'OPS/text/first.jpg',
    );
    expect(cover('<p>Text</p>$picture'), isNull);
  });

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

  test('a chapter asked for twice in a row is read once', () {
    final book = openBook('<p>Text</p>');
    expect(book.chapter(0), same(book.chapter(0)));
  });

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

  test('the first readable fallback keeps links to either document', () {
    final b = openBook(
      '<a href="../part.rtf#note">1</a>',
      manifest: '''<item id="part" href="part.rtf" media-type="application/rtf" fallback="missing"/>
        <item id="missing" href="gone.xhtml" fallback="text"/>
        <item id="text" href="story" media-type="application/xhtml+xml" fallback="ch1"/>''',
      spine: '<itemref idref="part" linear="no"/>',
      resources: {
        'OPS/part.rtf': '{rtf}',
        'OPS/story': '<p id="note">Readable</p>',
        'OPS/nav.xhtml': '<nav><a href="part.rtf">Original</a><a href="story">Story</a></nav>',
      },
    );
    expect(b.chapterCount, 2);
    expect((b.chapter(1).blocks.single as TextBlock).text, 'Readable');
    final link =
        (b.chapter(0).blocks.single as TextBlock).runs.single.style.link;
    expect(link, const LinkTarget(1, 'note'));
    expect(b.toc.map((e) => e.title), ['Original', 'Story']);
    expect(b.toc.map((e) => e.target.chapter), [1, 1]);
  });

  test('skip foreign and cyclic items but keep mislabeled HTML', () {
    final b = openBook(
      'First',
      manifest: '''<item id="bad" href="part.bin" fallback="bad"/>
        <item id="pic" href="pic.gif" media-type="image/gif"/>
        <item id="ok" href="ok.HTML" media-type="application/octet-stream"/>''',
      spine:
          '<itemref idref="bad"/><itemref idref="pic"/><itemref idref="ok"/>',
      resources: {
        'OPS/part.bin': [0, 1],
        'OPS/pic.gif': [2, 3],
        'OPS/ok.HTML': '<p>Last</p>',
      },
    );
    expect(b.chapterCount, 2);
    expect((b.chapter(1).blocks.single as TextBlock).text, 'Last');
  });

  test('a chapter is recognised by its cleaned type or by its content', () {
    final b = openBook(
      'First<a href="../notes.xml">n</a>',
      manifest: '''<item id="case" href="a" media-type=" Application/XHTML+XML; charset=utf-8"/>
        <item id="plain" href="b" media-type="text/plain"/>
        <item id="text" href="c" media-type="text/plain"/>
        <item id="tei" href="notes.xml" media-type="application/tei+xml" fallback="html"/>
        <item id="html" href="d" media-type="application/xhtml+xml"/>
        <item id="xml" href="e.xml" media-type="text/xml"/>
        <item id="smil" href="f.smil" media-type="application/smil+xml" fallback="last"/>
        <item id="last" href="g.xml" media-type="application/xml"/>''',
      spine: [
        'case',
        'plain',
        'text',
        'tei',
        'xml',
        'smil',
      ].map((id) => '<itemref idref="$id"/>').join(),
      resources: {
        'OPS/a': '<p>Case</p>',
        'OPS/b': '\ufeff\n<p>Mislabeled</p>',
        'OPS/c': 'Not a chapter',
        'OPS/notes.xml': '<TEI>Apparatus</TEI>',
        'OPS/d': '<p>Fallback</p>',
        'OPS/e.xml': '<html><p>XML</p></html>',
        'OPS/f.smil': '<smil><body><seq/></body></smil>',
        'OPS/g.xml': '<?xml version="1.0"?><html><p>Last</p></html>',
      },
    );
    String text(int i) => (b.chapter(i).blocks.first as TextBlock).text;
    expect(
      [for (var i = 1; i < b.chapterCount; i++) text(i)],
      ['Case', 'Mislabeled', 'Fallback', 'XML', 'Last'],
    );
    expect(
      (b.chapter(0).blocks.single as TextBlock).runs.last.style.link,
      const LinkTarget(3),
    );
  });

  test('commented links do not include nonlinear chapters', () {
    final b = openBook(
      '''<!-- <a href="ch2.xhtml">Draft</a>
        <a href="ch3.xhtml">Old</a> --><a href="ch3.xhtml">Read</a>''',
      manifest: _manifest,
      spine: _spine,
      resources: {'OPS/Text/ch2.xhtml': 'Draft', 'OPS/Text/ch3.xhtml': 'Read'},
    );
    expect(b.chapterCount, 2);
    expect((b.chapter(1).blocks.single as TextBlock).text, 'Read');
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
    expect(encrypted('').chapterCount, 1);
    expect(encrypted(fonts).chapterCount, 1);
    for (final extra in ['<EncryptedData/>', method('unknown')]) {
      expect(
        () => encrypted(fonts + extra),
        throwsA(isA<EpubException>().having((e) => e.drm, 'drm', true)),
      );
    }
  });

  test('malformed encryption metadata is a book error without DRM', () {
    expect(
      () => openBook('ok', resources: {'META-INF/encryption.xml': 'broken'}),
      throwsA(isA<EpubException>().having((e) => e.drm, 'drm', false)),
    );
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
