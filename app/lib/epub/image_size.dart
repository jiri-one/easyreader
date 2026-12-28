import 'dart:math';
import 'dart:typed_data';

import 'zip.dart';

(int, int)? imageSizeOf(EpubArchive archive, String path) {
  final size = archive.size(path);
  var limit = min(2048, size);
  if (limit < 10) return null;
  var bytes = archive.read(path, limit: limit);
  var data = ByteData.sublistView(bytes);
  (int, int)? dimensions(int w, int h) => w > 0 && h > 0 ? (w, h) : null;

  if (data.getUint32(0) == 0x89504e47 && limit >= 24) {
    return dimensions(data.getUint32(16), data.getUint32(20));
  }
  if (data.getUint32(0) == 0x47494638) {
    return dimensions(
      data.getUint16(6, Endian.little),
      data.getUint16(8, Endian.little),
    );
  }
  if (data.getUint16(0) == 0x424d && limit >= 26) {
    if (data.getUint32(14, Endian.little) == 12) {
      return dimensions(
        data.getUint16(18, Endian.little),
        data.getUint16(20, Endian.little),
      );
    }
    return dimensions(
      data.getInt32(18, Endian.little),
      data.getInt32(22, Endian.little).abs(),
    );
  }
  if (limit >= 25 &&
      data.getUint32(0) == 0x52494646 &&
      data.getUint32(8) == 0x57454250) {
    switch (data.getUint32(12)) {
      case 0x5650384c:
        final bits = data.getUint32(21, Endian.little);
        return (1 + (bits & 0x3fff), 1 + ((bits >> 14) & 0x3fff));
      case 0x56503858 when limit >= 30:
        int read24(int i) =>
            data.getUint16(i, Endian.little) | (bytes[i + 2] << 16);
        return (1 + read24(24), 1 + read24(27));
      case 0x56503820 when limit >= 30:
        return dimensions(
          data.getUint16(26, Endian.little) & 0x3fff,
          data.getUint16(28, Endian.little) & 0x3fff,
        );
    }
  }
  if (data.getUint16(0) != 0xffd8) return null;
  var pos = 2;
  while (pos + 9 <= size) {
    if (pos + 9 > limit) {
      limit = min(size, max(limit * 2, pos + 2048));
      bytes = archive.read(path, limit: limit);
      data = ByteData.sublistView(bytes);
    }
    if (bytes[pos++] != 0xff) return null;
    final marker = bytes[pos];
    if (marker == 0xff) continue;
    if (marker == 0xda || marker == 0xd9) return null;
    if (marker >= 0xc0 &&
        marker <= 0xcf &&
        marker != 0xc4 &&
        marker != 0xc8 &&
        marker != 0xcc) {
      return dimensions(data.getUint16(pos + 6), data.getUint16(pos + 4));
    }
    final length = data.getUint16(pos + 1);
    if (length < 2) return null;
    pos += 1 + length;
  }
  return null;
}
