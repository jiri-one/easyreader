import 'dart:convert';
import 'dart:io';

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
    // Keep the previous file intact until the new contents reach disk.
    File('${_file.path}.new')
      ..writeAsStringSync(jsonEncode(value), flush: true)
      ..renameSync(_file.path);
  }
}
