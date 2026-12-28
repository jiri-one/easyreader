import 'dart:io';
import 'dart:isolate';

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

  final Host _host;
  final _loaded = <String, Future<bool>>{};
  Map<String, List<FontFile>> _families = {};

  Future<List<String>> families() async {
    final files = await _host.fontFiles();
    final installed = await _host.fontFamilies();
    _families = files.isEmpty ? {} : await Isolate.run(() => _group(files));
    final names = {...installed, ..._families.keys}..removeAll(bundledFonts);
    return [
      ...bundledFonts,
      ...names.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
    ];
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

  Future<bool> load(String family) async {
    if (bundledFonts.contains(family)) return true;
    if (_families.isEmpty && Platform.isAndroid) await families();
    final faces = _families[family];
    if (faces == null) return !Platform.isAndroid;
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
