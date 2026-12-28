import 'dart:convert';
import 'dart:typed_data';

import 'package:easyreader/epub/encoding.dart';
import 'package:easyreader/epub/markup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('UTF-8 BOM, UTF-16 endian marks and byte order by declaration', () {
    const sample = '<?xml version="1.0"?><p>Čím dál 🐞</p>';
    expect(decodeDocument(utf8.encode('\ufeff$sample')), sample);
    for (final endian in [Endian.big, Endian.little]) {
      for (final bom in [true, false]) {
        final text = bom ? '\ufeff$sample' : sample;
        final data = ByteData(text.length * 2);
        for (var i = 0; i < text.length; i++) {
          data.setUint16(i * 2, text.codeUnitAt(i), endian);
        }
        expect(decodeDocument(data.buffer.asUint8List()), sample);
      }
    }
  });

  test('legacy XML and HTML encodings', () {
    for (final (decl, bytes, decoded) in [
      ('<?xml encoding="windows-1250"?>', [0x8a, 0x9d, 0xe1, 0x9e], 'Šťáž'),
      ("<meta charset='Windows-1252'>", [0x80, 0x93, 0xe9, 0x94], '€“é”'),
      (
        '<meta content="text/html; charset=ISO-8859-2">',
        [0xa9, 0xbb, 0xe1, 0xbe],
        'Šťáž',
      ),
    ]) {
      expect(
        decodeDocument(Uint8List.fromList([...decl.codeUnits, ...bytes])),
        decl + decoded,
      );
    }
  });

  test('entities, CDATA, bare angle brackets and ampersands', () {
    const xml = '''<?xml version="1.0"?>
<!DOCTYPE test [<!ENTITY x "x">]>
<Part:A id="t &amp; a" xml:lang='cz' property=one>Č & 2 < 3 <!-- quiet --> &nbsp;&hellip;&ccaron;&#x1f41e;&#33;&foo;&#x110000;<![CDATA[<a>&amp;]]></Part:A>''';
    final output = StringBuffer();
    scanMarkup(
      xml,
      open: (tag, attrs) {
        expect(tag, 'a');
        expect(attrs, {'id': 't & a', 'xml:lang': 'cz', 'property': 'one'});
      },
      text: output.write,
    );
    expect(output.toString().trim(), 'Č & 2 < 3  \u00a0…č🐞!&foo;�<a>&amp;');
  });

  test('crossed, unclosed, malformed and raw tags stay balanced', () {
    final output = StringBuffer();
    scanMarkup(
      '<p class="bad>first<b>bold<i>x</b>y</i><p>second<br>line<script>if(a<b)</script>ok<',
      html: true,
      open: (tag, attrs) => output.write('<$tag>'),
      close: (tag) => output.write('</$tag>'),
      text: output.write,
    );
    expect(
      output.toString(),
      '<p>first<b>bold<i>x</i></b>y</p><p>second<br></br>line<script></script>ok<</p>',
    );
  });

  test('multi-code-point and supplementary HTML names decode intact', () {
    final output = StringBuffer();
    scanMarkup(
      '<p>&NotEqualTilde; &Afr; &fjlig; &unknown;</p>',
      open: (_, _) {},
      text: output.write,
    );
    expect(output.toString(), '≂\u0338 𝔄 fj &unknown;');
  });
}
