import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

final _encoding = RegExp(
  r'''(?:encoding\s*=|charset(?:\s*=|\s+))\s*["']?([a-z0-9_-]+)''',
  caseSensitive: false,
);

String decodeDocument(Uint8List bytes) =>
    decodeIfMarked(bytes) ?? utf8.decode(bytes, allowMalformed: true);

String? decodeIfMarked(Uint8List bytes) {
  if (bytes.length < 2) return utf8.decode(bytes, allowMalformed: true);
  final first = bytes[0] << 8 | bytes[1];
  if (first == 0xfffe ||
      first == 0xfeff ||
      first == 0x3c00 ||
      first == 0x003c) {
    final endian = first == 0xfffe || first == 0x3c00
        ? Endian.little
        : Endian.big;
    final start = first == 0xfffe || first == 0xfeff ? 2 : 0;
    final data = ByteData.sublistView(bytes, start);
    final units = Uint16List(data.lengthInBytes ~/ 2);
    for (var i = 0; i < units.length; i++) {
      units[i] = data.getUint16(i * 2, endian);
    }
    return String.fromCharCodes(units);
  }
  if (first == 0xefbb) return utf8.decode(bytes, allowMalformed: true);
  final head = latin1.decoder.convert(bytes, 0, min(bytes.length, 1024));
  final encoding = _encoding.firstMatch(head)?[1]?.toLowerCase();
  final table = switch (encoding) {
    'windows-1250' || 'cp1250' || 'windows1250' => _cp1250,
    'windows-1252' || 'cp1252' || 'windows1252' || 'iso-8859-1' => _cp1252,
    'iso-8859-2' || 'iso8859-2' || 'latin2' => _latin2,
    _ => null,
  };
  if (table != null) {
    final units = Uint16List(bytes.length);
    for (var i = 0; i < bytes.length; i++) {
      final b = bytes[i];
      units[i] = b < 128 ? b : table.codeUnitAt(b - 128);
    }
    return String.fromCharCodes(units);
  }
  return null;
}

String decodeUtf8Span(Uint8List bytes, int start, int end) {
  final text = const Utf8Decoder(allowMalformed: true)
      .convert(bytes, start, end);
  // Only a BOM at the beginning of the document is a signature.
  if (end - start >= 3 &&
      bytes[start] == 0xef &&
      bytes[start + 1] == 0xbb &&
      bytes[start + 2] == 0xbf) {
    return '\ufeff$text';
  }
  return text;
}

const _cp1250 =
    '€�‚�„…†‡�‰Š‹ŚŤŽŹ�‘’“”•–—�™š›śťžź'
    ' ˇ˘Ł¤Ą¦§¨©Ş«¬­®Ż°±˛ł´µ¶·¸ąş»Ľ˝ľż'
    'ŔÁÂĂÄĹĆÇČÉĘËĚÍÎĎĐŃŇÓÔŐÖ×ŘŮÚŰÜÝŢß'
    'ŕáâăäĺćçčéęëěíîďđńňóôőö÷řůúűüýţ˙';

const _cp1252 =
    '€�‚ƒ„…†‡ˆ‰Š‹Œ�Ž��‘’“”•–—˜™š›œ�žŸ'
    ' ¡¢£¤¥¦§¨©ª«¬­®¯°±²³´µ¶·¸¹º»¼½¾¿'
    'ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖ×ØÙÚÛÜÝÞß'
    'àáâãäåæçèéêëìíîïðñòóôõö÷øùúûüýþÿ';

const _latin2 =
    '��������������������������������'
    ' Ą˘Ł¤ĽŚ§¨ŠŞŤŹ­ŽŻ°ą˛ł´ľśˇ¸šşťź˝žż'
    'ŔÁÂĂÄĹĆÇČÉĘËĚÍÎĎĐŃŇÓÔŐÖ×ŘŮÚŰÜÝŢß'
    'ŕáâăäĺćçčéęëěíîďđńňóôőö÷řůúűüýţ˙';
