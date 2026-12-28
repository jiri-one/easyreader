import 'package:flutter/services.dart';

int? pageKeyDirection(LogicalKeyboardKey key) => switch (key) {
  LogicalKeyboardKey.pageDown ||
  LogicalKeyboardKey.audioVolumeDown ||
  LogicalKeyboardKey.arrowRight ||
  LogicalKeyboardKey.arrowDown => 1,
  LogicalKeyboardKey.pageUp ||
  LogicalKeyboardKey.audioVolumeUp ||
  LogicalKeyboardKey.arrowLeft ||
  LogicalKeyboardKey.arrowUp => -1,
  _ => null,
};

double dominantDelta(Offset delta) =>
    delta.dx.abs() > delta.dy.abs() ? delta.dx : delta.dy;
