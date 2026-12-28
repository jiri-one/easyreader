import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class JsonFile {
  JsonFile(String path) : _file = File(path);

  final File _file;
  bool _unread = false;
  // Found on disk only after the first read had failed.
  var _late = <String, Object?>{};

  /// Null while an existing file cannot be read.
  Map<String, Object?>? read() {
    try {
      final value = _load();
      _unread = false;
      return value;
    } on FileSystemException {
      _unread = true;
      return null;
    }
  }

  Map<String, Object?> _load() {
    final Uint8List bytes;
    try {
      bytes = _file.readAsBytesSync();
    } on PathNotFoundException {
      return {};
    }
    try {
      final value = jsonDecode(
        utf8.decode(bytes),
        // JSON can overflow to infinity, but cannot store it.
        reviver: (_, value) => value is double && value.isInfinite
            ? value.sign * double.maxFinite
            : value,
      );
      if (value is Map<String, Object?>) return value;
    } on FormatException {
      // Handled below.
    }
    _setAside();
    return {};
  }

  // The next write must not replace data that could not be read.
  void _setAside() {
    var number = 1;
    while (File('${_file.path}.bad$number').existsSync()) {
      number++;
    }
    _file.renameSync('${_file.path}.bad$number');
  }

  void write(Map<String, Object?> value) {
    if (_unread) {
      try {
        _late = _load();
      } on FileSystemException {
        _setAside();
      }
      _unread = false;
    }
    _late.removeWhere((key, _) => value.containsKey(key));
    _file.parent.createSync(recursive: true);
    // Keep the previous file intact until the new contents reach disk.
    File('${_file.path}.new')
      ..writeAsStringSync(jsonEncode({..._late, ...value}), flush: true)
      ..renameSync(_file.path);
  }
}
