import 'dart:io';
import 'dart:typed_data';

class FontFile {
  const FontFile(this.path, this.family, this.weight, this.italic);

  final String path;
  final String family;
  final int weight;
  final bool italic;

  static FontFile? read(String path) {
    RandomAccessFile? file;
    try {
      file = File(path).openSync();
      final header = ByteData.sublistView(file.readSync(12));
      final signature = header.getUint32(0);
      if (signature != 0x00010000 && signature != 0x4f54544f) return null;
      final count = header.getUint16(4);
      if (count > 256) return null;
      final records = ByteData.sublistView(file.readSync(count * 16));
      ByteData table(String name) {
        for (int i = 0; i < count * 16; i += 16) {
          if (String.fromCharCodes(records.buffer.asUint8List(i, 4)) != name) {
            continue;
          }
          final size = records.getUint32(i + 12);
          if (size > 1024 * 1024) break;
          file!.setPositionSync(records.getUint32(i + 8));
          return ByteData.sublistView(file.readSync(size));
        }
        throw const FormatException();
      }

      if (!_coversCzech(table('cmap'))) return null;
      final family = _family(table('name'));
      if (family == null) return null;
      final os = table('OS/2');
      final flags = os.getUint16(62);
      return FontFile(path, family, os.getUint16(4), flags & 0x201 != 0);
    } on FileSystemException {
      return null;
    } on RangeError {
      return null;
    } on FormatException {
      return null;
    } finally {
      file?.closeSync();
    }
  }

  static String? _family(ByteData names) {
    String? best;
    int score = 0;
    for (var i = 0; i < names.getUint16(2); i++) {
      final record = 6 + i * 12;
      final platform = names.getUint16(record);
      final id = names.getUint16(record + 6);
      if (platform != 0 && platform != 3 || id != 16 && id != 1) continue;
      final rank =
          (id == 16 ? 3 : 1) + (names.getUint16(record + 4) == 0x409 ? 1 : 0);
      if (rank <= score) continue;
      final offset = names.getUint16(4) + names.getUint16(record + 10);
      final end = offset + names.getUint16(record + 8);
      final family = String.fromCharCodes([
        for (int j = offset; j + 1 < end; j += 2) names.getUint16(j),
      ]).trim();
      if (family.isEmpty || family.contains('\x00')) continue;
      best = family;
      score = rank;
    }
    return best;
  }

  static const _required =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZáčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ';

  static bool _coversCzech(ByteData map) {
    for (int i = 0; i < map.getUint16(2); i++) {
      final pos = 4 + i * 8;
      final platform = map.getUint16(pos);
      final encoding = map.getUint16(pos + 2);
      if (platform != 0 &&
          !(platform == 3 && (encoding == 1 || encoding == 10))) {
        continue;
      }
      final offset = map.getUint32(pos + 4);
      final format = map.getUint16(offset);
      if (format != 4 && format != 12) continue;
      if (_required.codeUnits.every(
        (code) => _has(map, offset, format, code),
      )) {
        return true;
      }
    }
    return false;
  }

  static bool _has(ByteData map, int offset, int format, int code) {
    if (format == 12) {
      final count = map.getUint32(offset + 12);
      for (int i = 0; i < count; i++) {
        final group = offset + 16 + 12 * i;
        if (code > map.getUint32(group + 4)) continue;
        final start = map.getUint32(group);
        return code >= start && map.getUint32(group + 8) + code - start != 0;
      }
    } else {
      final bytes = map.getUint16(offset + 6);
      for (int i = 0; i < bytes; i += 2) {
        final end = offset + 14 + i;
        if (code > map.getUint16(end)) continue;
        final start = map.getUint16(end + bytes + 2);
        if (code < start) return false;
        final delta = map.getInt16(end + bytes * 2 + 2);
        final range = end + bytes * 3 + 2;
        final skip = map.getUint16(range);
        if (skip == 0) return (code + delta) & 0xffff != 0;
        final id = map.getUint16(range + skip + 2 * (code - start));
        return id != 0 && (id + delta) & 0xffff != 0;
      }
    }
    return false;
  }
}
