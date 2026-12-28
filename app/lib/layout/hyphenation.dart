import 'dart:typed_data';

import 'package:flutter/services.dart';

String? patternLanguage(String? tag) {
  if (tag == null) return null;
  if (tag == 'en-gb' || tag.startsWith('en-gb-')) return 'en-gb';
  final code = tag.split('-').first;
  return const {'cs', 'de', 'en', 'sk'}.contains(code) ? code : null;
}

class Hyphenator {
  Hyphenator._(this._patterns, this._right)
    : _offsets = Uint32List(1 << (_patterns.length ~/ 3).bitLength);

  final String _patterns;
  final int _right;
  final Uint32List _offsets;
  final _exceptions = <String, List<int>>{};
  final _cache = <String, List<int>>{};
  int _longest = 0;

  static Future<Hyphenator> load(String language) async {
    final text = await rootBundle.loadString(
      'assets/hyphenation/$language.txt',
      cache: false,
    );
    final result = Hyphenator._(text, language == 'de' ? 2 : 3);
    await result._index();
    return result;
  }

  Future<void> _index() async {
    var i = 0;
    while (_patterns.codeUnitAt(i) != 10) {
      final end = _patterns.indexOf('\n', i);
      final word = _patterns.substring(i, end);
      final breaks = <int>[];
      for (var j = 0; j < word.length; j++) {
        if (word.codeUnitAt(j) == 45) breaks.add(j - breaks.length);
      }
      _exceptions[word.replaceAll('-', '')] = breaks;
      i = end + 1;
    }

    // Only keep offsets into the original text so even German fits in memory.
    final clock = Stopwatch()..start();
    final mask = _offsets.length - 1;
    var lines = 0;
    for (i++; i < _patterns.length;) {
      final start = i;
      var hash = 0;
      var length = 0;
      while (i < _patterns.length) {
        final c = _patterns.codeUnitAt(i++);
        if (c == 10) break;
        if (c < 48 || c > 57) {
          hash = (hash * 37 + c) & mask;
          length++;
        }
      }
      if (length > _longest) _longest = length;
      while (_offsets[hash] != 0) {
        hash = (hash + 1) & mask;
      }
      _offsets[hash] = start;
      if (++lines % 256 == 0 && clock.elapsedMicroseconds >= 4000) {
        await Future<void>.delayed(Duration.zero);
        clock.reset();
      }
    }
  }

  static final _letters = RegExp(r'^\p{L}+$', unicode: true);

  List<int> breaks(String word) {
    if (word.length < 5 || word.length > 64) return const [];
    final known = _cache[word];
    if (known != null) return known;
    if (_cache.length >= 2048) _cache.clear();
    if (!_letters.hasMatch(word) || word == word.toUpperCase()) {
      return _cache[word] = const [];
    }
    final lower = word.toLowerCase();
    final points = _exceptions[lower] ?? _score('.$lower.');
    return _cache[word] = [
      for (final p in points)
        if (p >= 2 && p <= word.length - _right) p,
    ];
  }

  List<int> _score(String word) {
    final scores = Uint8List(word.length + 1);
    final mask = _offsets.length - 1;
    for (var i = 0; i < word.length; i++) {
      var hash = 0;
      for (var j = i; j < word.length && j < i + _longest; j++) {
        hash = (hash * 37 + word.codeUnitAt(j)) & mask;
        var slot = hash;
        while (_offsets[slot] != 0) {
          final start = _offsets[slot];
          var k = i;
          var p = start;
          for (; p < _patterns.length && _patterns.codeUnitAt(p) != 10; p++) {
            final c = _patterns.codeUnitAt(p);
            if (c >= 48 && c <= 57) continue;
            if (k > j || c != word.codeUnitAt(k++)) break;
          }
          if (k == j + 1 &&
              (p == _patterns.length || _patterns.codeUnitAt(p) == 10)) {
            k = i;
            for (var d = start; d < p; d++) {
              final n = _patterns.codeUnitAt(d) - 48;
              if (n < 0 || n > 9) {
                k++;
              } else if (scores[k] < n) {
                scores[k] = n;
              }
            }
          }
          slot = (slot + 1) & mask;
        }
      }
    }
    return [
      for (var i = 1; i < word.length; i++)
        if (scores[i].isOdd) i - 1,
    ];
  }
}
