import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

class PageKeys {
  PageKeys(this.turn);

  final Future<void> Function(int) turn;
  LogicalKeyboardKey? _held;
  int? _repeat;
  bool _painting = false;

  bool handle(KeyEvent event) {
    final key = event.logicalKey;
    final direction = switch (key) {
      LogicalKeyboardKey.pageDown ||
      LogicalKeyboardKey.audioVolumeDown ||
      LogicalKeyboardKey.arrowRight ||
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.pageUp ||
      LogicalKeyboardKey.audioVolumeUp ||
      LogicalKeyboardKey.arrowLeft ||
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.space =>
        HardwareKeyboard.instance.isShiftPressed ? -1 : 1,
      _ => null,
    };
    if (direction == null) return false;
    if (event is KeyUpEvent) {
      if (_held == key) stop();
    } else if (event is KeyDownEvent) {
      _held = key;
      _repeat = null;
      _turn(direction);
    } else if (key == _held) {
      if (_painting) {
        _repeat = direction;
      } else {
        _turn(direction);
      }
    }
    return true;
  }

  Future<void> _turn(int direction) async {
    _painting = true;
    await turn(direction);
    final scheduler = SchedulerBinding.instance;
    if (scheduler.hasScheduledFrame) await scheduler.endOfFrame;
    _painting = false;
    if (_repeat case final next?) {
      _repeat = null;
      _turn(next);
    }
  }

  void stop() {
    _held = null;
    _repeat = null;
  }
}
