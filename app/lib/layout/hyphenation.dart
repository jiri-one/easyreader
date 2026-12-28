import 'dart:typed_data';

import 'package:flutter/services.dart';

// The saved page index uses this order for its language bits.
const patternLanguages = ['en', 'en-gb', 'cs', 'sk', 'de'];
const _longCodes = {
  'eng': 'en',
  'ces': 'cs',
  'cze': 'cs',
  'slk': 'sk',
  'slo': 'sk',
  'deu': 'de',
  'ger': 'de',
};

String? patternLanguage(String? tag) {
  if (tag == null) return null;
  if (tag == 'en-gb' || tag.startsWith('en-gb-')) return 'en-gb';
  final dash = tag.indexOf('-');
  final code = dash < 0 ? tag : tag.substring(0, dash);
  return patternLanguages.contains(code) ? code : _longCodes[code];
}

class Hyphenator {
  Hyphenator._(this._patterns, this._right)
    : _offsets = Uint32List(1 << (_patterns.length ~/ 3).bitLength);

  final String _patterns;
  final int _right;
  final Uint32List _offsets;
  final _exceptions = <String, Uint8List>{};
  final _cache = <String, List<int>>{};
  late final _prefixes = Uint8List(_offsets.length);
  static const _prefix = 1;
  static const _pattern = 2;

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
      final parts = _patterns.substring(i, end).split('-');
      final word = parts.join();
      final scores = Uint8List(word.length + 2);
      var at = 1;
      for (final part in parts.take(parts.length - 1)) {
        at += part.length;
        scores[at] = 1;
      }
      _exceptions[word] = scores;
      i = end + 1;
    }

    // Only keep offsets into the original text so even German fits in memory.
    final clock = Stopwatch()..start();
    final mask = _offsets.length - 1;
    var lines = 0;
    for (i++; i < _patterns.length;) {
      final start = i;
      var hash = 0;
      while (i < _patterns.length) {
        final c = _patterns.codeUnitAt(i++);
        if (c == 10) break;
        if (c < 48 || c > 57) {
          hash = (hash * 37 + c) & mask;
          if (_prefixes[hash] == 0) _prefixes[hash] = _prefix;
        }
      }
      _prefixes[hash] = _pattern;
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

  static bool _canHyphenate(String word) {
    var lower = false;
    for (var i = 0; i < word.length; i++) {
      final c = word.codeUnitAt(i);
      if (c >= 97 && c <= 122) {
        lower = true;
      } else if (c < 65 || c > 90) {
        return _letters.hasMatch(word) && word != word.toUpperCase();
      }
    }
    return lower;
  }

  List<int> breaks(String word) {
    if (word.length < 5 || word.length > 64) return const [];
    final known = _cache[word];
    if (known != null) return known;
    if (_cache.length >= 2048) _cache.clear();
    if (!_canHyphenate(word)) {
      return _cache[word] = const [];
    }
    final lower = word.toLowerCase();
    final scores = _exceptions[lower] ?? _score('.$lower.');
    return _cache[word] = [
      for (var p = 2; p <= word.length - _right; p++)
        if (scores[p + 1].isOdd) p,
    ];
  }

  Uint8List _score(String word) {
    final scores = Uint8List(word.length + 1);
    final mask = _offsets.length - 1;
    for (var i = 0; i < word.length - _right; i++) {
      var hash = 0;
      for (var j = i; j < word.length; j++) {
        hash = (hash * 37 + word.codeUnitAt(j)) & mask;
        final kind = _prefixes[hash];
        if (kind == 0) break;
        if (kind == _prefix) continue;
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
            break;
          }
          slot = (slot + 1) & mask;
        }
      }
    }
    return scores;
  }
}
