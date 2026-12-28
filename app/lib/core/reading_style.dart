import 'dart:ui';

import '../layout/page_style.dart';
import 'settings.dart';
import 'units.dart';

PageStyle pageStyle(Settings settings, Size size) => PageStyle(
  family: settings.fontFamily,
  fontSize: points(settings.fontSize),
  weight: settings.fontWeight,
  italic: settings.italic,
  lineHeight: settings.lineHeight,
  wordSpacing: settings.wordSpacing,
  justify: settings.justify,
  hyphenate: settings.hyphenate,
  size: size,
);
