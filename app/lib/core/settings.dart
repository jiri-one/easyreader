import 'dart:io';

import 'package:flutter/foundation.dart';

import 'json_file.dart';

typedef _Range = ({double min, double max, double step});

enum BookProgress { percent, pages, none }

class Settings extends ChangeNotifier {
  Settings(this._file) : _values = _file.read() ?? {};

  static const fontSizes = (min: 6.0, max: 40.0, step: 0.5);
  static const lineHeights = (min: 1.0, max: 2.0, step: 0.05);
  static const wordSpacings = (min: 0.7, max: 2.0, step: 0.1);
  static const margins = (min: 0.0, max: 15.0, step: 0.5);
  static const fontWeights = [400, 500, 600, 700];

  final JsonFile _file;
  final Map<String, Object?> _values;
  bool _unsaved = false;

  String? get appLanguage => _get('appLanguage', null);
  set appLanguage(String? value) => _set('appLanguage', value);

  // Used for this run only, when the chosen font cannot be loaded.
  String? fontFallback;

  String get fontFamily => fontFallback ?? _get('fontFamily', 'Literata');
  set fontFamily(String value) {
    if (fontFallback != null) _values.remove('fontFamily');
    fontFallback = null;
    _set('fontFamily', value);
  }

  // Store points so the physical size survives a change of screen.
  double get fontSize => _number('fontSize', 12, fontSizes);
  set fontSize(double value) => _set('fontSize', _within(value, fontSizes));

  int get fontWeight {
    final value = _get('fontWeight', 400);
    return fontWeights.contains(value) ? value : 400;
  }

  set fontWeight(int value) => _set('fontWeight', value);

  bool get italic => _get('italic', false);
  set italic(bool value) => _set('italic', value);

  double get lineHeight => _number('lineHeight', 1.3, lineHeights);
  set lineHeight(double value) =>
      _set('lineHeight', _within(value, lineHeights));

  double get wordSpacing => _number('wordSpacing', 1, wordSpacings);
  set wordSpacing(double value) =>
      _set('wordSpacing', _within(value, wordSpacings));

  double get margin => _number('margin', 1.5, margins);
  set margin(double value) => _set('margin', _within(value, margins));

  bool get justify => _get('justify', true);
  set justify(bool value) => _set('justify', value);

  bool get hyphenate => _get('hyphenate', true);
  set hyphenate(bool value) => _set('hyphenate', value);

  bool get showClock => _get('showClock', true);
  set showClock(bool value) => _set('showClock', value);

  bool get showChapter => _get('showChapter', true);
  set showChapter(bool value) => _set('showChapter', value);

  BookProgress get bookProgress =>
      BookProgress.values.asNameMap()[_get('bookProgress', '')] ??
      BookProgress.percent;
  set bookProgress(BookProgress value) => _set('bookProgress', value.name);

  bool get statusOnTap => _get('statusOnTap', false);
  set statusOnTap(bool value) => _set('statusOnTap', value);

  bool get sleepCover => _get('sleepCover', false);
  set sleepCover(bool value) => _set('sleepCover', value);

  String? get libraryFolder => _get('libraryFolder', null);
  set libraryFolder(String? value) => _set('libraryFolder', value);

  bool get hintShown => _get('hintShown', false);
  set hintShown(bool value) => _set('hintShown', value);

  T _get<T>(String key, T fallback) => switch (_values[key]) {
    final T value => value,
    _ => fallback,
  };

  double _number(String key, double fallback, _Range range) =>
      _within(_get<num>(key, fallback).toDouble(), range);

  void _set(String key, Object? value) {
    final changed = _values[key] != value;
    if (!changed && !_unsaved) return;
    _values[key] = value;
    try {
      _file.write(_values);
      _unsaved = false;
    } on FileSystemException {
      _unsaved = true;
    }
    if (changed) notifyListeners();
  }

  static double _within(double value, _Range range) {
    final limited = value.clamp(range.min, range.max);
    final stepped = (limited / range.step).round() * range.step;
    // Prevent repeated 0.05 steps from drifting.
    return (stepped * 100).round() / 100;
  }
}
