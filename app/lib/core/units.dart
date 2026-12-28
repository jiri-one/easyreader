import 'package:flutter/foundation.dart';

/// Logical pixels per inch: Android defines 160, desktops 96.
double get logicalDpi =>
    defaultTargetPlatform == TargetPlatform.android ? 160 : 96;

double points(double value) => value * logicalDpi / 72;

double millimetres(double value) => value * logicalDpi / 25.4;
