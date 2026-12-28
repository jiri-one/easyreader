import 'dart:convert';
import 'dart:io';

class JsonFile {
  JsonFile(String path) : _file = File(path);

  final File _file;

  Map<String, Object?> read() {
    if (!_file.existsSync()) return {};
    try {
      final value = jsonDecode(_file.readAsStringSync());
      if (value is Map<String, Object?>) return value;
    } on FileSystemException {
      // Handled below.
    } on FormatException {
      // Handled below.
    }
    try {
      // The next write must not replace data that could not be read.
      _file.renameSync('${_file.path}.bad');
    } on FileSystemException {
      // A folder that refuses this refuses the write too.
    }
    return {};
  }

  void write(Map<String, Object?> value) {
    _file.parent.createSync(recursive: true);
    // Keep the previous file intact until the new contents reach disk.
    File('${_file.path}.new')
      ..writeAsStringSync(jsonEncode(value), flush: true)
      ..renameSync(_file.path);
  }
}
