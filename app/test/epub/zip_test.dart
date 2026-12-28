import 'dart:math';
import 'dart:typed_data';

import 'package:easyreader/epub/image_size.dart';
import 'package:easyreader/epub/zip.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture.dart';

void main() {
  EpubArchive open(String path) {
    final zip = EpubArchive(path);
    addTearDown(zip.close);
    return zip;
  }

  test(
    'prefix, descriptor, comment, escaped names and central fingerprint',
    () {
      final random = Random(42);
      final bytes = Uint8List.fromList(
        List.generate(150000, (_) => random.nextInt(256)),
      );
      final files = {'Text/čáp%20a.xml': bytes};
      final zipped = archive(
        files,
        descriptor: true,
        prefix: 'junk',
        comment: 'abcPK\x05\x06def',
      );
      final zip = open(zipped.path);
      final name = zip.find(
        resolvePath('dir/x.opf', '../text/%C4%8D%C3%A1p a.xml'),
      )!;
      expect(zip.read(name), bytes);
      expect(zip.read(name, limit: 100), bytes.take(100));
      expect(zip.id, open(archive(files, descriptor: true).path).id);
      bytes[100]++;
      expect(zip.id, isNot(open(archive(files, descriptor: true).path).id));
    },
  );

  test('uncompressed entry with a CP437 filename', () {
    final zip = open(
      archive({'caf\x82.jpg': 'x'}, deflate: false, cp437: true).path,
    );
    expect(zip.read(zip.find('CAF%C3%A9.jpg')!), [120]);
  });

  test('bad data, encrypted entries and truncated files', () {
    for (final n in [0, 5, 50]) {
      final file = archive({'x': 'data'});
      file.writeAsBytesSync(List.filled(n, 12));
      expect(
        () => open(file.path),
        throwsA(isA<EpubException>().having((e) => e.drm, 'drm', false)),
      );
    }
    final file = archive({'x': 'data'}, encrypted: true);
    expect(
      () => open(file.path),
      throwsA(isA<EpubException>().having((e) => e.drm, 'drm', true)),
    );
  });

  test('raster sizes include all WebP encodings and JPEG metadata', () {
    final bytes = <String, List<int>>{
      'png': [
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
        0,
        0,
        0,
        13,
        73,
        72,
        68,
        82,
        0,
        0,
        2,
        0,
        0,
        0,
        1,
        0,
      ],
      'jpeg': [
        255,
        216,
        255,
        225,
        12,
        2,
        ...List.filled(3072, 0),
        255,
        255,
        194,
        0,
        17,
        8,
        1,
        0,
        2,
        0,
      ],
      'gif': [...'GIF89a'.codeUnits, 0, 2, 0, 1],
      'bmp': [
        66,
        77,
        ...List.filled(12, 0),
        40,
        0,
        0,
        0,
        0,
        2,
        0,
        0,
        0,
        255,
        255,
        255,
      ],
      'vp8': [
        ...'RIFF    WEBPVP8 '.codeUnits,
        ...List.filled(10, 0),
        0,
        2,
        0,
        1,
      ],
      'vp8x': [
        ...'RIFF    WEBPVP8X'.codeUnits,
        ...List.filled(8, 0),
        255,
        1,
        0,
        255,
        0,
        0,
      ],
      'vp8l': [
        ...'RIFF    WEBPVP8L'.codeUnits,
        0,
        0,
        0,
        0,
        47,
        255,
        193,
        63,
        0,
      ],
    };
    for (final deflate in [true, false]) {
      final zip = open(
        archive({
          ...bytes,
          'bad': [255, 216, 255, 219, 0, 0, 0, 0, 0, 0, 0],
        }, deflate: deflate).path,
      );
      for (final name in bytes.keys) {
        expect(imageSizeOf(zip, name), (512, 256), reason: name);
      }
      expect(imageSizeOf(zip, 'bad'), isNull);
    }
  });
}
