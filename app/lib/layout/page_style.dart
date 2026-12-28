import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;

class PageStyle {
  const PageStyle({
    required this.family,
    required this.fontSize,
    required this.size,
    this.weight = 400,
    this.italic = false,
    this.lineHeight = 1.3,
    this.wordSpacing = 1,
    this.justify = true,
    this.hyphenate = true,
  });

  final String family;
  final double fontSize;
  final Size size;
  final int weight;
  final bool italic;
  final double lineHeight;
  final double wordSpacing;
  final bool justify;
  final bool hyphenate;

  List<Object> get values => [
    family,
    fontSize,
    size.width,
    size.height,
    weight,
    italic,
    lineHeight,
    wordSpacing,
    justify,
    hyphenate,
  ];

  @override
  bool operator ==(Object other) =>
      other is PageStyle && listEquals(other.values, values);

  @override
  int get hashCode => Object.hashAll(values);
}
