import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

class EpubException implements Exception {
  const EpubException(this.message, {this.drm = false});

  final String message;
  final bool drm;

  @override
  String toString() => 'EpubException: $message';
}

final _escapes = RegExp(r'(?:%[a-fA-F0-9]{2})+');

String _slashes(String path) =>
    path.contains('\\') ? path.replaceAll('\\', '/') : path;

String unescapePath(String path) {
  if (!path.contains('%')) return path;
  return path.replaceAllMapped(_escapes, (m) {
    final escape = m[0]!;
    try {
      return Uri.decodeComponent(escape);
    } on FormatException {
      return escape;
    }
  });
}

class _Entry {
  _Entry(this.offset, this.method, this.compressed, this.size);

  final int offset;
  final int method;
  final int compressed;
  final int size;
}

const _cp437 =
    'ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒ'
    'áíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐'
    '└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀'
    'αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■ ';

String _decodeName(Uint8List bytes, int flags) {
  try {
    return utf8.decode(bytes, allowMalformed: flags & 0x800 != 0);
  } on FormatException {
    return String.fromCharCodes(
      bytes.map((b) => b < 128 ? b : _cp437.codeUnitAt(b - 128)),
    );
  }
}

class EpubArchive {
  EpubArchive(String path) : _file = File(path).openSync() {
    try {
      _readDirectory();
    } catch (_) {
      close();
      rethrow;
    }
  }

  final RandomAccessFile _file;
  final _entries = <String, _Entry>{};
  final _aliases = <String, String>{};
  late final String id;
  late final int _directory;
  bool _closed = false;

  void close() {
    if (!_closed) _file.closeSync();
    _closed = true;
  }

  String? find(String path) {
    if (_entries.containsKey(path)) return path;
    return _aliases[unescapePath(path).toLowerCase()];
  }

  String? resolve(String base, String href) {
    final hash = href.indexOf('#');
    if (hash >= 0) href = href.substring(0, hash);
    final query = href.indexOf('?');
    if (query >= 0) href = href.substring(0, query);
    if (href.isEmpty) return find(base);
    if (href.startsWith('//') || href.contains(':')) return null;
    final path = _slashes(unescapePath(href));
    final prefix = path.startsWith('/')
        ? ''
        : base.substring(0, base.lastIndexOf('/') + 1);
    if (!path.contains('/') ||
        !path.contains('./') && !path.startsWith('/') && !path.contains('//')) {
      return find(prefix + path);
    }
    final parts = <String>[];
    for (final part in (prefix + path).split('/')) {
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (part != '.' && part.isNotEmpty) {
        parts.add(part);
      }
    }
    return find(parts.join('/'));
  }

  int size(String path) => _entries[path]!.size;

  static const _broken = EpubException('Invalid ZIP archive');

  Uint8List _read(int offset, int length) {
    if (offset < 0 || length < 0) throw _broken;
    _file.setPositionSync(offset);
    final bytes = _file.readSync(length);
    if (bytes.length != length) throw _broken;
    return bytes;
  }

  (int, int, int, int) _zip64Directory(ByteData tail, int locator, int offset) {
    final record = tail.getUint64(locator + 8, Endian.little);
    if (tail.getUint32(locator + 4, Endian.little) != 0 ||
        tail.getUint32(locator + 16, Endian.little) != 1 ||
        record < 0 ||
        record > offset + locator - 56) {
      throw _broken;
    }
    // A prefix can shift the record without updating the locator.
    var pos = locator - 56;
    if (pos < 0 ||
        tail.getUint32(pos, Endian.little) != 0x06064b50 ||
        tail.getUint64(pos + 4, Endian.little) != 44) {
      pos = record - offset;
    }
    final end = pos < 0
        ? ByteData.sublistView(_read(record, 56))
        : ByteData.sublistView(tail, pos, pos + 56);
    final count = end.getUint64(32, Endian.little);
    final size = end.getUint64(40, Endian.little);
    final start = end.getUint64(48, Endian.little);
    if (end.getUint32(0, Endian.little) != 0x06064b50 ||
        end.getUint64(4, Endian.little) != locator - pos - 12 ||
        end.getUint64(16, Endian.little) != 0 ||
        end.getUint64(24, Endian.little) != count ||
        start != record - size) {
      throw _broken;
    }
    return (pos, count, size, start);
  }

  static ByteData _zip64Extra(ByteData data, int pos, int end) {
    while (pos + 4 <= end) {
      final next = pos + 4 + data.getUint16(pos + 2, Endian.little);
      if (next > end) throw _broken;
      if (data.getUint16(pos, Endian.little) == 1) {
        return ByteData.sublistView(data, pos + 4, next);
      }
      pos = next;
    }
    throw _broken;
  }

