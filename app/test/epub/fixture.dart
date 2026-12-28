import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:easyreader/epub/epub.dart';
import 'package:flutter_test/flutter_test.dart';

extension on BytesBuilder {
  void word(int value) => add([value, value >> 8]);
  void long(int value) => add([value, value >> 8, value >> 16, value >> 24]);

  void wide(int value) {
    long(value);
    long(value >> 32);
  }

  void sizes(int size, int compressed, [int? offset]) {
    word(1);
    word(offset == null ? 16 : 24);
    wide(size);
    wide(compressed);
    if (offset != null) wide(offset);
  }
}

File archive(
  Map<String, Object> files, {
  bool deflate = true,
  bool descriptor = false,
  bool cp437 = false,
  bool encrypted = false,
  bool zip64 = false,
  bool zip64Entries = false,
  String prefix = '',
  String comment = '',
}) {
  final temp = Directory.systemTemp.createTempSync('easyreader');
  addTearDown(() => temp.deleteSync(recursive: true));
  final local = BytesBuilder();
  final directory = BytesBuilder();
  final version = zip64Entries ? 45 : 20;
  final flags =
      (cp437 ? 0 : 0x800) | (descriptor ? 8 : 0) | (encrypted ? 1 : 0);
  for (final entry in files.entries) {
    final name = cp437 ? entry.key.codeUnits : utf8.encode(entry.key);
    final raw = entry.value is String
        ? utf8.encode(entry.value as String)
        : entry.value as List<int>;
    final data = deflate ? ZLibEncoder(raw: true).convert(raw) : raw;
    var crc = 0xffffffff;
    for (final byte in raw) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc >> 1) ^ (crc.isOdd ? 0xedb88320 : 0);
      }
    }
    crc ^= 0xffffffff;
    final start = local.length;
    local.long(0x04034b50);
    directory
      ..long(0x02014b50)
      ..word(version);
    for (final buffer in [local, directory]) {
      final omitted = descriptor && buffer == local;
      final placeholder = zip64Entries ? 0xffffffff : (omitted ? 0 : null);
      buffer
        ..word(version)
        ..word(flags)
        ..word(deflate ? 8 : 0)
        ..long(0)
        ..long(omitted ? 0 : crc)
        ..long(placeholder ?? data.length)
        ..long(placeholder ?? raw.length)
        ..word(name.length)
        ..word(zip64Entries ? (buffer == local ? 20 : 28) : 0);
    }
    directory
      ..word(0)
      ..long(0)
      ..long(0)
      ..long(zip64Entries ? 0xffffffff : start)
      ..add(name);
    local.add(name);
    if (zip64Entries) {
      local.sizes(raw.length, data.length);
      directory.sizes(raw.length, data.length, start);
    }
    local.add(data);
    if (descriptor) {
      local
        ..long(0x08074b50)
        ..long(crc)
        ..long(data.length)
        ..long(raw.length);
    }
  }
  final bytes = BytesBuilder()
    ..add(utf8.encode(prefix))
    ..add(local.toBytes())
    ..add(directory.toBytes());
  if (zip64 || zip64Entries) {
    bytes
      ..long(0x06064b50)
      ..wide(44)
      ..word(45)
      ..word(45)
      ..wide(0)
      ..wide(files.length)
      ..wide(files.length)
      ..wide(directory.length)
      ..wide(local.length)
      ..long(0x07064b50)
      ..long(0)
      ..wide(local.length + directory.length)
      ..long(1);
  }
  bytes
    ..long(0x06054b50)
    ..long(0)
    ..word(zip64Entries ? 0xffff : files.length)
    ..word(zip64Entries ? 0xffff : files.length)
    ..long(zip64Entries ? 0xffffffff : directory.length)
    ..long(zip64Entries ? 0xffffffff : local.length)
    ..word(utf8.encode(comment).length)
    ..add(utf8.encode(comment));
  return File('${temp.path}/book.epub')..writeAsBytesSync(bytes.takeBytes());
}

EpubBook openBook(
  Object content, {
  String version = '3.0',
  String manifest = '',
  String spine = '',
  String metadata =
      '<dc:title> Kniha &amp; já </dc:title><dc:language>cs-CZ</dc:language>',
  Map<String, Object> resources = const {},
}) {
  final file = archive({
    'mimetype': 'application/epub+zip',
    'meta-inf/Container.xml': '''<container><rootfiles>
      <rootfile full-path="missing.opf"/>
      <rootfile full-path="OPS/package%20file.opf"/>
      </rootfiles></container>''',
    'OPS/package file.opf':
        '''<package version="$version">
     <metadata>$metadata</metadata>
     <manifest>
       <item href="text/Chapter%201.xhtml" id="ch1" media-type="application/xhtml+xml"/>
       $manifest
     </manifest>
     <spine toc="ncx"><itemref idref="ch1"/>$spine</spine>
    </package>''',
    'OPS/Text/Chapter 1.xhtml': content,
    ...resources,
  });
  final book = EpubBook.open(file.path);
  addTearDown(book.close);
  return book;
}
