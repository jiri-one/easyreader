import 'dart:convert';
import 'dart:io';

/// A small JSON object on disk. A crash during a write leaves the old one.
class JsonFile {
  JsonFile(String path) : _file = File(path);

  final File _file;

  Map<String, Object?> read() {
    try {
      final value = jsonDecode(_file.readAsStringSync());
      return value is Map<String, Object?> ? value : {};
    } on FileSystemException {
      return {};
    } on FormatException {
      return {};
    }
  }

  void write(Map<String, Object?> value) {
    _file.parent.createSync(recursive: true);
    File('${_file.path}.new')
      ..writeAsStringSync(jsonEncode(value), flush: true)
      ..renameSync(_file.path);
  }
}
