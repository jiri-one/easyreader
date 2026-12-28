import 'package:flutter/foundation.dart';

import 'json_file.dart';

class Settings extends ChangeNotifier {
  Settings(this._file) : _values = _file.read();

  static const fontSizes = (min: 6.0, max: 40.0, step: 0.5);
  static const lineHeights = (min: 1.0, max: 2.0, step: 0.05);
  static const margins = (min: 0.0, max: 15.0, step: 0.5);
  static const fontWeights = [400, 500, 600, 700];

  final JsonFile _file;
  final Map<String, Object?> _values;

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
  double get fontSize => _get<num>('fontSize', 12).toDouble();
  set fontSize(double value) => _set('fontSize', _within(value, fontSizes));

  int get fontWeight => _get('fontWeight', 400);
  set fontWeight(int value) => _set('fontWeight', value);

  bool get italic => _get('italic', false);
  set italic(bool value) => _set('italic', value);

  double get lineHeight => _get<num>('lineHeight', 1.3).toDouble();
  set lineHeight(double value) =>
      _set('lineHeight', _within(value, lineHeights));

  double get margin => _get<num>('margin', 1.5).toDouble();
  set margin(double value) => _set('margin', _within(value, margins));

  bool get justify => _get('justify', true);
  set justify(bool value) => _set('justify', value);

  bool get hyphenate => _get('hyphenate', true);
  set hyphenate(bool value) => _set('hyphenate', value);

  bool get showClock => _get('showClock', true);
  set showClock(bool value) => _set('showClock', value);

  bool get showPages => _get('showPages', true);
  set showPages(bool value) => _set('showPages', value);

  bool get showPercent => _get('showPercent', true);
  set showPercent(bool value) => _set('showPercent', value);

  String? get libraryFolder => _get('libraryFolder', null);
  set libraryFolder(String? value) => _set('libraryFolder', value);

  bool get hintShown => _get('hintShown', false);
  set hintShown(bool value) => _set('hintShown', value);

  T _get<T>(String key, T fallback) => switch (_values[key]) {
    final T value => value,
    _ => fallback,
  };

  void _set(String key, Object? value) {
    if (_values[key] == value) return;
    _values[key] = value;
    _file.write(_values);
    notifyListeners();
  }

  static double _within(
    double value,
    ({double min, double max, double step}) range,
  ) {
    final stepped = (value / range.step).round() * range.step;
    // Prevent repeated 0.05 steps from drifting.
    return (stepped.clamp(range.min, range.max) * 100).round() / 100;
  }
}
