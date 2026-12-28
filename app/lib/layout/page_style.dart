import 'dart:ui';

class PageStyle {
  const PageStyle({
    required this.family,
    required this.fontSize,
    required this.size,
    this.weight = 400,
    this.italic = false,
    this.lineHeight = 1.3,
    this.justify = true,
    this.hyphenate = true,
  });

  final String family;
  final double fontSize;
  final Size size;
  final int weight;
  final bool italic;
  final double lineHeight;
  final bool justify;
  final bool hyphenate;

  @override
  bool operator ==(Object other) =>
      other is PageStyle &&
      other.family == family &&
      other.fontSize == fontSize &&
      other.size == size &&
      other.weight == weight &&
      other.italic == italic &&
      other.lineHeight == lineHeight &&
      other.justify == justify &&
      other.hyphenate == hyphenate;

  @override
  int get hashCode => Object.hash(
    family,
    fontSize,
    size,
    weight,
    italic,
    lineHeight,
    justify,
    hyphenate,
  );
}
