import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/services.dart';

import '../platform/host.dart';
import 'font_file.dart';

const bundledFonts = [
  'Literata',
  'Bitter',
  'Noto Serif',
  'Atkinson Hyperlegible Next',
];

class Fonts {
  Fonts(this._host);

  static final _ready = SynchronousFuture(true);
  final Host _host;
  final _loaded = <String, Future<bool>>{};
  Map<String, List<FontFile>> _families = {};

  Future<List<String>> families() async {
    final Iterable<String> installed;
    if (Platform.isAndroid) {
      final files = await _host.fontFiles();
      _families = files.isEmpty ? {} : await Isolate.run(() => _group(files));
      installed = _families.keys;
    } else {
      installed = (await _host.fontFamilies()).toSet()..removeAll(bundledFonts);
      _loaded.clear();
      for (final name in installed) {
        _loaded[name] = _ready;
      }
    }
    final names = installed.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [...bundledFonts, ...names];
  }

  static Map<String, List<FontFile>> _group(List<String> paths) {
    final result = <String, List<FontFile>>{};
    for (final path in paths) {
      final font = FontFile.read(path);
      if (font == null || bundledFonts.contains(font.family)) continue;
      final faces = result.putIfAbsent(font.family, () => []);
      if (!faces.any(
        (f) => f.italic == font.italic && f.weight == font.weight,
      )) {
        faces.add(font);
      }
    }
    return result;
  }

  Future<bool> load(String family) {
    if (bundledFonts.contains(family)) return _ready;
    return _loaded[family] ?? _load(family);
  }

  Future<bool> _load(String family) async {
    try {
      if (!Platform.isAndroid) {
        return (await _host.fontFamilies()).contains(family);
      }
      if (_families.isEmpty) await families();
    } on Exception {
      return false;
    }
    final faces = _families[family];
    if (faces == null) return false;
    return _loaded[family] ??= _register(family, faces);
  }

  Future<bool> _register(String family, List<FontFile> faces) async {
    try {
      final loader = FontLoader(family);
      for (final face in faces) {
        loader.addFont(
          File(face.path).readAsBytes().then(ByteData.sublistView),
        );
      }
      await loader.load();
      return true;
    } on Exception {
      _loaded.remove(family);
      return false;
    }
  }
}
