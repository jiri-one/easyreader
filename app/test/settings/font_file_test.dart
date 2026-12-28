import 'dart:io';
import 'dart:typed_data';

import 'package:easyreader/settings/font_file.dart';
import 'package:easyreader/settings/fonts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('both faces of every bundled family contain Czech letters and a variable weight axis', () {
    int total = 0;
    for (final family in bundledFonts) {
      for (final italic in [false, true]) {
        final file = File(
          "assets/fonts/${family.replaceAll(' ', '')}${italic ? '-Italic' : ''}.ttf",
        );
        final font = FontFile.read(file.path)!;
        expect(font.family, family);
        expect(font.weight, 400);
        expect(font.italic, italic);
        final data = ByteData.sublistView(file.readAsBytesSync());
        total += data.lengthInBytes;
        final fvar = _table(data, 'fvar');
        expect(data.getUint16(fvar + 8), 1);
        final axis = fvar + data.getUint16(fvar + 4);
        expect(data.getUint32(axis), 0x77676874);
        expect(data.getUint32(axis + 4), 400 << 16);
        expect(data.getUint32(axis + 12), 700 << 16);
      }
    }
    expect(total, lessThan(2500000));
  });

  test('reads OTF style and weight, rejects missing Czech glyphs and truncated records', () {
    final folder = Directory.systemTemp.createTempSync('font-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/face.otf');
    final bytes = File('assets/fonts/Literata.ttf').readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    data.setUint32(0, 0x4f54544f);
    final os = _table(data, 'OS/2');
    data.setUint16(os + 4, 600);
    data.setUint16(os + 62, 1);
    file.writeAsBytesSync(bytes);
    final font = FontFile.read(file.path)!;
    expect(font.weight, 600);
    expect(font.italic, isTrue);
    final cmap = _table(data, 'cmap');
    data.setUint16(cmap + 2, 1);
    data.setUint16(cmap + 4, 3);
    data.setUint16(cmap + 6, 10);
    data.setUint32(cmap + 8, 12);
    data.setUint16(cmap + 12, 12);
    data.setUint32(cmap + 24, 1);
    data.setUint32(cmap + 28, 32);
    data.setUint32(cmap + 32, 0xffff);
    data.setUint32(cmap + 36, 1);
    file.writeAsBytesSync(bytes);
    expect(FontFile.read(file.path)?.family, 'Literata');
    data.setUint32(cmap + 32, 127);
    file.writeAsBytesSync(bytes);
    expect(FontFile.read(file.path), isNull);
    file.writeAsBytesSync(bytes.sublist(0, 16));
    expect(FontFile.read(file.path), isNull);
    file.deleteSync();
    expect(FontFile.read(file.path), isNull);
  });
}

int _table(ByteData data, String name) {
  for (int i = 12; i < 12 + data.getUint16(4) * 16; i += 16) {
    if (String.fromCharCodes(data.buffer.asUint8List(i, 4)) == name) {
      return data.getUint32(i + 8);
    }
  }
  throw StateError(name);
}