  _Entry _entry(ByteData data, int pos, int nameEnd, int extraEnd, int prefix) {
    var compressed = data.getUint32(pos + 20, Endian.little);
    var uncompressed = data.getUint32(pos + 24, Endian.little);
    var local = data.getUint32(pos + 42, Endian.little);
    final disk = data.getUint16(pos + 34, Endian.little);
    if (uncompressed == 0xffffffff ||
        compressed == 0xffffffff ||
        local == 0xffffffff ||
        disk != 0) {
      final extra = _zip64Extra(data, nameEnd, extraEnd);
      var cursor = 0;
      int field(int value) {
        if (value != 0xffffffff) return value;
        if (cursor + 8 > extra.lengthInBytes) throw _broken;
        final n = extra.getUint64(cursor, Endian.little);
        cursor += 8;
        if (n < 0) throw _broken;
        return n;
      }

      uncompressed = field(uncompressed);
      compressed = field(compressed);
      local = field(local);
      if (local > _directory - prefix) throw _broken;
      if (disk != 0 &&
          (disk != 0xffff ||
              cursor + 4 > extra.lengthInBytes ||
              extra.getUint32(cursor, Endian.little) != 0)) {
        throw _broken;
      }
    }
    return _Entry(
      prefix + local,
      data.getUint16(pos + 10, Endian.little),
      compressed,
      uncompressed,
    );
  }

  void _readDirectory() {
    final length = _file.lengthSync();
    final offset = max(0, length - 65535 - 22 - 20 - 56);
    final tail = _read(offset, length - offset);
    final end = ByteData.sublistView(tail);
    var pos = tail.length - 22;
    while (pos >= 0) {
      if (tail[pos] == 80 &&
          end.getUint32(pos, Endian.little) == 0x06054b50 &&
          pos + 22 + end.getUint16(pos + 20, Endian.little) == tail.length) {
        break;
      }
      pos--;
    }
    if (pos < 0) throw _broken;
    var count = end.getUint16(pos + 10, Endian.little);
    var size = end.getUint32(pos + 12, Endian.little);
    var start = end.getUint32(pos + 16, Endian.little);
    if (pos >= 20 && end.getUint32(pos - 20, Endian.little) == 0x07064b50) {
      (pos, count, size, start) = _zip64Directory(end, pos - 20, offset);
    } else if (end.getUint32(pos + 4, Endian.little) != 0) {
      throw _broken;
    }
    if (size < 0 || size > 16 << 20 || count < 0 || count > size ~/ 46) {
      throw _broken;
    }
    _directory = offset + pos - size;
    // Some writers prepend bytes without adjusting the ZIP offsets.
    final prefix = _directory - start;
    if (start < 0 || prefix < 0) throw _broken;
    final bytes = _directory >= offset
        ? Uint8List.sublistView(tail, pos - size, pos)
        : _read(_directory, size);
    final data = ByteData.sublistView(bytes);
    var hash = 0xcbf29ce484222325;
    for (var i = 0; i < bytes.length; i++) {
      hash = (hash ^ bytes[i]) * 0x100000001b3;
    }
    id =
        (hash >>> 32).toRadixString(16).padLeft(8, '0') +
        (hash & 0xffffffff).toRadixString(16).padLeft(8, '0');

    pos = 0;
    for (var i = 0; i < count; i++) {
      if (pos + 46 > size || data.getUint32(pos, Endian.little) != 0x02014b50) {
        throw _broken;
      }
      final flags = data.getUint16(pos + 8, Endian.little);
      if (flags & 1 != 0) {
        throw const EpubException('Encrypted ZIP entry', drm: true);
      }
      final nameEnd = pos + 46 + data.getUint16(pos + 28, Endian.little);
      final extraEnd = nameEnd + data.getUint16(pos + 30, Endian.little);
      final next = extraEnd + data.getUint16(pos + 32, Endian.little);
      if (next > size) throw _broken;
      final name = _slashes(
        _decodeName(Uint8List.sublistView(bytes, pos + 46, nameEnd), flags),
      );
      if (!name.endsWith('/')) {
        _entries[name] = _entry(data, pos, nameEnd, extraEnd, prefix);
        _aliases[unescapePath(name).toLowerCase()] = name;
      }
      pos = next;
    }
  }

  Uint8List read(String path, {int? limit}) {
    final entry = _entries[path];
    if (entry == null || entry.offset > _directory - 30) throw _broken;
    if (limit == 0) return Uint8List(0);
    final length = limit == null ? entry.size : min(entry.size, limit);
    if (length > 64 << 20) throw const EpubException('ZIP entry is too large');
    final header = ByteData.sublistView(_read(entry.offset, 30));
    if (header.getUint32(0, Endian.little) != 0x04034b50) throw _broken;
    final start =
        entry.offset +
        30 +
        header.getUint16(26, Endian.little) +
        header.getUint16(28, Endian.little);
    if (entry.compressed > _directory - start) throw _broken;
    if (entry.method == 0) {
      if (entry.compressed != entry.size) throw _broken;
      return _read(start, length);
    }
    if (entry.method != 8) {
      throw const EpubException('Unsupported ZIP compression');
    }
    final output = Uint8List(length);
    final filter = RawZLibFilter.inflateFilter(raw: true);
    final chunkSize = min(limit ?? 65536, 65536);
    var written = 0;
    for (var i = 0; i < entry.compressed; i += chunkSize) {
      final chunk = _read(start + i, min(entry.compressed - i, chunkSize));
      filter.process(chunk, 0, chunk.length);
      while (true) {
        final bytes = filter.processed(
          end: i + chunk.length == entry.compressed,
        );
        if (bytes == null) break;
        final n = min(bytes.length, length - written);
        output.setRange(written, written + n, bytes);
        written += n;
        if (written == length && length < entry.size) return output;
        if (n != bytes.length) throw _broken;
      }
    }
    if (written != length) throw _broken;
    return output;
  }
}
